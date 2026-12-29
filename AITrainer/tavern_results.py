"""Aggregate all paired blocks. Refuse partial or mismatched trials."""
import argparse
import json
import os
from pathlib import Path

import numpy as np

from tavern_large import ARMS, BATCH, PER_REPLICA, SEEDS, identity, lobbies, verify_block
from tavern_train import IdleGuard


def metrics(places):
    return dict(mean=float(places.mean()), first=int((places == 1).sum()),
                top4=int((places <= 4).sum()), last=int((places == 8).sum()),
                histogram=np.bincount(places.ravel(), minlength=9)[1:].tolist())


def summarize(run):
    guard = IdleGuard()
    guard()
    folder = run/"paired-12288"
    placements = {arm:[] for arm in ARMS}
    totals = {arm:dict(forced_end=0, turn_limit=0, truncated_combats=0, actions=0) for arm in ARMS}
    replicas = {}
    for replica in SEEDS:
        meta = identity(run, replica)
        parts = {arm:[] for arm in ARMS}
        for block in range(PER_REPLICA//BATCH):
            guard()
            row = json.loads((folder/f"{replica}-{block:02d}.json").read_text())
            verify_block(row, meta, lobbies(replica, block))
            for arm in ARMS:
                parts[arm].extend(row[arm]["placements"])
                for k in totals[arm]:
                    totals[arm][k] += row[arm][k]
        replicas[replica] = {arm:metrics(np.array(parts[arm])) for arm in ARMS}
        for arm in ARMS:
            placements[arm].append(parts[arm])
    a, b = (np.array(placements[arm]) for arm in ARMS)
    report = dict(pairs=a.size, replicas=replicas, control=metrics(a), cards=metrics(b),
                  totals=totals, better=int((b < a).sum()), equal=int((b == a).sum()),
                  worse=int((b > a).sum()))
    # Resample paired lobbies within each frozen training replica, preserving its weight.
    changes = np.stack((b-a, (b <= 4).astype(int)-(a <= 4), (b == 1).astype(int)-(a == 1)), -1)
    rng = np.random.default_rng(42)
    bootstrap = []
    for _ in range(100):
        guard()
        sample = np.zeros((100, 3))
        for delta in changes:
            index = rng.integers(len(delta), size=(100, len(delta)))
            sample += delta[index].sum(1)
        bootstrap.extend(sample/a.size)
    for j, metric in enumerate(("mean", "top4", "first")):
        report[metric+"_change"] = dict(delta=float(changes[:, :, j].mean()),
            interval=np.percentile(np.array(bootstrap)[:, j], [2.5, 97.5]).tolist())
    (folder/"summary.json").write_text(json.dumps(report, indent=2))
    return report


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("run", type=Path)
    args = parser.parse_args()
    print(json.dumps(summarize(args.run), indent=2))
