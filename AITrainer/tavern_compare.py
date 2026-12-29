"""Paired evaluation of two frozen attention policies on fresh scripted lobbies."""
import argparse
import json
import os
from pathlib import Path
import tempfile

import numpy as np
import torch

from tavern_models import EntityPolicy
from tavern_train import BUILD, ENGINES, IdleGuard, play, validate


def evaluate(gym, path, config, guard, seeds):
    layout = validate(gym)
    rules, upstream, engine = ENGINES[BUILD]
    data = torch.load(path/"imitation.pt", map_location="cpu", weights_only=True)
    expected = dict(build=BUILD, rules=rules, upstream=upstream, engine=engine,
                    layout=layout, vocab=gym.N_CARDS, policy="imitation", attention=config)
    if any(data[k] != v for k, v in expected.items()):
        raise ValueError("wrong attention checkpoint")
    model = EntityPolicy(layout, gym.N_CARDS, *config)
    model.load_state_dict(data["weights"])
    places = []
    forced = 0
    for i in range(0, len(seeds), 32):
        r = play(gym, model, seeds[i:i+32], guard, "greedy")[0]
        places.extend(r["placements"])
        forced += r["forced_end"]
    return dict(placements=places, mean=sum(places)/len(places), first=places.count(1),
                top4=sum(p <= 4 for p in places), forced_end=forced)


def paired(small, large):
    if len(small) != len(large) or not len(small):
        raise ValueError("unpaired placements")
    diff = np.array(large)-np.array(small)
    rng = np.random.default_rng(42)
    samples = np.concatenate([rng.choice(diff, size=(100, len(diff))).mean(1) for _ in range(100)])
    return dict(delta=float(diff.mean()), interval=np.percentile(samples, [2.5, 97.5]).tolist(),
                better=int((diff < 0).sum()), equal=int((diff == 0).sum()), worse=int((diff > 0).sum()))


if __name__ == "__main__":
    import taverngym
    parser = argparse.ArgumentParser()
    parser.add_argument("small", type=Path)
    parser.add_argument("large", type=Path)
    args = parser.parse_args()
    guard = IdleGuard()
    guard()
    os.umask(0o077)
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    seeds = list(range(9000, 9256))
    report = dict(build=BUILD, seeds=seeds)
    for name, folder, config in (("small", args.small, (4, 4)), ("large", args.large, (8, 8))):
        report[name] = evaluate(taverngym, folder, config, guard, seeds)
        print(name, {k:v for k, v in report[name].items() if k != "placements"}, flush=True)
    report["paired"] = paired(report["small"]["placements"], report["large"]["placements"])
    print(report["paired"])
    base = Path.home()/"Library/Application Support/FirestoneUIPrototype/AITrainer/sandbox"/BUILD
    base.mkdir(parents=True, exist_ok=True)
    dest = Path(tempfile.mkdtemp(dir=base))
    (dest/"paired.json").write_text(json.dumps(report, indent=2))
    print(dest)
