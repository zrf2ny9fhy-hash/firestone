"""Matched, offline entity-attention experiments. Never load TavernBench answers."""
import itertools
import json
import os
from pathlib import Path
import tempfile
import time

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

from tavern_models import EntityPolicy, SeatPolicy
from tavern_train import (BUILD, UPSTREAM, IdleGuard, finish_with_bots,
                          pack, play, read, validate)


def examples(gym, layout, seeds, limit, guard):
    rows, actions = [], []
    def collect(game, seat, action):
        point = read(game, seat, layout)
        if point[2].sum() > 1:
            rows.append(point)
            actions.append(action)
    for seed in seeds:
        finish_with_bots(gym.Game(seed=seed), guard, collect)
    if len(rows) < limit:
        raise ValueError("insufficient decisions")
    indices = np.random.default_rng(seeds[0]).choice(len(rows), limit, replace=False)
    return pack([rows[i] for i in indices]), torch.tensor([actions[i] for i in indices])


@torch.inference_mode()
def measure(model, data, guard):
    model.eval()
    batch, labels = data
    scores = []
    for i in torch.arange(len(labels)).split(64):
        guard()
        scores.append(model(*(v[i] for v in batch))[0])
    scores = torch.cat(scores)
    durations = []
    for i in range(110):
        guard()
        point = tuple(v[i:i+1] for v in batch)
        start = time.perf_counter_ns()
        model(*point)
        if i >= 10:
            durations.append((time.perf_counter_ns()-start)/1e6)
    return dict(match=round((scores.argmax(1) == labels).float().mean().item(), 5),
                cross_entropy=round(F.cross_entropy(scores, labels).item(), 5),
                p50_ms=round(float(np.median(durations)), 3),
                p95_ms=round(float(np.percentile(durations, 95)), 3))


def compare(gym, dest):
    guard = IdleGuard()
    guard()
    layout = validate(gym)
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    train, holdout, games = list(range(3000, 3008)), list(range(3100, 3104)), list(range(3200, 3216))
    batch, labels = examples(gym, layout, train, 4096, guard)
    val = examples(gym, layout, holdout, 2048, guard)
    rows = []
    configs = ((0, 0), (4, 4), (4, 8), (8, 4), (8, 8))
    for seed, (depth, heads) in itertools.product((42, 43, 44), configs):
        torch.manual_seed(seed)
        model = (EntityPolicy(layout, gym.N_CARDS, depth, heads) if depth
                 else SeatPolicy(layout, gym.N_CARDS))
        opt = torch.optim.AdamW(model.parameters(), lr=.001)
        start = time.monotonic()
        for i in torch.arange(len(labels)).split(64):
            guard()
            logits, _ = model(*(v[i] for v in batch))
            loss = F.cross_entropy(logits, labels[i])
            opt.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1., error_if_nonfinite=True)
            opt.step()
        row = dict(seed=seed, depth=depth, heads=heads, params=sum(p.numel() for p in model.parameters()),
                   train_seconds=round(time.monotonic()-start, 2), **measure(model, val, guard))
        print(row, flush=True)
        row["games"] = play(gym, model, games, guard, "greedy")[0]
        rows.append(row)
    report = dict(build=BUILD, upstream=UPSTREAM, train=train, heldout=holdout, games=games,
                  decisions=len(labels), heldout_decisions=len(val[1]), results=rows)
    (dest/"scale.json").write_text(json.dumps(report, indent=2))


if __name__ == "__main__":
    import taverngym
    os.umask(0o077)
    base = Path.home()/"Library/Application Support/FirestoneUIPrototype/AITrainer/sandbox"/BUILD
    base.mkdir(parents=True, exist_ok=True)
    path = Path(tempfile.mkdtemp(dir=base))
    print(path, flush=True)
    compare(taverngym, path)
