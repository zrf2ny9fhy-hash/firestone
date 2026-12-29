"""Study alternate choices on simulator-generated states only, never benchmark tasks."""
import argparse
import collections
import copy
import json
import os
from pathlib import Path
import tempfile

import numpy as np
import torch
from torch.nn import functional as F

from tavern_models import SeatPolicy
from tavern_train import BUILD, ENGINES, IdleGuard, MAX_STEPS, pack, play, read, validate


def candidates(point, rng):
    x, _, mask = point
    # The last nine header floats are the one-hot pending choice kind.
    if x[61] and mask[30:46].sum() >= 2:
        return "discover", (np.flatnonzero(mask[30:46])+30).tolist()
    buys = np.flatnonzero(mask[8:16])+8
    if x[59] and mask[0] and mask[1] and mask[3] and buys.size:
        return "economy", [0, 1, 3, int(rng.choice(buys))]
    return None, []


def rollout(game, seat, action, guard):
    branch = game.copy()
    branch.step(seat, action)
    for _ in range(MAX_STEPS):
        guard()
        if branch.is_over():
            if branch.truncated_combats or branch.turn_limit_end:
                return None
            places = branch.placements()
            if sorted(places) != list(range(1, 9)):
                raise ValueError("bad branch ranking")
            return places[seat]
        advanced = False
        for other in range(8):
            if branch.needs_action(other):
                branch.bot_play(other)
                advanced = True
        if not advanced:
            break
    raise RuntimeError("branch did not finish")


def dataset(gym, seeds, guard):
    layout = validate(gym)
    rows = []
    skipped = branches = 0
    for seed in seeds:
        rng = np.random.default_rng(seed)
        game = gym.Game(seed=seed)
        seat = seed % 8
        counts = collections.Counter()
        turns = set()
        for _ in range(MAX_STEPS):
            guard()
            if game.is_over() or min(counts[k] for k in ("discover", "economy")) >= 2:
                break
            for other in range(8):
                if other != seat and game.needs_action(other):
                    game.bot_play(other)
            if not game.needs_action(seat):
                continue
            point = read(game, seat, layout)
            kind, options = candidates(point, rng)
            if kind and counts[kind] < 2 and (game.turn, kind) not in turns:
                turns.add((game.turn, kind))
                places = [rollout(game, seat, a, guard) for a in options]
                branches += len(options)
                if None in places:
                    skipped += 1
                else:
                    target = np.zeros(245, dtype=np.float32)
                    target[options] = places
                    rows.append((kind, seed, point, target))
                    counts[kind] += 1
            game.step(seat, game.bot_action(seat))
        else:
            raise RuntimeError("source game stalled")
    print("seeds", len(seeds), "branches", branches, "skipped sets", skipped,
          "decisions", collections.Counter(r[0] for r in rows), flush=True)
    return rows, dict(seeds=[seeds.start, seeds.stop], branches=branches, skipped=skipped)


def specialize(model):
    model.requires_grad_(False)
    model.discovery = copy.deepcopy(model.slots[3]).requires_grad_(True)


def tune(model, rows, guard, specialist=False):
    # Distill one paired rollout per option. Soft targets give equal credit on ties.
    if specialist:
        rows = [r for r in rows if r[0] == "discover"]
        specialize(model)
    batch = pack([r[2] for r in rows])
    places = torch.tensor(np.stack([r[3] for r in rows]))
    target = (-places/2).masked_fill(places == 0, -torch.inf).softmax(1)
    opt = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad],
                            lr=.001 if specialist else .0002)
    for _ in range(3):
        for ix in torch.randperm(len(rows)).split(64):
            guard()
            logits, _ = model(*(v[ix] for v in batch))
            loss = F.cross_entropy(logits.masked_fill(places[ix] == 0, -1e4), target[ix])
            opt.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1., error_if_nonfinite=True)
            opt.step()


@torch.no_grad()
def assess(model, rows):
    results = {}
    for kind in ("economy", "discover"):
        subset = [r for r in rows if r[0] == kind]
        batch = pack([r[2] for r in subset])
        places = torch.tensor(np.stack([r[3] for r in subset]))
        logits, _ = model(*batch)
        chosen = logits.masked_fill(places == 0, -torch.inf).argmax(1)
        rank = places.gather(1, chosen[:, None]).flatten()
        best = places.masked_fill(places == 0, torch.inf).amin(1)
        results[kind] = dict(decisions=len(subset), games=len({r[1] for r in subset}),
                             mean_place=rank.mean().item(), regret=(rank-best).mean().item())
    return results


def experiment(gym, run, dest, specialist):
    guard = IdleGuard()
    guard()
    torch.set_num_threads(1)
    torch.manual_seed(42)
    layout = validate(gym)
    base = torch.load(run/"imitation.pt", map_location="cpu", weights_only=True)
    rules, upstream, signature = ENGINES[BUILD]
    expected = dict(build=BUILD, rules=rules, upstream=upstream, engine=signature,
                    layout=layout, vocab=gym.N_CARDS, policy="imitation", attention=None)
    if any(base.get(k) != v for k, v in expected.items()):
        raise ValueError("requires pinned pooled imitation model")
    model = SeatPolicy(layout, gym.N_CARDS)
    model.load_state_dict(base["weights"])
    train, training = dataset(gym, range(8000, 8192), guard)
    tune(model, train, guard, specialist)
    name = "discover_only" if specialist else "branch_trial"
    torch.save({**base, "weights": model.state_dict(), "policy": name}, dest/"trial.pt")
    evaluation = range(8400, 8528) if specialist else range(8200, 8264)
    games = range(8600, 8856) if specialist else range(8300, 8364)
    test, testing = dataset(gym, evaluation, guard)
    report = dict(training=training, testing=testing, policy=name, full_seeds=list(games))
    for key in ("trial", "imitation"):
        if key == "imitation":
            model = SeatPolicy(layout, gym.N_CARDS)
            model.load_state_dict(base["weights"])
        restricted = assess(model, test)
        scores = [play(gym, model, chunk.tolist(), guard, "greedy")[0]
                  for chunk in np.array_split(list(games), len(games)//64)]
        full = {k:sum(r[k] for r in scores) for k in ("games", "first", "top4", "actions", "forced_end")}
        full["placements"] = [p for r in scores for p in r["placements"]]
        full["mean"] = sum(full["placements"])/len(games)
        print(key, restricted, "full game", full["mean"], flush=True)
        report[key] = dict(restricted=restricted, full=full)
    (dest/"branches.json").write_text(json.dumps(report, indent=2))


if __name__ == "__main__":
    import taverngym
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("run", type=Path)
    parser.add_argument("--specialist", action="store_true")
    args = parser.parse_args()
    base = Path.home()/"Library/Application Support/FirestoneUIPrototype/AITrainer/sandbox"/BUILD
    base.mkdir(parents=True, exist_ok=True)
    path = Path(tempfile.mkdtemp(dir=base))
    print(path, flush=True)
    experiment(taverngym, args.run, path, args.specialist)
