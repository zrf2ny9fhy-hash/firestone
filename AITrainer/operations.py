"""Offline, pre-decision models for selling, its follow-up and reroll runs."""
import json
from pathlib import Path
import sys

import torch
from torch.nn import functional as F

from actions import encode, FEATURES, LABELS
from recruit import partition, check_scene
from recruit_catalog import verify

CONTEXT = FEATURES + ("streak", "new_unit", "new_cry", "weakest", "at_two",
                      "buy_option", "refresh_option", "spell_option", "upgrade_option")
SELL = ("strength", "relative", "weakest", "stars", "golden", "protected", "battlecry",
        "new", "new_cry", "same_board", "same_shop", "shared_race", "position")
BUY = ("strength", "strongest", "stars", "battlecry", "deathrattle", "same", "pair",
       "shared_race", "cry_space", "after_sale_cry", "after_sale_shared", "sold_same")
SCHEMAS = {"sell_now": CONTEXT, "sell_slot": SELL,
           "follow": CONTEXT + SELL, "buy_slot": BUY, "reroll": CONTEXT}
CLASSES = {"sell_now": ("other", "sell"), "reroll": ("pause", "refresh"), "follow": LABELS}
EPOCHS = (8, 24, 64)


def shares(cards, key, others):
    races = set(cards[key].get("races", []))
    def match(c):
        other = set(cards[c].get("races", []))
        return bool(races and other and (races & other or "ALL" in races | other))
    return sum(map(match, others)) / 7


def has(cards, key, tag):
    return tag in cards[key].get("mechanics", [])


def context(r, cards, last, streak):
    board = r["board"]
    cry = any(new and has(cards, c, "BATTLECRY") for c, new in zip(board, r["entered"]))
    return encode(r, cards, last) + [
        min(4, streak)/4, any(r["entered"]), cry,
        min(60, min(r["boardStrength"], default=0))/60, r.get("gold") == 2,
        *(k in r["allowed"] for k in ("buy", "refresh", "spell", "upgrade"))]


def sale_options(r, cards):
    board, stats = r["board"], r["boardStrength"]
    options = []
    for i, c in enumerate(board):
        new, cry = r["entered"][i], has(cards, c, "BATTLECRY")
        others = board[:i] + board[i+1:]
        options.append([min(60, stats[i])/60, stats[i]/max(1, max(stats)),
                        stats[i] == min(stats), r["boardStars"][i]/7,
                        r["golden"][i], r["protectedUnit"][i], cry, new, new and cry,
                        c in others, c in r["shop"], shares(cards, c, others), i/6])
    return options


def buy_options(r, cards, sold=None):
    # For a planned sale, remove only that unit. No post-sale state is consulted.
    board = list(r["board"])
    removed = board.pop(sold) if sold is not None else None
    options = []
    for i, c in enumerate(r["shop"]):
        cry = has(cards, c, "BATTLECRY")
        shared = shares(cards, c, board)
        options.append([min(60, r["strength"][i])/60, r["strength"][i] == max(r["strength"]),
                        r["stars"][i]/7, cry, has(cards, c, "DEATHRATTLE"), c in board,
                        board.count(c) >= 2, shared, cry and len(board) < 7,
                        sold is not None and cry, shared if sold is not None else 0, removed == c])
    return options


def timeline(rows, cards):
    previous, streak = None, 0
    for i, r in enumerate(rows):
        if r["label"] not in r["allowed"] or not set(r["allowed"]) <= set(LABELS):
            raise ValueError("invalid action")
        if any(len(r[k]) != len(r["board"]) for k in
               ("boardStrength", "boardStars", "entered", "golden", "protectedUnit")):
            raise ValueError("misaligned board")
        if r["linked"] and (previous is None or any(previous[k] != r[k] for k in ("turn", "group"))):
            raise ValueError("broken sequence")
        last = previous["label"] if r["linked"] else None
        streak = streak+1 if last == "refresh" else 0
        yield i, r, context(r, cards, last, streak), last, streak
        previous = r


def examples(rows, cards):
    """Return (index, features, label). Keep paths on the same whole-game split."""
    sets = {k: [] for k in SCHEMAS}
    for i, r, ctx, last, _ in timeline(rows, cards):
        allowed = set(r["allowed"])
        selling = r["label"] == "sell"
        if "sell" in allowed and len(allowed) > 1 and r["board"]:
            sets["sell_now"].append((i, ctx, int(selling)))
        if last == "refresh" and "refresh" in allowed and len(allowed) > 1:
            sets["reroll"].append((i, ctx, int(r["label"] == "refresh")))
        if r["label"] == "buy" and last != "sell" and len(r["shop"]) > 1:
            sets["buy_slot"].append((i, buy_options(r, cards), r["boughtSlot"]))
        if not selling:
            continue
        choices = sale_options(r, cards)
        if not 0 <= r["soldSlot"] < len(choices):
            raise ValueError("invalid sale slot")
        if len(choices) > 1:
            sets["sell_slot"].append((i, choices, r["soldSlot"]))
        if i+1 == len(rows) or not rows[i+1]["linked"]:
            continue
        nxt = rows[i+1]
        sold = r["soldSlot"]
        sets["follow"].append((i, ctx + choices[sold], LABELS.index(nxt["label"])))
        if nxt["label"] == "buy" and len(r["shop"]) > 1 and "previousShopSlot" in nxt:
            target = nxt["previousShopSlot"]
            if not (0 <= target < len(r["shop"]) and 0 <= nxt["boughtSlot"] < len(nxt["shop"])
                    and r["shop"][target] == nxt["shop"][nxt["boughtSlot"]]):
                raise ValueError("shop instance drift")
            sets["buy_slot"].append((i, buy_options(r, cards, sold), target))
    return sets


def pack(task, samples):
    _, inputs, targets = zip(*samples)
    y = torch.tensor(targets)
    if task in CLASSES:
        x = torch.tensor(inputs, dtype=torch.double)
        mask = torch.ones(len(y), len(CLASSES[task]), dtype=torch.bool)
    else:
        x = torch.nn.utils.rnn.pad_sequence([torch.tensor(v, dtype=torch.double) for v in inputs],
                                            batch_first=True)
        mask = torch.arange(x.shape[1])[None, :] < torch.tensor(list(map(len, inputs)))[:, None]
    if (x.shape[-1] != len(SCHEMAS[task]) or not torch.isfinite(x).all()
            or (y < 0).any() or (y >= mask.size(1)).any() or not mask.gather(1, y[:, None]).all()):
        raise ValueError("invalid candidates")
    return x, mask, y


def logits(weights, data):
    x, mask, _ = data
    scores = x @ weights["w"] + weights["bias"]
    return scores.masked_fill(~mask, -torch.inf)


def loss(task, scores, y):
    # Each observed class gets equal total weight for imbalanced binary choices.
    weights = None
    if task in ("sell_now", "reroll"):
        weights = 1 / torch.bincount(y, minlength=2).double().clamp_min(1)
    return F.cross_entropy(scores, y, weight=weights)


def fit(task, samples, epochs):
    data = pack(task, samples)
    shape = (len(SCHEMAS[task]),)
    if task in CLASSES:
        shape += (len(CLASSES[task]),)
    w = torch.zeros(shape, dtype=torch.double, requires_grad=True)
    b = torch.zeros(shape[1:], dtype=torch.double, requires_grad=task in CLASSES)
    params = {"w": w, "bias": b}
    optimizer = torch.optim.Adam(params.values(), lr=.035, weight_decay=.03)
    for _ in range(epochs):
        optimizer.zero_grad()
        loss(task, logits(params, data), data[2]).backward()
        optimizer.step()
    return {k: v.detach() for k, v in params.items()}


def train(train_set, valid_set):
    models = {}
    for task in SCHEMAS:
        check_scene()
        a, b = train_set[task], valid_set[task]
        if not a or not b:
            continue
        if task in ("sell_now", "reroll") and len({y for _, _, y in a}) < 2:
            continue
        valid = pack(task, b)
        losses = {n: loss(task, logits(fit(task, a, n), valid), valid[2]).item() for n in EPOCHS}
        epochs = min(losses, key=losses.get)
        models[task] = dict(epochs=epochs, validation=losses, weights=fit(task, a+b, epochs))
    return models


def forecast(models, r, cards, ctx, last):
    """Score hypothetical plans without consulting any current or future labels."""
    def pick(task, values):
        data = pack(task, [(0, values, 0)])
        return int(logits(models[task]["weights"], data).argmax())

    plan = {}
    allowed = set(r["allowed"])
    if last == "refresh" and "refresh" in allowed and len(allowed) > 1 and "reroll" in models:
        plan["reroll"] = pick("reroll", ctx)
    if len(r["shop"]) > 1 and "buy_slot" in models and "buy" in allowed:
        plan["buy_slot"] = pick("buy_slot", buy_options(r, cards))
    if "sell" not in allowed or not r["board"]:
        return plan
    if len(allowed) > 1 and "sell_now" in models:
        plan["sell_now"] = pick("sell_now", ctx)
    choices = sale_options(r, cards)
    if len(choices) > 1 and "sell_slot" not in models:
        return plan
    slot = pick("sell_slot", choices) if len(choices) > 1 else 0
    plan["sell_slot"] = slot
    if "follow" in models:
        plan["follow"] = pick("follow", ctx + choices[slot])
    if len(r["shop"]) > 1 and "buy_slot" in models:
        plan["planned_slot"] = pick("buy_slot", buy_options(r, cards, slot))
    return plan


def observable_points(rows, plans):
    return [i for i, r in enumerate(rows[:-1]) if rows[i+1]["linked"]
                  and len(r["board"]) > 1 and len(r["shop"]) > 1
                  and "sell_now" in plans[i] and "planned_slot" in plans[i] and "follow" in plans[i]
                  and not (r["label"] == "sell" and rows[i+1]["label"] == "buy"
                           and "previousShopSlot" not in rows[i+1])]


def evaluate(models, rows, cards):
    plans = [forecast(models, r, cards, ctx, last)
             for _, r, ctx, last, _ in timeline(rows, cards)]
    tasks = examples(rows, cards)
    pred = {k: {} for k in SCHEMAS}
    for k, samples in tasks.items():
        for i, _, _ in samples:
            key = "planned_slot" if k == "buy_slot" and rows[i]["label"] == "sell" else k
            if key in plans[i]:
                pred[k][i] = plans[i][key]
    slots = pred["sell_slot"]
    metrics = {}
    for k, samples in tasks.items():
        samples = [e for e in samples if e[0] in pred[k]]
        if not samples:
            continue
        hits = [pred[k][i] == y for i, _, y in samples]
        metrics[k] = dict(n=len(hits), correct=sum(hits))
        if k in CLASSES:
            metrics[k]["matrix"] = [[sum(y == a and pred[k][i] == b for i, _, y in samples)
                                     for b in range(len(CLASSES[k]))] for a in range(len(CLASSES[k]))]
        else:
            key = "boardStrength" if k == "sell_slot" else "strength"
            rule = min if k == "sell_slot" else max
            metrics[k]["rule"] = sum(rows[i][key].index(rule(rows[i][key])) == y for i, _, y in samples)
    chains = [(i, y) for i, _, y in tasks["buy_slot"] if rows[i]["label"] == "sell"
              and i in pred["buy_slot"] and i in pred["follow"] and i in slots]
    joint = dict(n=len(chains), sold=sum(slots[i] == rows[i]["soldSlot"] for i, _ in chains),
                 buy=sum(pred["follow"][i] == LABELS.index("buy") for i, _ in chains),
                 target=sum(pred["buy_slot"][i] == y for i, y in chains),
                 rule=sum(rows[i]["strength"].index(max(rows[i]["strength"])) == y for i, y in chains))
    both = [(i, y) for i, y in chains if slots[i] == rows[i]["soldSlot"]
            and pred["follow"][i] == LABELS.index("buy") and pred["buy_slot"][i] == y]
    joint["sale_and_purchase"] = len(both)
    joint["with_gate_n"] = sum(i in pred["sell_now"] for i, _ in chains)
    joint["with_gate_correct"] = sum(pred["sell_now"].get(i) == 1 for i, _ in both)
    # Count false positive sell→buy plans too, including actual non-sales.
    observable = observable_points(rows, plans)
    joint["observable"] = len(observable)
    joint["predicted"] = sum(plans[i]["sell_now"] == 1 and plans[i]["follow"] == LABELS.index("buy")
                             for i in observable)
    return metrics, joint, plans


def run(batch, library, folder):
    cards = verify(batch, library)
    parts = partition(batch["actions"]["rows"])
    a, b = (examples(part, cards) for part in parts[:2])
    models = train(a, b)
    check_scene()
    checkpoint = dict(version=1, build=batch["build"], mode=batch["mode"], catalog=library["sha256"],
                      features=SCHEMAS, classes=CLASSES, models=models)
    path = folder/"operations.pt"
    with path.open("xb") as f:
        torch.save(checkpoint, f)
    saved = torch.load(path, map_location="cpu", weights_only=True)
    for k in models:
        for p, value in models[k]["weights"].items():
            torch.testing.assert_close(value, saved["models"][k]["weights"][p], atol=0, rtol=0)
    test = parts[-1]
    metrics, joint, _ = evaluate(saved["models"], test, cards)
    report = dict(build=batch["build"], mode=batch["mode"], catalog=library["sha256"],
                  counts={k: [len(a[k]), len(b[k]), metrics.get(k, {}).get("n", 0)] for k in SCHEMAS},
                  epochs={k:v["epochs"] for k,v in models.items()}, metrics=metrics, joint=joint,
                  reload_verified=True)
    with (folder/"operations.json").open("x") as f:
        json.dump(report, f, indent=2)
    return report


if __name__ == "__main__":
    torch.set_num_threads(1)
    check_scene()
    folder = Path(sys.argv[1])
    batch = json.loads((folder/"batch.json").read_text())
    library = json.loads((folder/"library.json").read_text())
    report = run(batch, library, folder)
    print(json.dumps(report))
