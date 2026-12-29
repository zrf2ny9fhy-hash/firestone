"""Offline shop imitation. Forecast a sale from the current board, then re-read after confirmation."""
import torch

import actions
import operations
from price_walkforward import EPOCHS, guard
from price_probe import price_vector

LABELS = actions.LABELS
BUY, SPELL, SELL, ROLL, UPGRADE = range(5)
assert LABELS == ("buy", "spell", "sell", "refresh", "upgrade")
EXTRA = ("projected", "two_gold", "three_gold", "streak", "stronger_than_weakest",
         "battlecry_space", "pair_density", "max_shared", "power_change", "pair_change",
         "free_roll", "buy_still_in_budget", "spell_still_in_budget", "roll_uses_rest")
ROLL_FIELDS = ("tier", "gold", "full", "peak_strength", "same", "pair", "tribe",
               "streak", "power_change", "free_roll", "buy_still_in_budget", "roll_uses_rest")
ROLL_COLUMNS = [(actions.FEATURES + EXTRA).index(k) for k in ROLL_FIELDS]
FIELDS = ("turn", "tier", "hand", "board", "shop", "strength", "stars", "spells",
          "boardStrength", "boardStars", "golden", "protectedUnit")


def visible(row):
    # Keep the interface to both ranking heads independent of labels and trace answers.
    r = {key: row[key] for key in FIELDS}
    r["gold"] = row.get("gold")
    r["entered"] = row["entered"] if row["linked"] else [False] * len(r["board"])
    if any(len(r[key]) != len(r["board"]) for key in
           ("boardStrength", "boardStars", "protectedUnit", "golden", "entered")):
        raise ValueError("board alignment")
    return r


def windows(rows):
    """Only an observed, uninterrupted action can enter the next decision's history."""
    last_row, streak = None, 0
    for i, row in enumerate(rows):
        if type(row.get("linked")) is not bool:
            raise ValueError("missing continuity flag")
        if row["linked"]:
            if last_row is None or any(row[k] != last_row[k] for k in ("group", "turn")):
                raise ValueError("broken action chain")
        else:
            last_row = None
        last = last_row["label"] if last_row is not None else None
        streak = streak + 1 if last == "refresh" else 0
        yield i, visible(row), last, streak, visible(last_row) if last_row else None
        last_row = row


def project(r, sold):
    # A hypothetical +1 sale. Do not bring future prices, masks, or targets into this state.
    if type(sold) is not int or not 0 <= sold < len(r["board"]):
        raise ValueError("invalid sale slot")
    result = r.copy()
    for field in ("board", "boardStrength", "boardStars", "golden", "protectedUnit", "entered"):
        result[field] = r[field][:sold] + r[field][sold+1:]
    if r["gold"] is not None:
        result["gold"] += 1
    return result


def min_cost(menu, kind):
    values = [p.get("cost") for p in menu if p["kind"] == kind]
    if values and all(type(c) is int and c >= 0 for c in values):
        return min(values)
    return None


def features(r, cards, last, streak, previous, menu, projected=False):
    base = actions.encode(r, cards, last)
    shared = max((operations.shares(cards, c, r["board"]) for c in r["shop"]), default=0)
    peak = max(r["strength"], default=0)
    weak = min(r["boardStrength"], default=0)
    pairs = sum(r["board"].count(c) >= 2 for c in r["shop"])
    # Relative change is meaningful only when we observed the preceding reroll.
    delta, pair_delta = 0, 0
    if streak:
        delta = peak - max(previous["strength"], default=0)
        pair_delta = pairs - sum(previous["board"].count(c) >= 2 for c in previous["shop"])
    gold = r["gold"]
    roll = min_cost(menu, "refresh")
    remaining = gold - roll if gold is not None and roll is not None else None

    def affordable(kind):
        price = min_cost(menu, kind)
        return remaining is not None and price is not None and price <= remaining

    extra = [projected, gold == 2, gold == 3, min(streak, 4)/4,
             bool(r["board"]) and peak > weak,
             len(r["board"]) < 7 and any(operations.has(cards, c, "BATTLECRY") for c in r["shop"]),
             pairs/max(1, len(r["shop"])), shared,
             max(-1, min(1, delta/20)), max(-1, min(1, pair_delta)), roll == 0,
             affordable("buy"), affordable("spell"), remaining == 0]
    return base + extra


def mask_for(row):
    allowed = set(row["allowed"])
    if not allowed or not allowed <= set(LABELS):
        raise ValueError("invalid menu")
    return [a in allowed for a in LABELS]


def roll_inputs(values, allowed):
    return [values[i] for i in ROLL_COLUMNS] + [v for i, v in enumerate(allowed) if i != ROLL]


def train_roll(steps):
    """All optional refreshes supervise a separate stop/continue choice, including first rolls."""
    guard()
    samples = [(roll_inputs(x, mask), int(y == ROLL)) for x, mask, y in steps if mask[ROLL]]
    if len({y for _, y in samples}) < 2:
        return None
    x = torch.tensor([v for v, _ in samples], dtype=torch.double)
    y = torch.tensor([k for _, k in samples], dtype=torch.double)
    w = torch.zeros(x.shape[1], dtype=torch.double, requires_grad=True)
    b = torch.zeros((), dtype=torch.double, requires_grad=True)
    optimizer = torch.optim.Adam([w, b], lr=.035, weight_decay=.03)
    for epoch in range(EPOCHS):
        if epoch == EPOCHS//2:
            guard()
        optimizer.zero_grad()
        loss = torch.nn.functional.binary_cross_entropy_with_logits(x @ w + b, y)
        loss.backward()
        optimizer.step()
    return dict(w=w.detach(), b=b.detach())


def combine_roll(weights, prices, values, masks, streaks):
    # Use the specialist only for an optional repeat. Keep the price model's
    # relative preference among non-roll alternatives (including illegal zeros).
    result = prices.softmax(1)
    if weights is None:
        return result
    for i, (x, allowed, streak) in enumerate(zip(values, masks, streaks, strict=True)):
        if not streak or not allowed[ROLL]:
            continue
        v = torch.tensor(roll_inputs(x, allowed), dtype=torch.double)
        prob = torch.sigmoid(v @ weights["w"] + weights["b"])
        stop = prices[i].clone()
        stop[ROLL] = -torch.inf
        result[i] = (1-prob) * stop.softmax(0)
        result[i, ROLL] = prob
    return result


def train(rows, menus, cards):
    """Use prior groups only. Simulated follow-ups have no future mask."""
    if len(rows) != len(menus):
        raise ValueError("price alignment")
    steps, priced, projections, sales, purchases = [], [], [], [], []
    for i, r, last, streak, prev in windows(rows):
        row = rows[i]
        label, mask = LABELS.index(row["label"]), mask_for(row)
        if not mask[label]:
            raise ValueError("unavailable training label")
        if sum(mask) > 1:
            x = features(r, cards, last, streak, prev, menus[i])
            steps.append((x, mask, label))
            priced.append((x[:len(actions.FEATURES)] + price_vector(r, menus[i]), mask, label))
        if label == BUY and last != "sell" and len(r["shop"]) > 1:
            purchases.append((i, operations.buy_options(r, cards), row["boughtSlot"]))
        if label != SELL:
            continue
        slot = row["soldSlot"]
        if len(r["board"]) > 1:
            sales.append((i, operations.sale_options(r, cards), slot))
        if i+1 >= len(rows) or not rows[i+1]["linked"]:
            continue
        nxt = rows[i+1]
        x = features(project(r, slot), cards, "sell", 0, None, (), projected=True)
        projections.append((x, [True]*len(LABELS), LABELS.index(nxt["label"])))
        if nxt["label"] == "buy" and len(r["shop"]) > 1 and "previousShopSlot" in nxt:
            purchases.append((i, operations.buy_options(r, cards, slot), nxt["previousShopSlot"]))

    def fit(examples, width):
        guard()
        mask = torch.tensor([m for _, m, _ in examples])
        y = torch.tensor([label for _, _, label in examples])
        # Python floats must not round through float32 before the paired comparison.
        x = torch.tensor([v[:width] for v, _, _ in examples], dtype=torch.double)
        if not torch.isfinite(x).all() or x.shape[1] != width:
            raise ValueError("invalid shop features")
        return actions.fit("linear", (x, mask, y), EPOCHS)

    if not steps:
        raise ValueError("no training decisions")
    width = len(actions.FEATURES) + len(EXTRA)
    weights = dict(base=fit(steps, len(actions.FEATURES)), prices=fit(priced, len(priced[0][0])),
                   roll=train_roll(steps), context=fit(steps, width), joint=fit(steps+projections, width))
    for task, samples in (("sell_slot", sales), ("buy_slot", purchases)):
        guard()
        weights[task] = operations.fit(task, samples, EPOCHS) if samples else None
    return weights, dict(steps=len(steps), projections=len(projections),
                         sales=len(sales), purchases=len(purchases))


def rank(weights, options):
    if not options:
        return None
    if len(options) == 1:
        return 0
    if weights is None:
        return None
    return int((torch.tensor(options, dtype=torch.double) @ weights["w"]).argmax())


@torch.inference_mode()
def predict(weights, rows, menus, cards):
    """Read the current view, never its label. A previous label is history after a confirmed step."""
    if len(rows) != len(menus):
        raise ValueError("price alignment")
    indices, inputs, masks, streaks, hypothetical, slots = [], [], [], [], [], []
    for i, r, last, streak, prev in windows(rows):
        mask = mask_for(rows[i])
        if sum(mask) < 2:
            continue
        indices.append(i)
        inputs.append(features(r, cards, last, streak, prev, menus[i]))
        masks.append(mask)
        streaks.append(streak)
        if not mask[SELL]:
            continue
        sold = rank(weights["sell_slot"], operations.sale_options(r, cards))
        if sold is not None:
            hypothetical.append(features(project(r, sold), cards, "sell", 0, None, (), projected=True))
            slots.append((len(indices)-1, sold, r))
    if not inputs:
        return {}
    x = torch.tensor(inputs, dtype=torch.double)
    legal = torch.tensor(masks)
    scores = {}
    for name in ("base", "context", "joint"):
        v = x[:, :len(actions.FEATURES)] if name == "base" else x
        scores[name] = actions.infer("linear", weights[name], v, legal).softmax(1).tolist()
    costs = torch.tensor([price_vector(visible(rows[i]), menus[i]) for i in indices], dtype=torch.double)
    priced = torch.cat([x[:, :len(actions.FEATURES)], costs], dim=1)
    prices = actions.infer("linear", weights["prices"], priced, legal)
    scores["prices"] = prices.softmax(1).tolist()
    scores["policy"] = combine_roll(weights["roll"], prices, inputs, masks, streaks).tolist()
    results = {i: dict(streak=streaks[j], plan=None, **{k: s[j] for k, s in scores.items()})
               for j, i in enumerate(indices)}
    if hypothetical:
        h = torch.tensor(hypothetical, dtype=torch.double)
        # The real next menu is unavailable. No recommendation is executable at this point.
        mask = torch.ones((len(h), len(LABELS)), dtype=torch.bool)
        follows = actions.infer("linear", weights["joint"], h, mask).argmax(1).tolist()
        for (j, sold, r), follow in zip(slots, follows, strict=True):
            target = rank(weights["buy_slot"], operations.buy_options(r, cards, sold)) if follow == BUY else None
            results[indices[j]]["plan"] = dict(sold=sold, follow=follow, target=target)
    return results
