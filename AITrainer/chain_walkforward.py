"""Fit the same chronological folds as price_walkforward and evaluate complete sale plans."""
import argparse
from collections import Counter
import json
import math
import os
from pathlib import Path
import tempfile

import torch

import chain_policy as policy
from chain_policy import BUY, ROLL, SELL, LABELS
from phase_one import read
from price_walkforward import EPOCHS, WARMUP, development, guard
from recruit_catalog import verify

MODELS = ("base", "prices", "context", "joint", "policy")


def first(row, model):
    p = row[model]
    return p.index(max(p))


def score(examples, model):
    n = len(examples)
    if not n:
        return dict(n=0)
    hits = sum(first(r, model) == r["actual"] for r in examples)
    loss = -sum(math.log(r[model][r["actual"]]) for r in examples)/n
    return dict(n=n, correct=hits, nll=round(loss, 6))


def purchase_evidence(sale, purchase):
    """Retrospective facts only. The next menu must never be given to the policy."""
    before, after = sale["before"], purchase["before"]
    target = purchase["target"]

    def price(event):
        values = [p.get("cost") for p in event["context"]["prices"]
                  if p["kind"] == "buy" and target["token"] in p["targets"]]
        if len(values) == 1 and type(values[0]) is int and values[0] >= 0:
            return values[0]
        return None

    gold, new_gold = before.get("gold"), after.get("gold")
    old = price(sale) if target in before["shop"] else None
    cost = price(purchase)
    reason = "unknown"
    if old is not None:
        reason = "offered"
    elif (target in before["shop"] and type(gold) is int and type(new_gold) is int
          and cost == new_gold and gold < new_gold):
        reason = "exact"
    return dict(kind=reason, previousCost=old, cost=cost, gold=new_gold, board=len(after["board"]))


def first_error(r):
    if first(r, "policy") != SELL:
        return "decision"
    p = r["plan"]
    if not p:
        return "noPlan"
    if p["sold"] != r["sold"]:
        return "sold"
    if p["follow"] != BUY:
        return "follow"
    if r["target"] is None:
        return "unmapped"
    return "correct" if p["target"] == r["target"] else "target"


def metrics(examples):
    def compare(rows):
        return {name: score(rows, name) for name in MODELS}

    # Non-sales can falsify a proposed sale even at the very end of a segment.
    # A sale without an observed next action cannot validate a follow-up.
    sales = [r for r in examples if r["actual"] == SELL]
    linked = [r for r in sales if r["follow"] is not None]
    paired = [r for r in linked if r["plan"] is not None and r["recheck"] is not None]
    changes = Counter((r["plan"]["follow"] == r["follow"], r["recheck"] == r["follow"])
                      for r in paired)
    same_sale = [r for r in paired if r["plan"]["sold"] == r["sold"]]
    purchases = [r for r in linked if r["follow"] == BUY]
    planned = [r for r in examples if first(r, "policy") == SELL]
    rerolls = [r for r in examples if r["streak"] and r["canRefresh"]]
    sale_scores = {}
    repeats = {}
    for name in MODELS:
        taken = [r for r in examples if first(r, name) == SELL]
        sale_scores[name] = dict(predicted=len(taken), correct=sum(r["actual"] == SELL for r in taken),
                                 falsePositive=sum(r["actual"] != SELL for r in taken))
        again = [r for r in rerolls if first(r, name) == ROLL]
        repeats[name] = dict(correct=sum(r["actual"] == ROLL for r in again),
                             falsePositive=sum(r["actual"] != ROLL for r in again))

    def match(r, *, target=False, gate=True):
        p = r["plan"]
        return (p is not None and (not gate or first(r, "policy") == SELL)
                and p["sold"] == r["sold"] and p["follow"] == r["follow"]
                and (not target or (r["target"] is not None and p["target"] == r["target"])))

    return dict(overall=compare(examples), sales=dict(n=len(sales), models=sale_scores),
                afterSell=compare([r for r in examples if r["afterSell"]]),
                afterRefresh=compare(rerolls),
                recheck=dict(n=len(paired), before=changes[True, True]+changes[True, False],
                             after=changes[True, True]+changes[False, True],
                             gained=changes[False, True], lost=changes[True, False],
                             sameSale=dict(n=len(same_sale),
                                           before=sum(r["plan"]["follow"] == r["follow"] for r in same_sale),
                                           after=sum(r["recheck"] == r["follow"] for r in same_sale))),
                repeat=dict(n=len(rerolls), continued=sum(r["actual"] == ROLL for r in rerolls), models=repeats),
                plan=dict(n=len(linked), unobserved=len(sales)-len(linked),
                          available=sum(r["plan"] is not None for r in linked),
                          sold=sum(r["plan"] is not None and r["plan"]["sold"] == r["sold"] for r in linked),
                          follow=sum(r["plan"] is not None and r["plan"]["follow"] == r["follow"] for r in linked),
                          slotsAndAction=sum(match(r, gate=False) for r in linked),
                          withDecision=sum(match(r) for r in linked),
                          proposedWithoutPlan=sum(r["plan"] is None for r in planned)),
                sellBuy=dict(n=len(purchases), mapped=sum(r["target"] is not None for r in purchases),
                             firstResult=dict(Counter(first_error(r) for r in purchases)),
                             evidence=dict(Counter((r["evidence"] or {}).get("kind", "unknown") for r in purchases)),
                             offeredOnFullBoard=sum(len(r["board"]) == 7 and
                                                    (r["evidence"] or {}).get("kind") == "offered"
                                                    for r in purchases),
                             conditional=sum(match(r, target=True, gate=False) for r in purchases),
                             complete=sum(match(r, target=True) for r in purchases)))


def reveal(rows, predicted, cards, fold, events=None):
    """Attach ground truth only after the full fold has been predicted."""
    def names(codes):
        return [cards[c].get("name") or c for c in codes]

    examples = []
    for i, prediction in predicted.items():
        r = rows[i]
        previous = rows[i-1] if r["linked"] else None
        follow = None
        target = None
        recheck = None
        evidence = None
        if r["label"] == "sell" and i+1 < len(rows) and rows[i+1]["linked"]:
            follow = LABELS.index(rows[i+1]["label"])
            if i+1 in predicted:
                recheck = first(predicted[i+1], "policy")
            if follow == BUY:
                target = rows[i+1].get("previousShopSlot")
                if events is not None:
                    evidence = purchase_evidence(events[i], events[i+1])
        for key in MODELS:
            p = prediction[key]
            if (not math.isclose(sum(p), 1.) or any(not math.isfinite(v) or v < 0 for v in p)
                    or any(v != 0 and kind not in r["allowed"] for kind, v in zip(LABELS, p, strict=True))):
                raise ValueError("invalid action probabilities")
        examples.append(dict(fold=fold, turn=r["turn"], tier=r["tier"], gold=r.get("gold"),
                             hand=r["hand"], board=names(r["board"]), shop=names(r["shop"]),
                             actual=LABELS.index(r["label"]), sold=r.get("soldSlot"),
                             follow=follow, target=target, recheck=recheck, evidence=evidence,
                             canRefresh="refresh" in r["allowed"],
                             afterSell=previous is not None and previous["label"] == "sell",
                             **prediction))
    return examples


def run(folder):
    guard()
    batch, trace = read(folder, "batch.json"), read(folder, "trace.json")
    cards = verify(batch, read(folder, "library.json"))
    rows, _, groups, reserved, reserved_groups = development(batch, trace)
    events = [e for e in trace["events"] if e["group"] in groups and "row" in e]
    menus = [e["context"]["prices"] for e in events]
    examples, folds = [], []
    for fold, group in enumerate(groups[WARMUP:], 1):
        guard()
        start = sum(r["group"] < group for r in rows)
        stop = start + sum(r["group"] == group for r in rows)
        weights, trained = policy.train(rows[:start], menus[:start], cards)
        guard()
        valid = rows[start:stop]
        scores = policy.predict(weights, valid, menus[start:stop], cards)
        if len(scores) != sum(len(set(r["allowed"])) > 1 for r in valid):
            raise ValueError("missing predictions")
        current = reveal(valid, scores, cards, fold, events[start:stop])
        examples.extend(current)
        folds.append(dict(fold=fold, trained=trained, metrics=metrics(current)))
    report = dict(schema=1, build=batch["build"], mode=batch["mode"], epochs=EPOCHS,
                  reservedRows=reserved, reservedGroups=reserved_groups,
                  folds=folds, pooled=metrics(examples))
    checkpoint = dict(schema=1, task="offline-sale-projection", build=batch["build"], mode=batch["mode"],
                      labels=LABELS, features=policy.actions.FEATURES+policy.EXTRA,
                      trainingGroups=len(groups)-1, weights=weights)
    return report, examples, checkpoint


def export(folder, output):
    from chain_review import render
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
    print(json.dumps(export(args.folder, args.output)["pooled"], indent=2))
