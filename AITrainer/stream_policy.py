"""Offline streamer imitation. Reviewed pre-action clips only, never live page data."""
import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import tempfile

import torch
from torch import nn
from torch.nn import functional as F

from dataset import check_video, image_tensor
from models import VideoPolicy
from tavern_train import BUILD, IdleGuard

SPLITS = ("train", "validation", "test")
ACTIONS = 245


def validate_row(row, build):
    if row.get("reviewed") is not True or row.get("build") != build:
        raise ValueError("unreviewed clip or wrong build")
    if row.get("view") != "self" or row.get("outcome_confirmed") is not True:
        raise ValueError("require the creator's own action and a confirmed outcome")
    for field in ("creator", "source", "game", "rights_ref"):
        if not isinstance(row.get(field), str) or not row[field].strip():
            raise ValueError("missing provenance")
    times = row["frame_ms"]
    if (len(times) != 3 or any(type(t) is not int for t in [*times, row["action_ms"]])
            or not 0 <= times[0] < times[1] < times[2] < row["action_ms"]):
        raise ValueError("frames must precede decision")
    legal = row["legal"]
    if (row["split"] not in SPLITS or not isinstance(legal, list) or len(legal) < 2
            or any(type(i) is not int or not 0 <= i < ACTIONS for i in legal)
            or len(legal) != len(set(legal)) or type(row["target"]) is not int
            or row["target"] not in legal):
        raise ValueError("invalid action or target")


def load_clips(folder, build, guard):
    groups = defaultdict(list)
    seen = {}
    events = set()
    for path in sorted(folder.glob("review-*.jsonl")):
        guard()
        if path.is_symlink():
            raise ValueError("unexpected manifest link")
        for line in path.read_text().splitlines():
            row = json.loads(line)
            if row.get("reviewed") is not True:
                continue
            validate_row(row, build)
            batch = check_video(row, folder)
            hashes = tuple(hashlib.sha256((folder/n).read_bytes()).hexdigest() for n in row["frames"])
            split = row["split"]
            event = row["source"], row["action_ms"]
            if event in events or hashes in events:
                raise ValueError("duplicate clip")
            events.update((event, hashes))
            keys = [(k, row[k]) for k in ("creator", "source", "game")] + [("batch", batch)]
            for key in keys + [("frame", h) for h in hashes]:
                if seen.setdefault(key, split) != split:
                    raise ValueError("cross-split creator, recording, game or frame")
            groups[split].append(row)
    if any(not groups[k] for k in SPLITS):
        raise ValueError("need separate reviewed creators for training, validation and test")
    return groups


def policy():
    net = VideoPolicy()
    net.head = nn.Linear(net.head.in_features, ACTIONS)
    return net


def masked(net, images, legal):
    if not legal.any(-1).all():
        raise ValueError("no actions")
    return net(images).masked_fill(~legal, -torch.inf)


def epoch(net, rows, folder, guard, optimizer=None):
    train = optimizer is not None
    net.train(train)
    correct = 0
    by_creator = defaultdict(list)
    loss_sum = 0.
    order = torch.randperm(len(rows)) if train else torch.arange(len(rows))
    for indices in order.split(8):
        guard()
        batch = [rows[i] for i in indices.tolist()]
        images = torch.stack([torch.stack([image_tensor(folder/name) for name in r["frames"]])
                              for r in batch])
        legal = torch.zeros(len(batch), ACTIONS, dtype=torch.bool)
        for j, r in enumerate(batch):
            legal[j, r["legal"]] = True
        labels = torch.tensor([r["target"] for r in batch])
        with torch.set_grad_enabled(train):
            scores = masked(net, images, legal)
            loss = F.cross_entropy(scores, labels)
            if train:
                optimizer.zero_grad()
                loss.backward()
                nn.utils.clip_grad_norm_(net.parameters(), 1., error_if_nonfinite=True)
                optimizer.step()
        loss_sum += loss.item()*len(batch)
        for row, hit in zip(batch, scores.argmax(1).eq(labels).tolist(), strict=True):
            correct += hit
            by_creator[row["creator"]].append(hit)
    macro = sum(sum(v)/len(v) for v in by_creator.values())/len(by_creator)
    return dict(clips=len(rows), creators=len(by_creator), correct=correct, creator_mean=macro,
                nll=loss_sum/len(rows))


def train(folder, output, build, epochs):
    guard = IdleGuard()
    guard()
    if epochs < 1:
        raise ValueError("expected positive epochs")
    groups = load_clips(folder, build, guard)
    torch.set_num_threads(1)
    torch.manual_seed(42)
    model = policy()
    optimizer = torch.optim.AdamW(model.parameters(), lr=.0003)
    best = float("inf")
    for step in range(epochs):
        train_metrics = epoch(model, groups["train"], folder, guard, optimizer)
        valid = epoch(model, groups["validation"], folder, guard)
        if valid["nll"] < best:
            best = valid["nll"]
            torch.save(dict(build=build, epoch=step+1, weights=model.state_dict(),
                            train=train_metrics, validation=valid), output/"video-targets.pt")
    frozen = torch.load(output/"video-targets.pt", weights_only=True, map_location="cpu")
    model.load_state_dict(frozen.pop("weights"))
    frozen["test"] = epoch(model, groups["test"], folder, guard)
    (output/"video-results.json").write_text(json.dumps(frozen, indent=2))
    return frozen


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--build", required=True, choices=(BUILD, "37.2.258741", "36.6.3.253932"))
    parser.add_argument("--epochs", type=int, default=5)
    args = parser.parse_args()
    os.umask(0o077)
    base = Path.home()/"Library/Application Support/FirestoneUIPrototype/AITrainer/stream"/args.build
    base.mkdir(parents=True, exist_ok=True)
    dest = Path(tempfile.mkdtemp(dir=base))
    print(dest)
    print(train(args.folder, dest, args.build, args.epochs))
