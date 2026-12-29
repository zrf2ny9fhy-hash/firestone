"""Replay the same evaluation lobbies with the scripted policy in the focal seat."""
import argparse
import json
import os
from pathlib import Path
from types import SimpleNamespace

from tavern_compare import paired
from tavern_large import ARMS, BATCH, SEEDS, PER_REPLICA, identity, lobbies, verify_block
from tavern_results import metrics
from tavern_train import IdleGuard, play, validate
import numpy as np


def compare(gym, run, replica):
    guard = IdleGuard()
    guard()
    player = SimpleNamespace(layout=validate(gym))
    meta = identity(run, replica)
    folder = run/"paired-12288"
    places = {k:[] for k in ARMS}
    reference, forced, cuts, limits = [], 0, 0, 0
    for block in range(PER_REPLICA//BATCH):
        seeds = lobbies(replica, block)
        row = json.loads((folder/f"{replica}-{block:02d}.json").read_text())
        verify_block(row, meta, seeds)
        for arm in ARMS:
            places[arm].extend(row[arm]["placements"])
        scores, _ = play(gym, player, seeds, guard, "script")
        reference.extend(scores["placements"])
        forced += scores["forced_end"]
        cuts += scores["truncated_combats"]
        limits += scores["turn_limit"]
    result = dict(meta=meta, reference=reference, metrics=metrics(np.array(reference)),
                  forced_end=forced, truncated_combats=cuts, turn_limit=limits)
    for arm in ARMS:
        guard()
        # Same paired resampling, with bounded peak memory.
        result[arm] = paired(reference, places[arm])
    (folder/f"reference-{replica}.json").write_text(json.dumps(result))
    print(replica, result["metrics"], result["cards"], flush=True)


if __name__ == "__main__":
    import taverngym
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("run", type=Path)
    parser.add_argument("replica", type=int, choices=SEEDS)
    args = parser.parse_args()
    compare(taverngym, args.run, args.replica)
