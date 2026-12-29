"""Compare the original phone-branch Transformer to a compact Swift learner."""
import argparse
import json
import time
from pathlib import Path

import numpy as np
import torch
from torch.utils.data import DataLoader

from dataset import Samples, read_rows, vocabulary
from train import epoch, model_for


def inputs(folder):
    parts = [read_rows(folder / f"{name}.jsonl", "combat")
             for name in ("train", "validation", "test")]
    groups = [{row["game"] for row in part} for part in parts]
    if len(set.union(*groups)) != sum(map(len, groups)):
        raise ValueError("发现跨集合对局")
    print("对局数", list(map(len, groups)), "回合数", list(map(len, parts)))
    return parts


def transformer(folder, train, valid, test, seed):
    # Keep the architecture, optimizer, loss, batch size and default epoch count
    # from feature/live-learning-v1. Only the whole-game split has changed.
    torch.manual_seed(seed)
    device = torch.device("cpu")
    vocab = vocabulary(train)
    model = model_for("combat", vocab)
    opt = torch.optim.AdamW(model.parameters(), lr=3e-4)
    def batches(rows, shuffle=False, labeled=True):
        return DataLoader(Samples(rows, "combat", folder, vocab, labeled),
                          batch_size=16, shuffle=shuffle)
    path = folder / f"transformer-{seed}.pt"
    if path.exists():
        raise FileExistsError(path)
    best = float("inf")
    start = time.perf_counter()
    for step in range(1, 6):
        epoch(model, batches(train, True), device, opt)
        value = epoch(model, batches(valid), device)
        if value < best:
            best = value
            torch.save(dict(version=1, task="combat", vocab=vocab, labels=["胜", "平", "负"],
                            weights=model.state_dict(), seed=seed, epoch=step, validation=best), path)
    state = torch.load(path, map_location=device, weights_only=True)
    model.load_state_dict(state["weights"])
    model.eval()
    print("seed", seed, "parameters", sum(p.numel() for p in model.parameters()),
          "epoch", state["epoch"], "seconds", round(time.perf_counter()-start, 3))
    with torch.no_grad():
        return torch.cat([model(*xs).softmax(-1) for xs in batches(test, labeled=False)]).numpy()


def probabilities(rows):
    c = np.array([row["counts"] for row in rows], dtype=float)
    return c / c.sum(axis=1, keepdims=True)


def metrics(p, target, actual):
    if p.shape != target.shape or not np.all(np.isfinite(p) & (p >= 0)) or not np.allclose(p.sum(1), 1):
        raise ValueError("概率无效")
    keep = actual >= 0
    observed = np.eye(3)[actual[keep]]
    return dict(mae=float(np.abs(target-p).mean()), brier=float(((observed-p[keep])**2).sum(1).mean()),
                correct=int((p[keep].argmax(1) == actual[keep]).sum()), scored=int(keep.sum()))


def read(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def run(folder):
    torch.set_num_threads(1)
    train, valid, test = inputs(folder)
    target = probabilities(test)
    base = probabilities(train).mean(0)
    models = {"mean": np.tile(base, (len(test), 1)), "simulator": target,
              "compact": np.array(read(folder / "compact.jsonl"))}
    for seed in (42, 43, 44):
        models[f"transformer-{seed}"] = transformer(folder, train, valid, test, seed)
    # No result or placement is read until every prediction has been made.
    outcomes = read(folder / "results.jsonl")
    key = lambda r: (r["game"], r["turn"])
    if list(map(key, outcomes)) != list(map(key, test)):
        raise ValueError("战果与独立测试集不一致")
    actual = np.array([r["result"] if r["result"] is not None else -1 for r in outcomes])
    if not np.isin(actual, [-1, 0, 1, 2]).all() or not (actual >= 0).any():
        raise ValueError("无法验证实际战果")
    def grade(mask):
        return {k: metrics(p[mask], target[mask], actual[mask]) for k,p in models.items()}
    report = {"all": grade(slice(None)), "games": {}}
    for game in dict.fromkeys(r["game"] for r in test):
        mask = np.array([r["game"] == game for r in test])
        if (actual[mask] >= 0).any():
            report["games"][game] = grade(mask)
    print(json.dumps(report["all"], indent=2))
    (folder / "scores.json").write_text(json.dumps(report, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    run(parser.parse_args().folder)
