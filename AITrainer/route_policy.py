"""Compare routes using only the menu and minions visible before a shop action."""
import math
from dataclasses import dataclass
from collections import Counter

import torch

import actions
from directions import Situation
import operations
from chain_policy import BUY, SPELL, SELL, ROLL, UPGRADE, LABELS, mask_for, windows
from price_walkforward import EPOCHS, guard


@dataclass(frozen=True)
class Menu:
    """Prices aligned to the shop, never to the actual selection. None means unverified."""
    buy: tuple
    spell: int | None
    roll: int | None
    upgrade: int | None
    situation: Situation | None = None


def menu(before, prices):
    slots = {kind: [unit["token"] for unit in before[zone]]
             for kind, zone in (("buy", "shop"), ("spell", "spells"))}
    tokens = slots["buy"] + slots["spell"]
    if any(type(t) is not int or t <= 0 for t in tokens) or len(set(tokens)) != len(tokens):
        raise ValueError("ambiguous price slot")
    mapped = {k: {} for k in slots}
    buttons = {}
    for p in prices:
        kind, cost = p["kind"], p.get("cost")
        if cost is not None and (type(cost) is not int or cost < 0):
            raise ValueError("invalid price")
        if before.get("gold") is not None and cost is not None and cost > before["gold"]:
            cost = None
        if kind in slots:
            targets = p.get("targets")
            if not targets:
                raise ValueError("missing price targets")
            for token in targets:
                if type(token) is not int or token not in slots[kind] or token in mapped[kind]:
                    raise ValueError("unknown or duplicate price target")
                mapped[kind][token] = cost
        elif kind in ("refresh", "upgrade") and kind not in buttons:
            buttons[kind] = cost
        else:
            raise ValueError("ambiguous action price")
    if mapped["buy"] and len(mapped["buy"]) != len(slots["buy"]):
        raise ValueError("incomplete purchase menu")
    offers = tuple(mapped["buy"].get(t) for t in slots["buy"])
    spells = list(mapped["spell"].values())
    cheapest = min(spells) if spells and None not in spells else None
    return Menu(offers, cheapest, buttons.get("refresh"), buttons.get("upgrade"))


@dataclass(frozen=True)
class Route:
    action: int
    sold: int | None
    follow: int | None
    target: int | None
    cost: int | None
    left: int | None
    assumed: bool

    @property
    def kind(self):
        return self.action if self.follow is None else self.follow


def enumerate_routes(r, allowed, prices):
    """No gold is invented for a missing quote. After-sale actions are hypotheses."""
    if len(prices.buy) != len(r["shop"]) or not any(allowed):
        raise ValueError("incomplete decision")
    if (allowed[SELL] and not r["board"]) or (allowed[BUY] and not r["shop"]):
        raise ValueError("missing objects")
    gold = r["gold"]

    def option(kind, sold=None, target=None):
        projected = sold is not None
        cost = prices.buy[target] if kind == BUY else {
            SPELL: prices.spell, ROLL: prices.roll, UPGRADE: prices.upgrade, SELL: None}[kind]
        assumed = projected or kind == SELL
        cash = None if gold is None else gold + int(projected)
        left = cash-cost if cash is not None and cost is not None and cost <= cash else None
        return Route(SELL if projected else kind, sold, kind if projected else None, target,
                     cost, left, assumed)

    for action, enabled in enumerate(allowed):
        if not enabled:
            continue
        if action == BUY:
            for j in range(len(r["shop"])):
                yield option(BUY, target=j)
        elif action != SELL:
            yield option(action)
        else:
            for i in range(len(r["board"])):
                if r["hand"] < 10:
                    for j in range(len(r["shop"])):
                        yield option(BUY, i, j)
                    if r["spells"]:
                        yield option(SPELL, i)
                if len(r["board"]) > 1:
                    yield option(SELL, i)
                yield option(ROLL, i)
                if r["tier"] < 6 or allowed[UPGRADE]:
                    yield option(UPGRADE, i)


def log_prior(routes):
    """A uniform prior within each decision, independent of branch multiplicity."""
    widths = Counter((q.sold, q.follow) for q in routes if q.action == SELL)
    follows = Counter(sold for sold, _ in widths)
    buys = sum(q.action == BUY for q in routes)
    return [-math.log(len(follows)*follows[q.sold]*widths[q.sold, q.follow]) if q.action == SELL
            else -math.log(buys) if q.action == BUY else 0. for q in routes]


def conservative(probs):
    """Keep the board on ties. Choose among actual alternatives, never invent a pass."""
    if probs[SELL] > .5:
        return SELL
    return max((i for i in range(len(LABELS)) if i != SELL), key=probs.__getitem__)


def matching(routes, row, nxt):
    """Marginalize unknown follow-ups. Never turn a break into a negative label."""
    kind = LABELS.index(row["label"])
    chosen = [q.action == kind for q in routes]
    if kind == BUY:
        chosen = [ok and q.target == row["boughtSlot"] for ok, q in zip(chosen, routes)]
    if kind == SELL:
        chosen = [ok and q.sold == row["soldSlot"] for ok, q in zip(chosen, routes)]
        if nxt and nxt["linked"]:
            follow = LABELS.index(nxt["label"])
            target = nxt.get("previousShopSlot") if follow == BUY else None
            refined = [ok and q.follow == follow and (target is None or q.target == target)
                       for ok, q in zip(chosen, routes)]
            # An effect can create an option that did not exist at the time of planning.
            if any(refined):
                chosen = refined
    if not any(chosen):
        raise ValueError("observed action has no corresponding candidate")
    return chosen


# The first action sees only ordinary context. Target and resource features are
# shared across direct and after-sale choices so rare combinations can borrow evidence.
BUDGET = ("quoted", "free", "exact", "one_left", "three_left", "below_three")
SALE = ("fills_gold_gap", "opens_slot", "stronger_replacement", "weak_share")
FOLLOW = ("bias", "projected_gold", "full", "has_quote", "no_hand_space", "max_tier")


def describe(r, cards, last, routes):
    x = [1.] + actions.encode(r, cards, last)
    sale = operations.sale_options(r, cards)
    buys = {slot: operations.buy_options(r, cards, slot) for slot in {q.sold for q in routes if q.kind == BUY}}
    largest = max(r["boardStrength"], default=0)
    gold, full = r["gold"], len(r["board"]) == 7
    max_tier = r["tier"] >= 6 and not any(q.kind == UPGRADE for q in routes)
    common, follow = [], []
    for q in routes:
        s, t = q.sold, q.target
        after = s is not None
        cost, left = q.cost, q.left
        fields = list(sale[s]) if after else [0.]*len(operations.SELL)
        fields.extend(buys[s][t] if t is not None else [0.]*len(operations.BUY))
        fields.extend([cost is not None, cost == 0, left == 0, left == 1, left == 3,
                       left is not None and left < 3])
        # Three gold is just a benchmark for an unquoted minion. Discounts can differ.
        fields.extend([after and t is not None and cost is None and gold == 2,
                       after and full, after and t is not None and r["strength"][t] > r["boardStrength"][s],
                       (1-r["boardStrength"][s]/largest) if after and largest else 0.])
        common.append(fields)
        follow.append([1., min(11, gold+1)/10 if gold is not None else 0., full,
                       cost is not None, r["hand"] >= 10, max_tier] if after else [0.]*len(FOLLOW))
    return x, common, follow


def batches(rows, menus, cards):
    if len(rows) != len(menus):
        raise ValueError("menu alignment")
    for i, view, last, _, _ in windows(rows):
        allowed = mask_for(rows[i])
        routes = list(enumerate_routes(view, allowed, menus[i]))
        scene, objects, second = describe(view, cards, last, routes)
        if menus[i].situation is not None:
            extra, features = menus[i].situation.features(view, routes)
            scene.extend(extra)
            for values, more in zip(objects, features, strict=True):
                values.extend(more)
        yield i, routes, (scene, objects, second)


def tensors(decisions):
    """Pack variable route sets into a single flat table with a small padded index."""
    table = [q for _, routes, _ in decisions for q in routes]
    if not table:
        raise ValueError("empty training or evaluation split")
    def floats(items):
        return torch.tensor(items, dtype=torch.double)
    counts = [len(routes) for _, routes, _ in decisions]
    index = torch.full((len(counts), max(counts)), -1, dtype=torch.long)
    start = 0
    for i, count in enumerate(counts):
        index[i, :count] = torch.arange(start, start+count)
        start += count
    return dict(index=index, owner=torch.arange(len(counts)).repeat_interleave(torch.tensor(counts)),
                action=torch.tensor([q.action for q in table]), kind=torch.tensor([q.kind for q in table]),
                scene=floats([v[0] for _, _, v in decisions]),
                objects=floats([a for _, _, v in decisions for a in v[1]]),
                second=floats([a for _, _, v in decisions for a in v[2]]),
                prior=floats([z for _, routes, _ in decisions for z in log_prior(routes)]))


def logits(w, data):
    base = data["scene"] @ w["scene"]
    z = base[data["owner"], data["action"]] + data["objects"] @ w["objects"]
    z = z + (data["second"] * w["second"][data["kind"]]).sum(1) + data["prior"]
    index = data["index"]
    return z[index].masked_fill(index < 0, -torch.inf)


def fit(rows, menus, cards):
    guard()
    return fit_decisions(rows, list(batches(rows, menus, cards)))


def fit_decisions(rows, items, auxiliary=None):
    """Allow controlled feature and loss comparisons with the same route optimizer."""
    if [i for i, _, _ in items] != list(range(len(rows))):
        raise ValueError("training decision alignment")
    data = tensors(items)
    truth = torch.zeros_like(data["index"], dtype=torch.bool)
    for i, routes, _ in items:
        nxt = rows[i+1] if i+1 < len(rows) else None
        truth[i, :len(routes)] = torch.tensor(matching(routes, rows[i], nxt))

    def zeros(*shape):
        return torch.zeros(*shape, dtype=torch.double, requires_grad=True)

    w = dict(scene=zeros(data["scene"].size(1), len(LABELS)), objects=zeros(data["objects"].size(1)),
             second=zeros(len(LABELS), len(FOLLOW)))
    optimizer = torch.optim.Adam(w.values(), lr=.035, weight_decay=.015)
    for epoch in range(EPOCHS):
        if epoch % 8 == 0:
            guard()
        scores = logits(w, data)
        loss = (scores.logsumexp(1) - scores.masked_fill(~truth, -torch.inf).logsumexp(1)).mean()
        if auxiliary is not None:
            loss = loss + auxiliary(scores)
        if not torch.isfinite(loss):
            raise ValueError("non-finite route loss")
        optimizer.zero_grad()
        loss.backward()
        optimizer.step()
    return {k: v.detach() for k, v in w.items()}


def choose(routes, probabilities):
    """Sum before taking argmax so buying many different targets cannot hide a buy."""
    branches, actions_mass = {}, [0.]*len(LABELS)
    for q, p in zip(routes, probabilities, strict=True):
        actions_mass[q.action] += p
        key = (q.action, q.sold, q.follow)
        if key not in branches:
            branches[key] = [0., -1., None]
        info = branches[key]
        info[0] += p
        if p > info[1]:
            info[1:] = [p, q]
    best = {}
    for (action, _, _), (total, _, route) in branches.items():
        if action not in best or total > best[action][0]:
            best[action] = (total, route)
    return actions_mass, [best[k][1] for k in sorted(best)]


@torch.inference_mode()
def predict(weights, rows, menus, cards):
    guard()
    items = [item for item in batches(rows, menus, cards) if sum(mask_for(rows[item[0]])) > 1]
    return predict_decisions(weights, items)


@torch.inference_mode()
def predict_decisions(weights, items):
    if not items:
        return {}
    scores = logits(weights, tensors(items)).softmax(1)
    output = {}
    for (i, routes, _), prob in zip(items, scores, strict=True):
        output[i] = choose(routes, prob[:len(routes)].tolist())
    return output
