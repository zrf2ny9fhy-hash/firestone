"""Fixed, expanding-window price ablation on earlier local shop groups only."""
import argparse
import json
import math
from pathlib import Path
import subprocess
import sys

import torch

import actions as a
from phase_one import audit, read
from price_probe import price_vector
from recruit import check_scene, partition
from recruit_catalog import verify

# Fixed before reading scores. No model selection or prior checkpoints.
WARMUP = 2
EPOCHS = 24


def guard():
    if sys.platform == "darwin":
        status = subprocess.run(["pgrep", "-x", "Hearthstone"], stdout=subprocess.DEVNULL).returncode
        if status not in (0, 1):
            raise SystemExit("Cannot check Hearthstone process state")
    check_scene()


def development(batch, trace):
    rows = batch["actions"]["rows"]
    train, validation, reserved = partition(rows)
    earlier = train + validation
    groups = sorted({r["group"] for r in earlier})
    if len(groups) <= WARMUP:
        raise ValueError("need at least one early validation group")
    if [r["group"] for r in rows] != sorted(r["group"] for r in rows):
        raise ValueError("expected chronological action groups")
    # Row numbers in the earlier prefix are unchanged. Never audit outcomes,
    # build tensors or select prices for the reserved suffix.
    keep = set(groups)
    events = [e for e in trace["events"] if e["group"] in keep]
    purchases = [r for r in batch["rows"] if r["group"] in keep]
    audit(dict(trace, events=events), dict(batch, rows=purchases, actions={"rows": earlier}))
    extra = []
    for event in events:
        if "row" not in event:
            continue
        row = earlier[event["row"]]
        prices = event["context"]["prices"]
        if {p["kind"] for p in prices} != set(row["allowed"]) - {"sell"}:
            raise ValueError("price menu inconsistent with legal actions")
        extra.append(price_vector(event["before"], prices))
    if len(extra) != len(earlier):
        raise ValueError("missing action prices")
    return earlier, extra, groups, len(reserved), len({r["group"] for r in reserved})


def features(rows, cards, extra):
    x, mask, y = a.tensors(rows, cards)
    costs = [p for row, p in zip(rows, extra, strict=True) if len(set(row["allowed"])) > 1]
    return x, torch.cat((x, torch.tensor(costs, dtype=x.dtype)), dim=1), mask, y


def measure(scores, mask, y):
    metrics = {key: a.evaluate(logits, (None, mask, y)) for key, logits in scores.items()}
    spell = a.LABELS.index("spell")
    for result in metrics.values():
        cm = result["confusion"]
        result["spell_hits"] = cm[spell][spell]
        result["spell_total"] = sum(cm[spell])
        result["spell_false_positives"] = sum(row[spell] for row in cm) - cm[spell][spell]
    old = scores["base"].argmax(1).eq(y)
    for key, report in (("prices", "paired"), ("blend", "blend_paired")):
        new = scores[key].argmax(1).eq(y)
        metrics[report] = dict(gained=int((~old & new).sum()), lost=int((old & ~new).sum()),
                               delta_nll=round(metrics[key]["nll"] - metrics["base"]["nll"], 6))
    return metrics


def predict(train, valid):
    # Only training labels enter the fit. Validation features include the previous
    # observed action when the trace proves a contiguous step, never a future action.
    x, wider, mask, y = train
    vx, vw, legal = valid
    counts = torch.bincount(y, minlength=len(a.LABELS)).double()
    scores = {"frequency": (counts + 1).log().expand_as(legal).masked_fill(~legal, -torch.inf)}
    for key, source, target in (("base", x, vx), ("prices", wider, vw)):
        guard()
        weights = a.fit("linear", (source, mask, y), EPOCHS)
        scores[key] = a.infer("linear", weights, target, legal)
    # A single equal-weight probability blend, without fitting a mixing
    # coefficient to the validation labels. Masked actions remain impossible.
    scores["blend"] = torch.logaddexp(scores["base"].log_softmax(1),
                                       scores["prices"].log_softmax(1)) - math.log(2.0)
    return scores


def previous_actions(rows):
    # Resolve adjacency before filtering single-option decisions. audit() checks
    # the link against consecutive trace events, segment and snapshot continuity.
    result = []
    for i, row in enumerate(rows):
        if len(set(row["allowed"])) <= 1:
            continue
        prior = rows[i - 1] if i else None
        linked = (prior is not None and row.get("linked") is True
                  and (prior["group"], prior["turn"]) == (row["group"], row["turn"]))
        result.append(prior["label"] if linked else None)
    return result


def followups(previous, scores, mask, y):
    if len(previous) != len(y):
        raise ValueError("previous action alignment")
    results = {}
    for kind in ("sell", "refresh"):
        take = torch.tensor([p == kind for p in previous], dtype=torch.bool)
        result = {"n": int(take.sum())}
        if result["n"]:
            result.update(measure({k: v[take] for k, v in scores.items()}, mask[take], y[take]))
        results[kind] = result
    return results


def examples(rows, scores, fold):
    # Keep anonymous, visible context only. Never include account identifiers,
    # entity names, timestamps, file paths or post-action observations.
    choices = [r for r in rows if len(set(r["allowed"])) > 1]
    probs = {k: scores[k].softmax(1).tolist() for k in ("base","prices","blend")}
    if not all(len(p) == len(choices) for p in probs.values()):
        raise ValueError("prediction alignment")
    return [dict(fold=fold, turn=r["turn"], tier=r["tier"], gold=r.get("gold"),
                 hand=r["hand"], board=len(r["board"]), previous=prior, actual=a.LABELS.index(r["label"]),
                 canRefresh="refresh" in r["allowed"],
                 scores={k: values[i] for k, values in probs.items()})
            for i, (r, prior) in enumerate(zip(choices, previous_actions(rows), strict=True))]


def run(folder, review=None):
    guard()
    batch, trace = read(folder, "batch.json"), read(folder, "trace.json")
    library = read(folder, "library.json")
    cards = verify(batch, library)
    rows, extra, groups, held_rows, held_groups = development(batch, trace)
    folds, predictions, masks, targets, previous = [], [], [], [], []
    for i, group in enumerate(groups[WARMUP:], WARMUP):
        guard()
        start = sum(r["group"] < group for r in rows)
        stop = start + sum(r["group"] == group for r in rows)
        train = features(rows[:start], cards, extra[:start])
        valid = features(rows[start:stop], cards, extra[start:stop])
        scores = predict(train, valid[:3])
        if review is not None:
            review.extend(examples(rows[start:stop], scores, len(folds)+1))
        previous.extend(previous_actions(rows[start:stop]))
        predictions.append(scores)
        masks.append(valid[2])
        targets.append(valid[3])
        folds.append(dict(train_groups=i, train_n=len(train[3]), valid_group=group,
                          metrics=measure(scores, valid[2], valid[3])))
    scores = {k: torch.cat([p[k] for p in predictions]) for k in predictions[0]}
    mask, y = torch.cat(masks), torch.cat(targets)
    return dict(build=batch["build"], mode=batch["mode"], catalog=library["sha256"],
                labels=a.LABELS, model="linear", epochs=EPOCHS, warmup=WARMUP,
                development_groups=groups, development_rows=len(rows),
                reserved_groups=held_groups, reserved_rows=held_rows, folds=folds,
                pooled=measure(scores, mask, y), followups=followups(previous, scores, mask, y))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("report", type=Path)
    parser.add_argument("--review", type=Path, help="另外生成仅供本机查看的逐步对照 HTML")
    args = parser.parse_args()
    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    if args.report.exists() or (args.review and (args.review.exists() or args.review == args.report)):
        parser.error("报告路径必须是不同的新文件")
    review = [] if args.review else None
    results = run(args.folder, review)
    guard()
    with args.report.open("x", encoding="utf-8") as out:
        json.dump(results, out, indent=2, allow_nan=False)
    if args.review:
        from walkforward_report import render
        with args.review.open("x",encoding="utf-8") as out:
            out.write(render(results["build"], review))
    print(json.dumps(results["pooled"]))
