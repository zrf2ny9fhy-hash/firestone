"""Freeze on validation seeds, then replay unseen lobbies against two opponent pools."""
import argparse
from collections import Counter
import hashlib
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
from tavern_train import IdleGuard, BUILD
from trade_policy import play
from trade_value import load_terms, fingerprint

VALIDATE = range(1801000, 1801512)
POOLS = {"scripted": range(1900000, 1903072), "mixed": range(1910000, 1911536)}
SCALES = (20, 48, 90, 160)
RIVALS = (0, 16, 32, 64)
ARMS = ("script", "trade", "first", "second")
BLOCK = 128


def protocol(folder):
    source = hashlib.sha256()
    for file in ("trade_corpus.py", "trade_value.py", "trade_policy.py", "trade_league.py"):
        source.update(Path(__file__).with_name(file).read_bytes())
    return dict(build=BUILD, source=source.hexdigest(), first=fingerprint(folder),
                second=fingerprint(folder/"mix"))


def save(path, item):
    check_scene()
    tmp = path.with_suffix(".partial")
    tmp.write_text(json.dumps(item, allow_nan=False, indent=2))
    tmp.replace(path)


def play_batch(gym, seeds, arm, guard, opponents=()):
    places, stats = [], Counter()
    for seed in seeds:
        pos, counts = play(gym, seed, *arm, guard, opponents)
        places.append(pos)
        stats.update(counts)
    return dict(places=places, counts=dict(stats))


def selected(scores):
    return min(SCALES, key=lambda s: (sum(scores[str(s)]["places"]), s))


def freeze(gym, folder, guard):
    output = folder/"frozen.json"
    if output.exists():
        raise ValueError("validation is frozen")
    info = protocol(folder)
    first = load_terms(gym, folder)
    second = load_terms(gym, folder/"mix", info["first"])
    data = dict(info=info, seeds=list(VALIDATE), scales={}, scores={})
    for k, model in zip(ARMS[2:], (first, second), strict=True):
        terms = model.mean(0).tolist()
        scores = {}
        for scale in SCALES:
            trial = play_batch(gym, VALIDATE, (terms, scale), guard)
            scores[str(scale)] = trial
            print(k, scale, np.mean(trial["places"]), flush=True)
        data["scores"][k] = scores
        data["scales"][k] = selected(scores)
    save(output, data)
    print("frozen", data["scales"], flush=True)


def check_batch(result, n):
    places, stats = result["places"], result["counts"]
    if (len(places) != n or any(type(p) is not int or not 1 <= p <= 8 for p in places)
            or any(type(v) is not int or v < 0 for v in stats.values())
            or stats.get("steps", 0) < n or stats.get("planned", 0) != sum(stats.get(k, 0)
                for k in ("follow_buy", "follow_play", "changed", "unresolved"))):
        raise ValueError("invalid placements or sale follow-ups")


def load_frozen(folder):
    data = json.loads((folder/"frozen.json").read_text())
    if data["info"] != protocol(folder) or data["seeds"] != list(VALIDATE):
        raise ValueError("changed source, seeds or checkpoint")
    for name in ARMS[2:]:
        scores = data["scores"][name]
        for scale in SCALES:
            check_batch(scores[str(scale)], len(VALIDATE))
        if data["scales"][name] != selected(scores):
            raise ValueError("invalid frozen scale")
    return data


def compare(places, guard):
    out = {}
    for left, right in (("script", "trade"), ("script", "first"), ("trade", "first"),
                        ("script", "second"), ("trade", "second"), ("first", "second")):
        guard()
        out[right+"-"+left] = paired(places[left], places[right])
    return out


def evaluate(gym, folder, guard):
    frozen = load_frozen(folder)
    first = load_terms(gym, folder)
    second = load_terms(gym, folder/"mix", frozen["info"]["first"])
    scales = frozen["scales"]
    arms = dict(script=(None, None), trade=(None, 0), first=(first.mean(0).tolist(), scales["first"]),
                second=(second.mean(0).tolist(), scales["second"]))
    # Fixed independent first-generation replicas instead of the training ensemble.
    rivals = [(None, 0)]+[(t.tolist(), s) for t, s in zip(first, RIVALS[1:], strict=True)]
    digest = hashlib.sha256((folder/"frozen.json").read_bytes()).hexdigest()
    summary = dict(frozen=digest, scales=scales, pools={})
    for pool, seeds in POOLS.items():
        opponents = () if pool == "scripted" else rivals
        places = {k: [] for k in arms}
        totals = {k: Counter() for k in arms}
        for start in range(0, len(seeds), BLOCK):
            guard()
            group = list(seeds[start:start+BLOCK])
            path = folder/f"{pool}-{start}.json"
            meta = dict(seeds=group, frozen=digest, pool=pool)
            if path.exists():
                block = json.loads(path.read_text())
                if block["meta"] != meta:
                    raise ValueError("incompatible saved block")
            else:
                block = dict(meta=meta, results={k: play_batch(gym, group, a, guard, opponents)
                                                for k, a in arms.items()})
                save(path, block)
            for k in arms:
                trial = block["results"][k]
                check_batch(trial, len(group))
                places[k].extend(trial["places"])
                totals[k].update(trial["counts"])
            print(pool, start+len(group), flush=True)
        stats = {k: dict(metrics(np.array(v)), counts=dict(totals[k])) for k, v in places.items()}
        summary["pools"][pool] = dict(pairs=len(seeds), stats=stats, differences=compare(places, guard))
        print(pool, {k: v["mean"] for k, v in stats.items()}, flush=True)
    save(folder/"league.json", summary)


if __name__ == "__main__":
    import taverngym as gym
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    parser.add_argument("stage", choices=("freeze", "evaluate"))
    args = parser.parse_args()
    torch.set_num_threads(1)
    (freeze if args.stage == "freeze" else evaluate)(gym, args.run, IdleGuard())
