"""Additional fresh lobbies for single training shards and matched-scale comparisons."""
import argparse
import json
import os
from pathlib import Path

from scene_guard import check_scene

if __name__ == "__main__":
    os.umask(0o077)
    os.nice(14)
    check_scene()

import numpy as np
import torch

from tavern_compare import paired
from tavern_results import metrics
from tavern_train import IdleGuard
from trade_league import load_frozen, play_batch, check_batch, save
from trade_value import REPLICAS, load_terms

SIZE = 512
START = 1920000
FIXED = (20, 48)


def run(gym, folder, guard):
    settings = load_frozen(folder)
    terms = [load_terms(gym, folder), load_terms(gym, folder/"mix", settings["info"]["first"])]
    pooled, per_replica = {}, []
    for i in range(REPLICAS):
        start = START+i*SIZE
        seeds = range(start, start+SIZE)
        arms = {"script": (None, None), "trade": (None, 0)}
        for name, t in zip(("first", "second"), terms, strict=True):
            # At both scales use a single replica, never the three-model average.
            for scale in FIXED:
                arms[name+str(scale)] = (t[i].tolist(), scale)
        path = folder/f"replica-{i}.json"
        meta = dict(info=settings["info"], replica=i, seeds=list(seeds), fixed=list(FIXED))
        if not path.exists():
            results = {}
            for name, arm in arms.items():
                trial = play_batch(gym, seeds, arm, guard)
                check_batch(trial, SIZE)
                results[name] = trial
            save(path, dict(meta=meta, results=results))
        data = json.loads(path.read_text())
        if meta != data["meta"] or set(data["results"]) != set(arms):
            raise ValueError("wrong replica block")
        scores = {}
        for name, trial in data["results"].items():
            check_batch(trial, SIZE)
            scores[name] = metrics(np.asarray(trial["places"]))
            pooled.setdefault(name, []).extend(trial["places"])
        print(i, {k:v["mean"] for k,v in scores.items()}, flush=True)
        per_replica.append(scores)
    differences = {}
    for scale in FIXED:
        a, b = "first"+str(scale), "second"+str(scale)
        for l, r in (("trade", a), ("trade", b), (a, b)):
            guard()
            differences[r+"-"+l] = paired(pooled[l], pooled[r])
    save(folder/"replicas.json", dict(info=settings["info"], shards=per_replica, differences=differences,
         overall={k:metrics(np.asarray(v)) for k,v in pooled.items()}))


if __name__ == "__main__":
    import taverngym as gym
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    args = parser.parse_args()
    torch.set_num_threads(1)
    run(gym, args.run, IdleGuard())
