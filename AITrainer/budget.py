"""Compare a sale-time plan with re-evaluation at the next observed decision."""
from dataclasses import dataclass
import json
from pathlib import Path
import sys

import torch
from torch import nn
from torch.nn import functional as F

import operations as op
from actions import FEATURES, LABELS, encode
from recruit import check_scene, partition
from recruit_catalog import verify

FEATURE_NAMES = FEATURES + (
    "gold_0", "gold_1", "gold_2", "gold_3", "gold_4plus", "spell_unknown",
    "cheapest_spell", "spell_in_budget", "spell_exact", "minion_after_roll",
    "spell_after_roll", "recent_buys", "recent_sells", "recent_rolls", "new_unit",
    "new_cry", "projected", "after_sale_one", "after_sale_three")
ROLL = LABELS.index("refresh")
TASKS = ("plan", "recheck", "roll")


def features(row, cards, costs, history, sold=None):
    """Use only the visible snapshot. Project a normal +1 sale without its outcome."""
    if len(row["spellCards"]) != row["spells"]:
        raise ValueError("incomplete spell snapshot")
    r = row.copy()
    if sold is not None:
        if not 0 <= sold < len(r["board"]):
            raise ValueError("sale target out of range")
        for key in ("board", "entered"):
            r[key] = r[key][:sold] + r[key][sold+1:]
        if r.get("gold") is not None:
            r["gold"] += 1
        history = history + ["sell"]
    last = history[-1] if history else None
    g = r.get("gold")
    prices = [costs.get(c) for c in r["spellCards"]]
    valid = [v for v in prices if type(v) is int and v >= 0]
    price = min(valid, default=None)
    known = price is not None and g is not None
    recent = history[-3:]
    new_cry = any(new and op.has(cards, c, "BATTLECRY") for c, new in zip(r["board"], r["entered"]))
    return encode(r, cards, last) + [
        *(g == n for n in range(4)), g is not None and g >= 4, len(valid) != len(prices),
        min(6, price or 0)/6, known and price <= g, known and price == g,
        g is not None and g >= 4 and bool(r["shop"]), known and price <= g-1,
        recent.count("buy")/3, recent.count("sell")/3, recent.count("refresh")/3,
        any(r["entered"]), new_cry, sold is not None, last == "sell" and g == 1,
        last == "sell" and g == 3]


@dataclass
class Point:
    index: int
    x: list
    mask: list
    target: int
    task: str


def samples(rows, cards, costs, plans=None):
    # Keep ordinary choices as auxiliary supervision. For evaluation, project
    # every possible sale first, including negatives for false positive counts.
    data, history = [], []
    for i, r, _, last, _ in op.timeline(rows, cards):
        if not r["linked"]:
            history = []
        allowed = set(r["allowed"])
        if len(allowed) > 1 or last == "sell":
            kind = ("recheck" if last == "sell" else
                    "roll" if last == "refresh" and "refresh" in allowed else "ordinary")
            data.append(Point(i, features(r, cards, costs, history), [k in allowed for k in LABELS],
                              LABELS.index(r["label"]), kind))
        follow = r["label"] == "sell" and i+1 < len(rows) and rows[i+1]["linked"]
        slot = plans[i].get("sell_slot") if plans is not None else r.get("soldSlot") if follow else None
        if slot is not None:
            x = features(r, cards, costs, history, slot)
            # Future option mask is unknown at planning time. Never read it.
            data.append(Point(i, x, [True]*len(LABELS),
                              LABELS.index(rows[i+1]["label"]) if follow else -1,
                              "plan" if follow else "hypothetical"))
        history = history[-2:] + [r["label"]]
    return data


def tensors(data):
    x = torch.tensor([p.x for p in data], dtype=torch.double)
    mask = torch.tensor([p.mask for p in data])
    y = torch.tensor([p.target for p in data])
    if x.ndim != 2 or x.size(1) != len(FEATURE_NAMES) or not torch.isfinite(x).all():
        raise ValueError("invalid budget features")
    if not mask.any(1).all() or not mask.gather(1, y.clamp_min(0)[:, None]).all():
        raise ValueError("action outside choices")
    return x, mask, y


def network(kind):
    n = len(FEATURE_NAMES)
    if kind == "linear":
        net = nn.Linear(n, len(LABELS))
        nn.init.zeros_(net.weight)
        nn.init.zeros_(net.bias)
        return net.double()
    if kind != "mlp":
        raise ValueError("unknown budget architecture")
    return nn.Sequential(nn.Linear(n, 12), nn.Tanh(), nn.Linear(12, len(LABELS))).double()


def fit(kind, data, epochs):
    x, mask, y = tensors(data)
    if (y < 0).any():
        raise ValueError("unobserved outcomes cannot train")
    weights = []
    for seed in ((42,) if kind == "linear" else (42, 43, 44)):
        torch.manual_seed(seed)
        net = network(kind)
        opt = torch.optim.Adam(net.parameters(), lr=.035, weight_decay=.02)
        for _ in range(epochs):
            opt.zero_grad()
            scores = net(x).masked_fill(~mask, -torch.inf)
            loss = F.cross_entropy(scores, y)
            loss.backward()
            opt.step()
        weights.append(net.state_dict())
    return dict(kind=kind, epochs=epochs, weights=weights)


@torch.inference_mode()
def infer(model, data):
    x, mask, _ = tensors(data)
    net = network(model["kind"])
    values = []
    for w in model["weights"]:
        net.load_state_dict(w)
        values.append(net(x))
    return torch.stack(values).mean(0).masked_fill(~mask, -torch.inf)


def view(scores, data, task):
    indices = [i for i, p in enumerate(data) if p.task == task]
    z = scores[indices]
    y = torch.tensor([data[i].target for i in indices], dtype=torch.long)
    if task == "roll":
        # Aggregate all non-refresh actions instead of comparing to just the best.
        pause = torch.cat([z[:, :ROLL], z[:, ROLL+1:]], 1).logsumexp(1)
        z = torch.stack([pause, z[:, ROLL]], 1)
        y = (y == ROLL).long()
    return z, y


def train(train_rows, validation_rows, cards, costs):
    check_scene()
    # Rank the validation sale without fitting its target or using a ranker
    # retrained on the validation game.
    a = op.examples(train_rows, cards)["sell_slot"]
    if not a:
        raise ValueError("no training sales")
    ranker = {"sell_slot": {"weights": op.fit("sell_slot", a, 24)}}
    slots = [op.forecast(ranker, r, cards, ctx, last)
             for _, r, ctx, last, _ in op.timeline(validation_rows, cards)]
    train_data = samples(train_rows, cards, costs)
    validation = samples(validation_rows, cards, costs, slots)
    dev = train_data + samples(validation_rows, cards, costs)
    losses = {}
    for kind in ("linear", "mlp"):
        for epochs in op.EPOCHS:
            check_scene()
            score = infer(fit(kind, train_data, epochs), validation)
            val = {}
            for task in TASKS:
                z, y = view(score, validation, task)
                if len(y):
                    weight = 1 / torch.bincount(y, minlength=2).double().clamp_min(1) if task == "roll" else None
                    val[task] = F.cross_entropy(z, y, weight=weight).item()
            if not val:
                raise ValueError("no validation transitions")
            losses[f"{kind}-{epochs}"] = dict(loss=sum(val.values())/len(val), by_task=val)
    best = min(losses, key=lambda k: losses[k]["loss"])
    kind, epochs = best.split("-")
    return fit(kind, dev, int(epochs)), losses


def evaluate(rows, cards, costs, baseline, model):
    _, old_joint, plans = op.evaluate(baseline, rows, cards)
    data = samples(rows, cards, costs, plans)
    logits = infer(model, data)
    metrics, details = {}, []
    projected = {p.index: int(z.argmax()) for p, z in zip(data, logits)
                 if p.task in ("plan", "hypothetical")}
    for task in TASKS:
        z, y = view(logits, data, task)
        indices = [p.index for p in data if p.task == task]
        if not indices:
            continue
        guess = z.argmax(1)
        hits = guess == y
        metric = dict(n=len(y), correct=int(hits.sum()), loss=F.cross_entropy(z, y).item())
        if task == "roll":
            metric.update(pause=int((y == 0).sum()), continued=int((y == 1).sum()),
                          correct_pause=int((hits & (y == 0)).sum()),
                          correct_continue=int((hits & (y == 1)).sum()))
        if task == "recheck":
            metric["gold_checks"] = sum(rows[i-1].get("gold") is not None and rows[i].get("gold") is not None
                                        for i in indices)
            metric["gold_plus_one"] = sum(rows[i-1].get("gold") is not None
                                          and rows[i-1]["gold"]+1 == rows[i].get("gold") for i in indices)
            metric["single"] = sum(len(rows[i]["allowed"]) == 1 for i in indices)
        for i, answer, pred in zip(indices, y.tolist(), guess.tolist()):
            old = (plans[i].get("reroll") if task == "roll" else
                   plans[i].get("follow") if task == "plan" else projected.get(i-1))
            if old is not None:
                key = "corrected" if pred == answer and old != answer else (
                    "regressed" if pred != answer and old == answer else "unchanged")
                metric[key] = metric.get(key, 0)+1
                metric["baseline_correct"] = metric.get("baseline_correct", 0)+int(old == answer)
            details.append(dict(index=i, task=task, answer=answer, prediction=pred, reference=old))
        metrics[task] = metric
    # Keep the v1 gate and both target rankers fixed. Change only the follow-up.
    pool = op.observable_points(rows, plans)
    proposed = [i for i in pool if plans[i]["sell_now"] and projected[i] == LABELS.index("buy")]
    old = {i for i in pool if plans[i]["sell_now"] and plans[i]["follow"] == LABELS.index("buy")}
    errors = {"no_sale": 0, "other_follow": 0, "different_slot": 0}
    hits = 0
    for i in proposed:
        a, b = rows[i:i+2]
        if a["label"] != "sell":
            reason = "no_sale"
        elif b["label"] != "buy":
            reason = "other_follow"
        elif a["soldSlot"] != plans[i]["sell_slot"] or b["previousShopSlot"] != plans[i]["planned_slot"]:
            reason = "different_slot"
        else:
            reason = "match"
        if reason == "match":
            hits += 1
        else:
            errors[reason] += 1
        details.append(dict(index=i, task="chain", reason=reason, sold=plans[i]["sell_slot"],
                            bought=plans[i]["planned_slot"], old=i in old))
    metrics["chain"] = dict(observable=len(pool), actual=old_joint["with_gate_n"], errors=errors,
                            predicted=len(proposed), correct=hits, baseline_predicted=len(old),
                            baseline_correct=old_joint["with_gate_correct"])
    return metrics, details


def run(folder):
    check_scene()
    batch = json.loads((folder/"batch.json").read_text())
    library = json.loads((folder/"library.json").read_text())
    cards = verify(batch, library)
    costs = library["spell_costs"]
    meta = dict(build=batch["build"], mode=batch["mode"], catalog=library["sha256"])
    base = torch.load(folder/"operations.pt", map_location="cpu", weights_only=True)
    if (any(base[k] != v for k, v in meta.items()) or base["version"] != 1
            or base["features"] != op.SCHEMAS or base["classes"] != op.CLASSES):
        raise ValueError("incompatible baseline")
    if not set(op.SCHEMAS) <= base["models"].keys():
        print("连续运营基线样本不足，跳过预算模型。")
        return
    a, b, test = partition(batch["actions"]["rows"])
    model, losses = train(a, b, cards, costs)
    check_scene()
    path = folder/"budget.pt"
    with path.open("xb") as f:
        torch.save(dict(**meta, version=1, features=FEATURE_NAMES, labels=LABELS, model=model), f)
    saved = torch.load(path, map_location="cpu", weights_only=True)
    for a_state, b_state in zip(saved["model"]["weights"], model["weights"], strict=True):
        for k in b_state:
            torch.testing.assert_close(a_state[k], b_state[k], atol=0, rtol=0)
    metrics, details = evaluate(test, cards, costs, base["models"], saved["model"])
    report = dict(**meta, kind=model["kind"], epochs=model["epochs"], validation=losses,
                  counts=[len(a), len(b), len(test)], metrics=metrics, reload_verified=True)
    with (folder/"budget.json").open("x") as f:
        json.dump(report, f, indent=2)
    from budget_export import export
    export(folder, report, test, cards, costs, base["models"], saved["model"],
           samples, infer, FEATURE_NAMES, LABELS)
    print(json.dumps(metrics))
    return report, details, test, cards, costs


if __name__ == "__main__":
    torch.set_num_threads(1)
    from budget_review import render
    folder = Path(sys.argv[1])
    result = run(folder)
    if result:
        check_scene()
        render(folder, *result)
