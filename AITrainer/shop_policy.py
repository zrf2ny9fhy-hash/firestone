"""Ablate recent shop history and a matched sell-vs-keep ranking loss."""
import math

import torch
import torch.nn.functional as F

import chain_policy as chain
import operations
import route_policy as route
from route_policy import BUY, SELL, ROLL, UPGRADE, LABELS

EXTRA = chain.EXTRA[1:] + ("zero_gold", "one_gold", "full_with_hand", "new_battlecry",
                          "expendable_share", "upgrade_uses_rest")
PAIR_WEIGHT = .25


def history(rows, menus, cards):
    """Do not expose the current answer, target, next board or raw price conflicts."""
    for i, view, last, streak, previous in chain.windows(rows):
        menu, gold = menus[i], view["gold"]
        quotes = [{"kind": "buy", "cost": c} for c in menu.buy]
        quotes.extend([{"kind": "spell", "cost": menu.spell}, {"kind": "refresh", "cost": menu.roll}])
        base = chain.features(view, cards, last, streak, previous, quotes)
        new_cry = any(entered and operations.has(cards, card, "BATTLECRY")
                      for card, entered in zip(view["board"], view["entered"], strict=True))
        weakest = min((power for j, power in enumerate(view["boardStrength"])
                       if not view["golden"][j] and not view["protectedUnit"][j]
                       and not menu.situation.active[j]), default=None)
        peak = max(view["boardStrength"], default=0)
        weak_share = 1 - weakest / peak if weakest is not None and peak > 0 else 0.
        yield base[-len(chain.EXTRA)+1:] + [gold == 0, gold == 1, len(view["board"]) == 7
                                          and view["hand"] > 0, new_cry, weak_share,
                                          gold is not None and menu.upgrade == gold]


def enriched(rows, menus, cards):
    for item, extra in zip(route.batches(rows, menus, cards), history(rows, menus, cards), strict=True):
        item[2][0].extend(extra)
        yield item


def contrasts(rows):
    """Deterministic one-to-one matches within the training prefix only.

    Compare against another group's observed alternative, which must be
    offered on BOTH menus. 'Keep' here only means 'do not sell this step'.
    """
    def bucket(r):
        gold = r.get("gold")
        if gold is None or "sell" not in r["allowed"] or len(set(r["allowed"])) < 2:
            return None
        return min(gold, 4), len(r["board"]) == 7

    candidates = {}
    for j, row in enumerate(rows):
        key = bucket(row)
        if key is not None and row["label"] != "sell":
            candidates.setdefault(key, []).append(j)
    edges = []
    for i, sale in enumerate(rows):
        if sale["label"] != "sell":
            continue
        for j in candidates.get(bucket(sale), ()):
            keep = rows[j]
            if sale["group"] == keep["group"] or keep["label"] not in sale["allowed"]:
                continue
            tier = abs(sale["tier"] - keep["tier"])
            board = abs(len(sale["board"]) - len(keep["board"]))
            if tier <= 1 and board <= 1:
                edges.append((tier, board, abs(sale["gold"] - keep["gold"]),
                              abs(sale["hand"] - keep["hand"]), i, j))
    used, pairs = set(), []
    for *_, i, j in sorted(edges):
        if i not in used and j not in used:
            pairs.append((i, j, LABELS.index(rows[j]["label"])))
            used.update((i, j))
    return pairs


def contrast_loss(items, pairs):
    """Use a difference of log odds so branch counts and unrelated menu items cancel."""
    if not pairs:
        return None
    width = max(len(routes) for _, routes, _ in items)
    picks = [index for i, j, _ in pairs for index in (i, j)]
    mask = torch.zeros((2, len(picks), width), dtype=torch.bool)
    for k, index in enumerate(picks):
        routes = items[index][1]
        for m, action in enumerate((SELL, pairs[k//2][2])):
            mask[m, k, :len(routes)] = torch.tensor([q.action == action for q in routes])
    if not mask.any(dim=2).all():
        raise ValueError("paired contrast missing a common alternative")

    def loss(scores):
        masses = scores[picks].unsqueeze(0).masked_fill(~mask, -torch.inf).logsumexp(2)
        odds = masses[0] - masses[1]
        return PAIR_WEIGHT * F.softplus(odds[1::2] - odds[::2]).mean()
    return loss


def conditional_items(items, rows):
    """Condition training on the recorded action. Never filter validation routes."""
    for i, routes, (scene, objects, second) in items:
        label = LABELS.index(rows[i]["label"])
        keep = [j for j, q in enumerate(routes) if q.action == label]
        if not keep:
            raise ValueError("unavailable action")
        # The scene score cancels between all routes of the same class.
        yield i, [routes[j] for j in keep], (scene, [objects[j] for j in keep], [second[j] for j in keep])


def rerank(anchor, conditional):
    """Keep first-action probabilities exactly frozen. Replace only within-action plans."""
    if anchor.keys() != conditional.keys():
        raise ValueError("decision mismatch")
    result = {}
    for i, (probs, before) in anchor.items():
        after = conditional[i][1]
        if [q.action for q in before] != [q.action for q in after]:
            raise ValueError("action mismatch")
        result[i] = probs, after
    return result


@torch.inference_mode()
def slot_options(weights, items, rows, cards):
    """Expose the conditional model's best branch for each hypothetical slot."""
    if not items:
        return {}
    scores = route.logits(weights, route.tensors(items)).softmax(1)
    output = {}
    for (i, routes, _), probs in zip(items, scores, strict=True):
        view = chain.visible(rows[i])
        values = probs[:len(routes)].tolist()
        options = {}
        for action, features in ((BUY, operations.buy_options(view, cards)),
                                 (SELL, operations.sale_options(view, cards))):
            if LABELS[action] not in rows[i]["allowed"]:
                continue
            slots = []
            for j, x in enumerate(features):
                masses = {}
                for q, p in zip(routes, values, strict=True):
                    if q.action != action or (q.target if action == BUY else q.sold) != j:
                        continue
                    # A buy is a single branch per slot. For a sale pool the
                    # targets of each possible follow-up, exactly as route.choose.
                    m = masses.setdefault(q.follow, [0., -1., None])
                    m[0] += p
                    if p > m[1]:
                        m[1:] = [p, q]
                mass, _, plan = max(masses.values(), key=lambda m: m[0])
                slots.append(dict(logit=math.log(mass), x=x, follow=plan.follow, target=plan.target))
            options[action] = slots
        output[i] = options
    return output


def grade(rows, predictions):
    """Only score a stop if rolling again was offered, with an observed alternative."""
    expected = [i for i, r in enumerate(rows) if sum(chain.mask_for(r)) > 1]
    if sorted(predictions) != expected:
        raise ValueError("misaligned predictions")
    cm = [[0]*len(LABELS) for _ in LABELS]
    nll, top3, buy_slots, sale_slots, chains, mapped, complete = 0., 0, 0, 0, 0, 0, 0
    repeat = [[0, 0], [0, 0]]
    conditional = dict(buy=0, sell=0, follow=0, observed=0, sellBuy=0)
    for i in expected:
        row = rows[i]
        probs, plans = predictions[i]
        legal = chain.mask_for(row)
        if (not math.isclose(sum(probs), 1.) or any(not math.isfinite(p) or p < 0 or ok != (p > 0)
                for p, ok in zip(probs, legal, strict=True))
                or [q.action for q in plans] != [a for a, ok in enumerate(legal) if ok]):
            raise ValueError("invalid prediction")
        actual = LABELS.index(row["label"])
        ranking = sorted((q.action for q in plans), key=probs.__getitem__, reverse=True)
        picked = ranking[0]
        plan = next(q for q in plans if q.action == picked)
        given = next(q for q in plans if q.action == actual)
        cm[actual][picked] += 1
        nll -= math.log(probs[actual])
        top3 += actual in ranking[:3]
        if row["linked"] and rows[i-1]["label"] == "refresh" and legal[ROLL]:
            repeat[int(actual == ROLL)][int(picked == ROLL)] += 1
        if actual == BUY:
            buy_slots += picked == BUY and plan.target == row["boughtSlot"]
            conditional["buy"] += given.target == row["boughtSlot"]
        if actual == SELL:
            sold = picked == SELL and plan.sold == row["soldSlot"]
            sale_slots += sold
            conditional["sell"] += given.sold == row["soldSlot"]
            linked = i+1 < len(rows) and rows[i+1]["linked"]
            if linked:
                conditional["observed"] += 1
                conditional["follow"] += given.follow == LABELS.index(rows[i+1]["label"])
            if linked and rows[i+1]["label"] == "buy":
                target = rows[i+1].get("previousShopSlot")
                chains += 1
                mapped += target is not None
                complete += sold and plan.follow == BUY and target is not None and plan.target == target
                conditional["sellBuy"] += (given.sold == row["soldSlot"] and given.follow == BUY
                                           and target is not None and given.target == target)
    return dict(n=len(expected), hits=sum(cm[k][k] for k in range(len(cm))), top3=top3,
                nll=nll/len(expected) if expected else None, confusion=cm, repeat=repeat,
                falseSales=sum(r[SELL] for r in cm)-cm[SELL][SELL],
                missedSales=sum(cm[SELL])-cm[SELL][SELL], buySlots=buy_slots, saleSlots=sale_slots,
                upgrades=cm[UPGRADE][UPGRADE], sellBuy=chains, mapped=mapped, complete=complete,
                givenAction=conditional)
