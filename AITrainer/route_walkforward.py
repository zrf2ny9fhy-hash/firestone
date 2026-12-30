"""Compare an entire menu of sale plans with the previous split policy on identical folds."""
import argparse
from dataclasses import asdict, replace
import json
import math
import os
from pathlib import Path
import tempfile

import torch

import chain_policy as previous
import chain_walkforward as history
import directions
import route_policy as route
from phase_one import read
from price_walkforward import EPOCHS, WARMUP, development, guard
from recruit_catalog import verify


def compare(rows, events, cards, old, new, fold):
    """Reveal confirmed steps only after *both* predictions have been made."""
    expected = [i for i, row in enumerate(rows) if len(set(row["allowed"])) > 1]
    if sorted(old) != expected or sorted(new) != expected:
        raise ValueError("decisions do not align")
    examples = history.reveal(rows, old, cards, fold, events)
    for i, example in zip(old, examples, strict=True):
        probs, choices = new[i]
        legal = previous.mask_for(rows[i])
        if ([c.action for c in choices] != [k for k, ok in enumerate(legal) if ok]
                or len(probs) != len(legal) or not math.isclose(sum(probs), 1.)
                or any(not math.isfinite(p) or p < 0 or (p > 0) != ok
                       for p, ok in zip(probs, legal))):
            raise ValueError("invalid routes or probability mass")
        selected = next((q for q in choices if q.action == route.SELL), None)
        next_step = new.get(i+1) if example["follow"] is not None else None
        example.update(old=example["policy"], new=probs, routes=[asdict(q) for q in choices],
                       bought=rows[i].get("boughtSlot") if example["actual"] == route.BUY else None,
                       projected=asdict(selected) if selected else None,
                       confirmed=next_step[0].index(max(next_step[0])) if next_step else None)
    return examples


def metrics(examples):
    # The existing chain evaluator expects these three fields to belong to one model.
    def summarize(current):
        result = history.metrics(current)
        return dict(first=result["overall"]["policy"], sales=result["sales"]["models"]["policy"],
                    afterSell=result["afterSell"]["policy"], afterRefresh=result["afterRefresh"]["policy"],
                    repeat=result["repeat"]["models"]["policy"], plan=result["plan"],
                    sellBuy=result["sellBuy"], recheck=result["recheck"])

    updated = [dict(r, policy=r["new"], plan=r["projected"], recheck=r["confirmed"]) for r in examples]
    changes = [(history.first(r, "old") == r["actual"], history.first(r, "new") == r["actual"])
               for r in examples]
    return dict(old=summarize(examples), new=summarize(updated), purchases=purchase_metrics(examples),
                conservative=conservative_metrics(examples),
                base=history.score(examples, "base"), prices=history.score(examples, "prices"),
                gained=changes.count((False, True)), lost=changes.count((True, False)))


def purchase_metrics(examples):
    """Only the slot in this shop matters. A post-sale target belongs to a different question."""
    purchases = [r for r in examples if r["actual"] == route.BUY]
    def measure(rows):
        selected = [r for r in rows if history.first(r, "new") == route.BUY]
        hits = sum(r["bought"] is not None and any(p["action"] == route.BUY and p["target"] == r["bought"]
                                                   for p in r["routes"]) for r in selected)
        return dict(n=len(rows), action=len(selected), exact=hits)
    cores = [r for r in purchases if any(idea["target"] == r["bought"]
                                         for idea in r.get("outlook", {}).get("ideas", []))]
    return dict(all=measure(purchases), core=measure(cores))


def conservative_metrics(examples):
    """This changes only the decision rule. Model probabilities are kept intact."""
    pairs = [(r, route.conservative(r["new"])) for r in examples]
    buys = [(r, choice) for r, choice in pairs if r["actual"] == route.SELL and r["follow"] == route.BUY]

    def complete(r, choice):
        p = r["projected"]
        return (choice == route.SELL and p is not None and p["sold"] == r["sold"]
                and p["follow"] == route.BUY and r["target"] is not None and p["target"] == r["target"])

    return dict(n=len(pairs), correct=sum(r["actual"] == choice for r, choice in pairs),
                sales=sum(choice == route.SELL for _, choice in pairs),
                falseSales=sum(choice == route.SELL and r["actual"] != route.SELL for r, choice in pairs),
                missedSales=sum(choice != route.SELL and r["actual"] == route.SELL for r, choice in pairs),
                sellBuy=len(buys), complete=sum(complete(r, choice) for r, choice in buys))


def run(folder):
    guard()
    batch, trace = read(folder, "batch.json"), read(folder, "trace.json")
    cards = verify(batch, read(folder, "library.json"))
    rows, _, groups, reserved, reserved_groups = development(batch, trace)
    events = [e for e in trace["events"] if e["group"] in groups and "row" in e]
    raw = [e["context"]["prices"] for e in events]
    prices = [route.menu(e["before"], m) for e, m in zip(events, raw, strict=True)]
    strategy = [replace(m, situation=directions.assess(batch["build"], e["context"], previous.visible(r), cards))
                for m, e, r in zip(prices, events, rows, strict=True)]
    ablations = {name: [replace(m, situation=replace(m.situation, subset=name)) for m in strategy]
                 for name in ("life", "core")}
    examples, folds = [], []
    for fold, group in enumerate(groups[WARMUP:], 1):
        guard()
        a = sum(r["group"] < group for r in rows)
        b = a + sum(r["group"] == group for r in rows)
        baseline, counts = previous.train(rows[:a], raw[:a], cards)
        weights = route.fit(rows[:a], prices[:a], cards)
        informed = route.fit(rows[:a], strategy[:a], cards)
        old = previous.predict(baseline, rows[a:b], raw[a:b], cards)
        new = route.predict(weights, rows[a:b], prices[a:b], cards)
        # Both policies commit to their predictions before revealing outcomes.
        strategic = route.predict(informed, rows[a:b], strategy[a:b], cards)
        controls = {name: route.predict(route.fit(rows[:a], menus[:a], cards), rows[a:b], menus[a:b], cards)
                    for name, menus in ablations.items()}
        outlooks = {i: strategy[a+i].situation.review(previous.visible(rows[a+i]), prices[a+i],
                                                     "buy" in rows[a+i]["allowed"]) for i in new}
        current = compare(rows[a:b], events[a:b], cards, old, new, fold)
        informed_rows = compare(rows[a:b], events[a:b], cards, old, strategic, fold)
        for i, plain, aware in zip(old, current, informed_rows, strict=True):
            plain.update({key: result[i][0] for key, result in controls.items()})
            plain.update(outlook=outlooks[i], strategic={k: aware[k] for k in
                         ("new", "routes", "projected", "confirmed")})
        folds.append(dict(fold=fold, trainingRows=a, trainingDecisions=counts["steps"],
                          metrics=metrics(current), strategic=strategy_metrics(current)))
        examples.extend(current)
    report = dict(schema=1, build=batch["build"], mode=batch["mode"], epochs=EPOCHS,
                  reservedRows=reserved, reservedGroups=reserved_groups, folds=folds, pooled=metrics(examples),
                  strategic=strategy_metrics(examples))
    checkpoint = dict(schema=1, task="offline-route-ranking", build=batch["build"], mode=batch["mode"],
                      labels=route.LABELS, trainingGroups=len(groups)-1,
                      scene=("bias",)+route.actions.FEATURES, follow=route.FOLLOW,
                      objects=route.operations.SELL+route.operations.BUY+route.BUDGET+route.SALE,
                      weights=weights, strategic=dict(weights=informed, sceneExtra=directions.SCENE,
                                                     objectsExtra=directions.OBJECTS))
    return report, examples, checkpoint


def strategy_metrics(examples):
    aware = [dict(r, **r["strategic"]) for r in examples]
    stats = metrics(aware)
    stats["controls"] = {name: history.score(examples, name) for name in ("life", "core")}
    def slice_score(predicate):
        selected = [r for r in examples if predicate(r["outlook"])]
        return dict(n=len(selected), plain=history.score(selected, "new").get("correct", 0),
                    lifeOnly=history.score(selected, "life").get("correct", 0),
                    coreOnly=history.score(selected, "core").get("correct", 0),
                    aware=history.score([dict(r, **r["strategic"]) for r in selected], "new").get("correct", 0))
    def entry(outlook):
        return any(q["trial"] for q in outlook["ideas"])
    stats["slices"] = dict(known=slice_score(lambda d: d["life"] is not None),
                           low=slice_score(lambda d: d["life"] is not None and d["life"] <= 15),
                           core=slice_score(lambda d: d["ideas"]), entry=slice_score(entry),
                           formation=slice_score(lambda d: d["positions"]),
                           changed=slice_score(lambda d: any(q["high"] != q["low"] for q in d["ideas"])))
    return stats


def export(folder, output):
    from route_review import render
    if output.exists() or output.is_symlink():
        raise ValueError("请换用尚不存在的输出目录")
    report, examples, checkpoint = run(folder)
    guard()
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        dest = Path(temp)
        (dest/"metrics.json").write_text(json.dumps(report, indent=2, allow_nan=False), encoding="utf8")
        (dest/"review.html").write_text(render(report["build"], examples), encoding="utf8")
        torch.save(checkpoint, dest/"last-fold.pt")
        guard()
        if output.exists() or output.is_symlink():
            raise ValueError("输出目录已存在")
        dest.rename(output)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    os.umask(0o077)
    if hasattr(os, "nice"):
        os.nice(12)
    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    report = export(args.folder, args.output)
    print(json.dumps({k: report[k] for k in ("pooled", "strategic")}, indent=2))
