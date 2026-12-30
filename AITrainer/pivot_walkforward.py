"""Offline comparison. Choose all candidates before matching an archived fight."""
import argparse
from collections import Counter
from dataclasses import replace
import json
import os
from pathlib import Path
import subprocess
import tempfile

import torch
from phase_one import read
from pivot_followup import followups, verify_lineups
import pivot_lab as lab
import route_policy as policy
from price_walkforward import development, guard, WARMUP
from recruit_catalog import verify


def predict(folder, audit_probe=None):
    guard()
    batch, trace = read(folder, "batch.json"), read(folder, "trace.json")
    cards = verify(batch, read(folder, "library.json"))
    rows, _, groups, reserved, _ = development(batch, trace)
    history = [e for e in trace["events"] if e["group"] in groups]
    events = [e for e in history if "row" in e]
    frames = [lab.frame(r, e, cards, batch["build"]) for r, e in zip(rows, events, strict=True)]
    menus = [replace(f.prices, situation=f.state) for f in frames]
    reports, examples, requests, seen = [], [], [], set()
    purchases = {}
    for fold, group in enumerate(groups[WARMUP:], 1):
        guard()
        a = sum(r["group"] < group for r in rows)
        b = a + sum(r["group"] == group for r in rows)
        baseline = policy.fit(rows[:a], menus[:a], cards)
        weights, count = lab.fit(rows[:a], frames[:a], cards)
        old = policy.predict(baseline, rows[a:b], menus[a:b], cards)
        current = []
        for i, (probs, choices) in old.items():
            f = frames[a+i]
            if "buy" not in f.allowed:
                continue
            before = next(q.target for q in choices if q.action == policy.BUY)
            pick = lab.rank(weights, f, cards)
            override = any(idea["trial"] for idea in pick["ideas"])
            r = f.view
            example = dict(fold=fold, turn=r["turn"], gold=r["gold"], tier=r["tier"],
                           life=f.state.life, board=[cards[c].get("name",c) for c in r["board"]],
                           shop=[cards[c].get("name",c) for c in r["shop"]],
                           prices=f.prices.buy, original=before, routePriority=pick["priority"] if override else before,
                           buy=probs.index(max(probs))==policy.BUY,
                           **pick)
            signature = (group, r["turn"], tuple(r["board"]), tuple(r["shop"]))
            if group >= 0 and signature not in seen:
                comparison = lab.alternatives(f, cards, before, pick)
                if comparison:
                    seen.add(signature)
                    example.update(probe=len(requests), layouts=comparison[0], plans=comparison[1])
                    requests.append(lab.request(f, comparison, group, i))
            current.append((i, example))
        # Only now expose verified targets. Neither the training head nor the
        # simulation request receives an actual purchased slot from this fold.
        for i, example in current:
            row = rows[a+i]
            example["actual"] = row["boughtSlot"] if row["label"]=="buy" else None
            if example["actual"] is not None:
                purchases[a+i] = example
            examples.append(example)
        reports.append(dict(fold=fold, trainingPurchases=count, scores=score([x for _,x in current])))
    model = dict(build=batch["build"], trainingGroups=len(groups)-1, features=lab.FEATURES, weights=weights)
    report = dict(build=batch["build"], reservedRows=reserved, folds=reports, pooled=score(examples))
    # Never feed the answer or any later action to ranking or combat requests.
    observed = followups(history)
    for index, case in purchases.items():
        case["usage"] = observed[index]
    report["usage"] = dict(Counter(case["usage"]["result"] for case in purchases.values()))
    if audit_probe is not None:
        guard()
        report["lineups"] = verify_lineups(audit_probe, batch["build"], history, rows, purchases)
    return report, model, examples, requests


def score(rows):
    bought = [r for r in rows if r["actual"] is not None]
    action = [r for r in bought if r["buy"]]
    core = [r for r in bought if any(q["target"] == r["actual"] for q in r["ideas"])]
    def hits(items):
        return dict(n=len(items), **{k: sum(r[k] == r["actual"] for r in items)
                                     for k in ("original", "learned", "priority", "routePriority")})
    return dict(available=len(rows), purchase=hits(bought), withDecision=hits(action), core=hits(core),
                changed=sum(r["learned"] != r["priority"] for r in rows),
                changedRoute=sum(r["original"] != r["routePriority"] for r in rows))


def attach(rows, results):
    cases = [r for r in rows if "probe" in r]
    if len(cases) != len(results):
        raise ValueError("missing simulation")
    counts, reasons, engines = Counter(), Counter(), set()
    for idx, (row, out) in enumerate(zip(cases, results, strict=True)):
        trials = out["trials"]
        if row["probe"] != idx:
            raise ValueError("probe ordering")
        if "skipped" in out:
            reasons[out["skipped"]] += 1
            continue
        if len(trials) != len(row["layouts"]):
            raise ValueError("incomplete comparison")
        for t in trials:
            if (any(type(t[k]) is not int or t[k] < 0 for k in ("wins","ties","losses","deaths","taken"))
                    or t["wins"]+t["ties"]+t["losses"] != 1024 or t["deaths"] > t["losses"]):
                raise ValueError("invalid trial counts")
            engines.add(t["engine"])
        row["trials"] = trials
        counts.update(dict(spots=1, layouts=len(trials), draws=1024*len(trials),
                           double=any(len(p["targets"])==2 for p in row["plans"]),
                           reordered=sum(p["base"] != p["moved"] for p in row["plans"])))
    if engines and (len(engines) != 1 or not next(iter(engines)).startswith("Firestone ")):
        raise ValueError("could not run the same combat engine")
    return dict(**counts, skipped=dict(reasons), engine=next(iter(engines), None))


def simulate(rows, requests, probe, build):
    guards = [r for r in rows if "probe" in r and any(len(p["targets"]) == 2 for p in r["plans"])]
    extra = [dict(requests[r["probe"]], stress=True) for r in guards]
    raw = json.dumps(dict(build=build, probes=requests+extra)).encode()
    res = subprocess.run([str(probe.resolve(strict=True))], input=raw, stdout=subprocess.PIPE, check=True)
    results = json.loads(res.stdout)
    combat = attach(rows, results[:len(requests)])
    comparison = [dict(probe=i, plans=r["plans"], layouts=r["layouts"]) for i, r in enumerate(guards)]
    stress = attach(comparison, results[len(requests):])
    if not combat.get("spots") or stress["engine"] not in (None, combat["engine"]):
        raise ValueError("no comparable combat results")
    for row, alternate in zip(guards, comparison, strict=True):
        if alternate.get("trials"):
            row["stress"] = alternate["trials"]
    return combat, stress


def run(folder, output, probe):
    if output.exists() or output.is_symlink():
        raise ValueError("请使用新的输出目录")
    report, model, rows, requests = predict(folder, audit_probe=probe)
    guard()
    print("Targets",report["pooled"],"probes",len(requests),flush=True)
    if requests:
        report["combat"], report["stress"] = simulate(rows, requests, probe, report["build"])
    else:
        report["combat"] = dict(spots=0)
    guard()
    from pivot_review import render
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        path = Path(tmp)
        (path/"metrics.json").write_text(json.dumps(report, indent=2, allow_nan=False), encoding="utf8")
        (path/"review.html").write_text(render(report, rows), encoding="utf8")
        torch.save(model, path/"last-fold.pt")
        guard()
        if output.exists() or output.is_symlink():
            raise ValueError("output exists")
        path.rename(output)
    print("Combat",report["combat"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("folder","output","probe"):
        parser.add_argument(arg, type=Path)
    opts = parser.parse_args()
    os.umask(0o077)
    if hasattr(os, "nice"):
        os.nice(12)
    torch.set_num_threads(1)
    torch.set_num_interop_threads(1)
    run(opts.folder, opts.output, opts.probe)
