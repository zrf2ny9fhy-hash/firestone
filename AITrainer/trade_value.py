"""Fit additive per-card value terms to terminal placements in disjoint lobbies."""
import argparse
import hashlib
import os
from pathlib import Path
from scene_guard import check_scene

if __name__ == "__main__":
    os.umask(0o077)
    os.nice(14)
    check_scene()

import numpy as np
import torch
from torch import nn

from tavern_train import BUILD, ENGINES, IdleGuard
from trade_corpus import BLOCK, BLOCKS, TRAIN_START, MIX_START, GLOBAL, WIDTH, verify

REPLICAS = 3
EPOCHS = 10
PROTOCOL = 1


def blocks(replica):
    if replica not in range(REPLICAS) or BLOCKS % REPLICAS:
        raise ValueError("invalid training shard")
    n = BLOCKS // REPLICAS
    return range(replica*n, (replica+1)*n)


def fingerprint(run):
    digest = hashlib.sha256()
    for i in range(REPLICAS):
        digest.update((run/f"value-{i}.pt").read_bytes())
    return digest.hexdigest()


def read_block(folder, block, vocab, parent=""):
    with np.load(folder/f"games-{block:02d}.npz", allow_pickle=False) as data:
        if (data["build"].item() != BUILD or data["signature"].item() != ENGINES[BUILD][-1]
                or (data["parent"].item() if "parent" in data else "") != parent):
            raise ValueError("wrong game data")
        seeds, seats, turns, labels, x, board, ids = [data[k] for k in
            ("seed", "seat", "turn", "place", "context", "board", "ids")]
    start = (MIX_START if parent else TRAIN_START)+BLOCK*block
    n = len(seeds)
    if (not np.array_equal(np.unique(seeds), np.arange(start, start+BLOCK))
            or any(v.shape != (n,) or v.dtype.kind not in "iu" for v in (seeds, seats, turns, labels))
            or not ((seats >= 0) & (seats < 8) & (turns >= 3) & (turns <= 16)
                    & (labels >= 1) & (labels <= 8)).all()
            or len(np.unique((seeds*8+seats)*32+turns)) != n
            or x.shape != (n, len(GLOBAL)) or board.shape != (n, 7, WIDTH) or ids.shape != (n, 7)
            or ids.dtype.kind not in "iu" or ids.min() < 0 or ids.max() >= vocab
            or not np.isfinite(x).all() or not np.isfinite(board).all()
            or not np.array_equal(ids > 0, board[:, :, 0])
            or not np.array_equal(np.rint(x[:, 0]*20), turns)):
        raise ValueError("corrupt, duplicate or out-of-split seat data")
    return x, board, ids, labels


def inputs(x, board):
    # All terms describe only the seat before combat. Adjust for raw stats,
    # keywords and context before attributing residual value to a card.
    stats = board[:, :, :20].clone()
    stats[:, :, 1:4] = torch.log1p(stats[:, :, 1:4].clamp_min(0))
    race = board[:, :, 20:]
    shared = ((race @ race.transpose(1, 2) > 0).sum(2)-1).clamp(0, 6)/6
    early = ((.65-x[:, 0])/.45).clamp(0, 1)[:, None].expand_as(shared)
    factors = torch.stack([torch.ones_like(shared), early, shared], dim=2)
    return stats.sum(1), factors


class BoardValue(nn.Module):
    def __init__(self, vocab):
        super().__init__()
        self.context = nn.Sequential(nn.Linear(len(GLOBAL)+20, 32), nn.SiLU(), nn.Linear(32, 1))
        self.card = nn.Embedding(vocab, 3, padding_idx=0)
        nn.init.zeros_(self.card.weight)

    def forward(self, x, stats, ids, factors):
        adjusted = self.context(torch.cat([x, stats], dim=1)).squeeze(1)
        return adjusted + (self.card(ids)*factors).sum(dim=(1, 2))


def fit(gym, folder, replica, guard, parent=""):
    seed = 4610+replica
    torch.manual_seed(seed)
    arrays = []
    for b in blocks(replica):
        guard()
        arrays.append(read_block(folder, b, gym.N_CARDS, parent))
    x, board, ids, place = [torch.from_numpy(np.concatenate(cols)) for cols in zip(*arrays, strict=True)]
    stats, factors = inputs(x, board)
    del board, arrays
    target = 4.5-place.float()
    count = torch.bincount(ids.flatten(), minlength=gym.N_CARDS)
    model = BoardValue(gym.N_CARDS)
    optim = torch.optim.Adam(model.parameters(), lr=.012)
    losses = []
    for epoch in range(EPOCHS):
        total = 0.
        for i in torch.randperm(len(x)).split(1024):
            guard()
            errors = model(x[i], stats[i], ids[i], factors[i])-target[i]
            mse = errors.square().mean()
            penalty = model.card.weight.square().sum() * (175/len(x))
            optim.zero_grad()
            (mse+penalty).backward()
            nn.utils.clip_grad_norm_(model.parameters(), 2., error_if_nonfinite=True)
            optim.step()
            total += len(i)*mse.item()
        losses.append(round(total/len(x), 5))
    return dict(protocol=PROTOCOL, replica=replica, seed=seed, build=BUILD, engine=ENGINES[BUILD][-1], parent=parent,
                blocks=list(blocks(replica)), n=len(x), count=count, vocab=gym.N_CARDS,
                lobbies=BLOCK*len(blocks(replica)), losses=losses, weights=model.state_dict())


def load_terms(gym, run, parent=""):
    verify(gym)
    terms = []
    for i in range(REPLICAS):
        d = torch.load(run/f"value-{i}.pt", weights_only=True, map_location="cpu")
        if (d["protocol"] != PROTOCOL or d["replica"] != i or d["blocks"] != list(blocks(i))
                or d.get("parent", "") != parent
                or d["vocab"] != gym.N_CARDS or d["build"] != BUILD or d["engine"] != ENGINES[BUILD][-1]):
            raise ValueError("incompatible weights")
        value = d["weights"]["card.weight"]
        if (value.shape != (gym.N_CARDS, 3) or not torch.isfinite(value).all()
                or value[0].any() or value[d["count"] == 0].any()):
            raise ValueError("invalid per-card terms")
        terms.append(value)
    return torch.stack(terms)


if __name__ == "__main__":
    import taverngym as gym
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    parser.add_argument("--parent", type=Path)
    args = parser.parse_args()
    verify(gym)
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    parent = fingerprint(args.parent) if args.parent else ""
    for i in range(REPLICAS):
        path = args.run/f"value-{i}.pt"
        if not path.exists():
            data = fit(gym, args.run/"games", i, IdleGuard(), parent)
            check_scene()
            tmp = path.with_suffix(".partial")
            torch.save(data, tmp)
            tmp.replace(path)
            print(i, data["n"], data["losses"], flush=True)
    terms = load_terms(gym, args.run, parent)
    print(terms.shape, terms.amin().item(), terms.amax().item())
