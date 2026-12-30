"""Check all fits and replay sampled lobbies from an existing local run."""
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

from tavern_train import IdleGuard
from trade_corpus import outcomes, TRAIN_START, MIX_START, BLOCK
from trade_value import fit, load_terms, blocks, REPLICAS
from trade_league import load_frozen, RIVALS, POOLS
from trade_policy import play


def verify_replay(gym, folder, guard):
    settings = load_frozen(folder)
    first = load_terms(gym, folder)
    parent = settings["info"]["first"]
    second = load_terms(gym, folder/"mix", parent)
    terms = first.mean(0).tolist()
    for root, base, digest in ((folder, TRAIN_START, ""), (folder/"mix", MIX_START, parent)):
        for i in range(REPLICAS):
            guard()
            orig = torch.load(root/f"value-{i}.pt", map_location="cpu", weights_only=True)
            new = fit(gym, root/"games", i, guard, digest)
            if (new["n"] != orig["n"] or not torch.equal(orig["count"], new["count"])
                    or any(not torch.equal(t, orig["weights"][k]) for k, t in new["weights"].items())):
                raise ValueError("training not reproduced")
            block = blocks(i).start
            with np.load(root/"games"/f"games-{block:02d}.npz", allow_pickle=False) as data:
                seed = base+block*BLOCK
                at = data["seed"] == seed
                rows = outcomes(gym, seed, guard, terms if digest else None)
                keys = ("seed", "seat", "turn", "context", "ids", "board", "place")
                for key, values in zip(keys, zip(*rows, strict=True), strict=True):
                    if not np.array_equal(data[key][at], np.stack(values)):
                        raise ValueError("training replay changed")
            print(base, i, "training and observation replay match", flush=True)
    arms = dict(script=(None, None), trade=(None, 0), first=(terms, settings["scales"]["first"]),
                second=(second.mean(0).tolist(), settings["scales"]["second"]))
    for pool, seeds in POOLS.items():
        rivals = [] if pool == "scripted" else [(None, 0)]+[
            (t.tolist(), s) for t, s in zip(first, RIVALS[1:], strict=True)]
        block = json.loads((folder/f"{pool}-0.json").read_text())
        for name, arm in arms.items():
            for seed, place in zip(seeds[:12], block["results"][name]["places"][:12], strict=True):
                if place != play(gym, seed, *arm, guard, rivals)[0]:
                    raise ValueError("evaluation placement changed")
        print(pool, "48 evaluation placements reproduced", flush=True)


if __name__ == "__main__":
    import taverngym as gym
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    args = parser.parse_args()
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    verify_replay(gym, args.run, IdleGuard())
