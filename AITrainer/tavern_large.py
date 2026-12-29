"""Restartable paired trials with disjoint lobby seeds for three training replicas."""
import argparse
import hashlib
import json
import os
from pathlib import Path

import torch

from tavern_cards import load_trial
from tavern_train import BUILD, UPSTREAM, IdleGuard, play

SEEDS = (42, 43, 44)
ARMS = ("control", "cards")
BATCH = 128
PER_REPLICA = 4096


def lobbies(replica, block):
    if block not in range(PER_REPLICA//BATCH):
        raise ValueError("unknown block")
    start = 20000 + SEEDS.index(replica)*PER_REPLICA + block*BATCH
    return list(range(start, start+BATCH))


def identity(run, replica):
    weights = {arm:hashlib.sha256((run/f"{arm}-{replica}.pt").read_bytes()).hexdigest()
               for arm in ARMS}
    return dict(build=BUILD, upstream=UPSTREAM, replica=replica, weights=weights,
                protocol=1, batch=BATCH, games=PER_REPLICA)


def verify_block(record, meta, seeds):
    if record["meta"] != meta or record["seeds"] != seeds:
        raise ValueError("incompatible saved trial")
    for arm in ARMS:
        scores = record[arm]
        places = scores["placements"]
        if (len(places) != len(seeds) or any(p not in range(1, 9) for p in places)
                or scores["games"] != len(seeds) or scores["first"] != places.count(1)
                or scores["top4"] != sum(p <= 4 for p in places)):
            raise ValueError("invalid saved placements")


def run_blocks(gym, source, run, replica):
    guard = IdleGuard()
    guard()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    folder = run/"paired-12288"
    folder.mkdir(exist_ok=True)
    meta = identity(run, replica)
    models = {}
    for arm in ARMS:
        path = run/f"{arm}-{replica}.pt"
        info = torch.load(path, weights_only=True, map_location="cpu")
        if info["seed"] != replica or info["kind"] != arm:
            raise ValueError("mislabeled checkpoint")
        models[arm] = load_trial(gym, source, path)
    for block in range(PER_REPLICA//BATCH):
        guard()
        seeds = lobbies(replica, block)
        output = folder/f"{replica}-{block:02d}.json"
        if output.exists():
            verify_block(json.loads(output.read_text()), meta, seeds)
            continue
        record = dict(meta=meta, seeds=seeds)
        for arm in ARMS:
            record[arm] = play(gym, models[arm], seeds, guard, "greedy")[0]
        verify_block(record, meta, seeds)
        temp = output.with_suffix(f".{os.getpid()}.tmp")
        temp.write_text(json.dumps(record))
        temp.replace(output)
        print(replica, (block+1)*BATCH, "pairs", flush=True)


if __name__ == "__main__":
    import taverngym
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("run", type=Path)
    parser.add_argument("replica", type=int, choices=SEEDS)
    args = parser.parse_args()
    run_blocks(taverngym, args.source, args.run, args.replica)
