"""Diagnostic ablation on historical replay only. No checkpoint is published."""
import json
from pathlib import Path
import sys

import torch

import actions as a
from phase_one import audit, read
from recruit import check_scene, partition
from recruit_catalog import verify


def price_vector(before, prices):
    # Aggregate over *all* prior buttons, never select by the recorded target.
    features = []
    for kind in ("spell", "buy", "refresh", "upgrade"):
        values = [p.get("cost") for p in prices if p["kind"] == kind]
        valid = [v for v in values if type(v) is int and v >= 0]
        cost = min(valid) if valid and len(valid) == len(values) else None
        features.extend([cost is not None, min(cost or 0, 10)/5, cost == 0,
                         cost is not None and cost == before.get("gold")])
    return features


def run(folder):
    trace, batch = read(folder, "trace.json"), read(folder, "batch.json")
    audit(trace, batch)
    cards = verify(batch, read(folder, "library.json"))
    rows = batch["actions"]["rows"]
    extra, checks = {}, {}
    for e in trace["events"]:
        if "row" not in e:
            continue
        row = rows[e["row"]]
        prices = e["context"]["prices"]
        if {p["kind"] for p in prices} != set(row["allowed"]) - {"sell"}:
            raise ValueError("price menu inconsistent with legal actions")
        extra[id(row)] = price_vector(e["before"], prices)
        kind = e["kind"]
        if kind == "sell":
            continue
        # Outcome accounting only, never an input or a filter for fitting.
        stats = checks.setdefault(kind, dict(same=0, different=0, unknown=0))
        target = e.get("target", {}).get("token")
        cost = [p.get("cost") for p in prices if p["kind"] == kind
                and (target is None or target in p["targets"])]
        if len(cost) != 1 or cost[0] is None or any("gold" not in e[k] for k in ("before", "after")):
            stats["unknown"] += 1
        else:
            stats["same" if cost[0] == e["before"]["gold"] - e["after"]["gold"] else "different"] += 1

    def data(part, include):
        x, mask, y = a.tensors(part, cards)
        if include:
            more = [extra[id(r)] for r in part if len(r["allowed"]) > 1]
            x = torch.cat((x, torch.tensor(more, dtype=x.dtype)), dim=1)
        return x, mask, y

    train, val, replay = partition(rows)
    prior = read(folder, "action-metrics.json")
    kind = prior["selected"]
    epochs = prior["choices"][kind]["epochs"]
    report = dict(checks=checks, kind=kind, epochs=epochs, results={})
    for name, include, balance in (("base", False, False), ("prices", True, False),
                                   ("balance", False, True), ("both", True, True)):
        check_scene()
        model = a.fit(kind, data(train+val, include), epochs, balance=balance)
        test = data(replay, include)
        result = a.evaluate(a.infer(kind, model, *test[:2]), test)
        if name == "base" and result != prior["metrics"][kind]:
            raise ValueError("baseline drift")
        report["results"][name] = result
    with (folder/"price-probe.json").open("x") as out:
        json.dump(report, out, indent=2)
    return report


if __name__ == "__main__":
    torch.set_num_threads(1)
    check_scene()
    result = run(Path(sys.argv[1]))
    print(result["checks"])
    for name, metrics in result["results"].items():
        print(name, metrics["correct"], metrics["confusion"][1], sum(row[1] for row in metrics["confusion"]))
