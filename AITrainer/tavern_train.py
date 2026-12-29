"""Version-isolated solo Battlegrounds training. No Firestone runtime integration."""
import argparse
import copy
import hashlib
import json
import os
from pathlib import Path
import statistics
import time

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F

from recruit import check_scene
from tavern_models import EntityPolicy, SeatPolicy, SIZES

BUILD = "37.0.2.256589"
RULES = "37.0.2"
UPSTREAM = "1c2086a997afde46d68c6c5992cab194ddcfce88"
HISTORICAL = "36.6.3.253932"
ENGINES = {
    BUILD: (RULES, UPSTREAM, "aabaff19d45b25ea"),
    HISTORICAL: ("36.6.3", "fb61201a557ddd36a411cf44aac51ce4d9b606ce", "c807e9aa1a6746ee"),
}
OFFSETS = ("A_END", "A_BUY", "A_SELL", "A_ACTIVATE", "A_CHOOSE", "A_PLAY", "A_MAGNETIZE", "A_MOVE")
MAX_STEPS = 10000


def validate(gym, build=BUILD):
    rules, _, signature = ENGINES[build]
    layout = dict(gym.layout())
    offsets = [layout[key] for key in OFFSETS] + [gym.N_ACTIONS]
    if (gym.game_version() != build or gym.server_rules_version() != rules or
            offsets != [0, *np.cumsum(SIZES)] or
            gym.OBS_CARDS != 124 or gym.OBS_FLOATS != 3227):
        raise ValueError("simulator build, rules or observation schema mismatch")
    if gym.build_info()["source_hash"] != signature:
        raise ValueError("unverified simulator source")
    return layout


class IdleGuard:
    def __init__(self):
        self.next = 0

    def __call__(self):
        if time.monotonic() >= self.next:
            check_scene()
            self.next = time.monotonic() + 1


def read(game, seat, layout):
    # No state_json, full board or opponent hidden information in the model.
    floats, ids = game.observe(seat)
    x = np.frombuffer(floats, dtype="<f4")
    cards = np.frombuffer(ids, dtype="<i4")
    mask = np.frombuffer(game.legal_mask(seat), dtype=np.uint8).astype(bool)
    if (x.size != layout["OBS_FLOATS"] or cards.size != layout["OBS_CARDS"] or
            mask.size != layout["N_ACTIONS"] or not mask.any() or not np.isfinite(x).all()):
        raise ValueError("bad observation")
    return x, cards, mask


def pack(items):
    return tuple(torch.from_numpy(np.stack(t)) for t in zip(*items, strict=True))


def finish_with_bots(game, guard, collect=None):
    count = 0
    digest = hashlib.sha256()
    while not game.is_over():
        guard()
        advanced = False
        for seat in range(8):
            if not game.needs_action(seat):
                continue
            if count >= MAX_STEPS:
                raise ValueError("scripted game exceeded step budget")
            action = game.bot_action(seat)
            if not game.legal_mask(seat)[action]:
                raise ValueError("illegal scripted action")
            if collect is not None:
                collect(game, seat, action)
            digest.update(bytes((seat, action)))
            game.step(seat, action)
            advanced = True
            count += 1
        if not advanced:
            raise RuntimeError("no ready seat")
    places = list(game.placements())
    if sorted(places) != list(range(1, 9)):
        raise RuntimeError("invalid placements")
    return dict(places=places, actions=count, trace=digest.hexdigest())


def replay_check(gym, seed, guard):
    game = gym.Game(seed=seed)
    if game.num_players != 8:
        raise ValueError("expected eight seats")
    for _ in range(32):
        seat = next(p for p in range(8) if game.needs_action(p))
        game.step(seat, game.bot_action(seat))
    saved = game.state_json()
    replay = gym.Game.from_json(saved)
    if replay.state_json() != saved:
        raise ValueError("non-identical restored state")
    seat = next(p for p in range(8) if replay.needs_action(p))
    illegal = next(i for i, ok in enumerate(replay.legal_mask(seat)) if not ok)
    try:
        replay.step(seat, illegal)
    except ValueError:
        pass
    else:
        raise ValueError("illegal move accepted")
    if replay.state_json() != saved:
        raise ValueError("rejected action mutated game")
    left = finish_with_bots(game, guard)
    right = finish_with_bots(replay, guard)
    if left != right or game.state_json() != replay.state_json():
        raise ValueError("replay diverged")
    return dict(seed=seed, verified=True, rejected_unchanged=True, **left)


def imitate(gym, model, seeds, epochs, guard, learning_rate=.003):
    examples, labels, outcomes = [], [], []
    for seed in seeds:
        seats = []
        def collect(g, seat, a):
            point = read(g, seat, model.layout)
            if point[2].sum() > 1:
                examples.append(point)
                labels.append(a)
                seats.append(seat)
        result = finish_with_bots(gym.Game(seed=seed), guard, collect)
        outcomes.extend((4.5-result["places"][p])/3.5 for p in seats)
    batch = pack(examples)
    y, returns = torch.tensor(labels), torch.tensor(outcomes)
    optimizer = torch.optim.AdamW(model.parameters(), lr=learning_rate)
    losses = []
    for _ in range(epochs):
        total = 0.
        for i in torch.randperm(len(y)).split(192):
            guard()
            logits, values = model(*(v[i] for v in batch))
            loss = F.cross_entropy(logits, y[i]) + .25*F.mse_loss(values, returns[i])
            optimizer.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1., error_if_nonfinite=True)
            optimizer.step()
            total += loss.item()*len(i)
        losses.append(round(total/len(y), 5))
    return dict(games=len(seeds), decisions=len(y), losses=losses)


@torch.no_grad()
def play(gym, model, seeds, guard, kind):
    """One seat vs seven scripted seats. Same seed/seat scheduling for every policy."""
    rng = np.random.default_rng(seeds[0])
    games = [gym.Game(seed=s) for s in seeds]
    traces = [[] for _ in games]
    steps = [0]*len(games)
    turns = [None]*len(games)
    consecutive = [0]*len(games)
    forced = 0
    for _ in range(MAX_STEPS):
        guard()
        ready, obs = [], []
        for i, g in enumerate(games):
            if g.is_over():
                continue
            seat = seeds[i] % 8
            for other in range(8):
                if other != seat and g.needs_action(other):
                    g.bot_play(other)
            if not g.needs_action(seat):
                continue
            if g.turn != turns[i]:
                consecutive[i], turns[i] = 0, g.turn
            ready.append(i)
            obs.append(read(g, seat, model.layout))
        if not ready:
            if all(g.is_over() for g in games):
                break
            continue
        if kind in ("sample", "greedy"):
            logits, values = model(*pack(obs))
            prob = F.log_softmax(logits, 1)
            actions = (torch.multinomial(prob.exp(), 1).squeeze(1) if kind == "sample"
                       else logits.argmax(1)).tolist()
        for j, i in enumerate(ready):
            g, seat = games[i], seeds[i] % 8
            mask = obs[j][2]
            if steps[i] >= MAX_STEPS:
                raise ValueError("learner action limit")
            if kind == "script":
                a = g.bot_action(seat)
            elif kind == "random":
                a = int(rng.choice(np.flatnonzero(mask)))
            else:
                a = actions[j]
            # Explicitly count an end-turn guard against repeated zero-cost actions.
            if consecutive[i] >= 40 and mask[0]:
                a = 0
                forced += 1
            elif kind == "sample" and mask.sum() > 1:
                traces[i].append((obs[j], a, prob[j,a].item(), values[j].item()))
            if not mask[a]:
                raise ValueError("illegal policy action")
            g.step(seat, a)
            steps[i] += 1
            consecutive[i] += 1
    else:
        raise RuntimeError("simulation stalled or exceeded step limit")
    if any(sorted(g.placements()) != list(range(1, 9)) for g in games):
        raise ValueError("invalid final ranking")
    places = [int(g.placements()[s % 8]) for g,s in zip(games,seeds)]
    report = dict(games=len(places), mean=round(statistics.mean(places), 4),
                  top4=sum(p <= 4 for p in places), first=places.count(1),
                  actions=sum(steps), forced_end=forced, placements=places,
                  turn_limit=sum(g.turn_limit_end for g in games),
                  truncated_combats=sum(g.truncated_combats for g in games))
    return report, traces


def ppo_step(model, optimizer, result, traces, guard):
    # Whole episodes, gamma=lambda=1. Only terminal placement contributes reward.
    rows = [(step, (4.5-place)/3.5) for place, trace in zip(result["placements"], traces, strict=True)
            for step in trace]
    obs, a, old, value = zip(*(r for r, _ in rows))
    inputs = pack(obs)
    target = torch.tensor([v for _, v in rows])
    actions, old = torch.tensor(a), torch.tensor(old)
    advantage = target-torch.tensor(value)
    advantage = (advantage-advantage.mean())/advantage.std(unbiased=False).clamp_min(1e-6)
    for _ in range(2):
        for ix in torch.randperm(len(rows)).split(128):
            guard()
            logits, values = model(*(v[ix] for v in inputs))
            logp = logits.log_softmax(1).gather(1,actions[ix,None]).squeeze(1)
            ratio = (logp-old[ix]).exp()
            surrogate = torch.minimum(ratio*advantage[ix],ratio.clamp(.8,1.2)*advantage[ix])
            loss = -surrogate.mean() + .5*F.mse_loss(values,target[ix])
            optimizer.zero_grad()
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), .5, error_if_nonfinite=True)
            optimizer.step()
    return len(rows)


def schedule(demos, updates, batch, validation, test, start=1000):
    if min(demos, updates, batch, validation, test) < 1:
        raise ValueError("empty seed partition")
    def block(n):
        nonlocal start
        first = start
        start += n
        return list(range(first, start))

    return dict(demonstrations=block(demos), rollouts=[block(batch) for _ in range(updates)],
                validation=block(validation), test=block(test))


def run(gym, dest, seeds, epochs, attention=None, build=BUILD):
    guard = IdleGuard()
    guard()
    layout = validate(gym, build)
    rules, upstream, _ = ENGINES[build]
    torch.set_num_threads(1)
    torch.manual_seed(42)
    torch.use_deterministic_algorithms(True)
    replay = replay_check(gym, 71, guard)
    print("replay OK", replay["actions"], flush=True)
    if attention is None:
        model = SeatPolicy(layout, gym.N_CARDS)
    else:
        model = EntityPolicy(layout, gym.N_CARDS, *attention)
    meta = dict(version=1, build=build, rules=rules, upstream=upstream,
                engine=gym.build_info()["source_hash"], layout=layout, vocab=gym.N_CARDS,
                mode="offline_scripted_solo", attention=attention,
                parameters=sum(p.numel() for p in model.parameters()))
    report = dict(meta=meta, seeds=seeds, replay=replay, progress=[])
    report["imitation"] = imitate(gym, model, seeds["demonstrations"], epochs, guard,
                                  .001 if attention else .003)
    print("imitation", report["imitation"], flush=True)
    snapshots = {"imitation":copy.deepcopy(model.state_dict())}
    optimizer = torch.optim.Adam(model.parameters(), lr=.00015)
    for i, step_seeds in enumerate(seeds["rollouts"]):
        result, traces = play(gym, model, step_seeds, guard, "sample")
        decisions = ppo_step(model, optimizer, result, traces, guard)
        report["progress"].append(dict(update=i+1, decisions=decisions, **result))
        print("PPO", i+1, "decisions", decisions, "mean", result["mean"], flush=True)
    snapshots["ppo"] = copy.deepcopy(model.state_dict())
    validation = {}
    for key, state in snapshots.items():
        model.load_state_dict(state)
        validation[key] = play(gym, model, seeds["validation"], guard, "greedy")[0]
    # Compare only the two fixed candidates. On a tie keep imitation.
    best = min(validation, key=lambda k: validation[k]["mean"])
    report.update(selected=best, validation=validation)
    for key, state in snapshots.items():
        with (dest/(key+".pt")).open("xb") as f:
            torch.save(dict(**meta, policy=key, weights=state), f)
    # Freeze selection before reading any held-out performance.
    report["test"] = {}
    for kind in ("script", "random", "imitation", "ppo"):
        if kind in snapshots:
            state = torch.load(dest/(kind+".pt"), weights_only=True, map_location="cpu")
            if any(state[k] != v for k, v in meta.items()):
                raise ValueError("incompatible model")
            model.load_state_dict(state["weights"])
            for key, w in model.state_dict().items():
                torch.testing.assert_close(w, snapshots[kind][key], rtol=0, atol=0)
        score = play(gym, model, seeds["test"], guard, kind if kind in ("script", "random") else "greedy")[0]
        report["test"][kind] = score
        print(kind, {k:v for k,v in score.items() if k != "placements"}, flush=True)
    report.update(reload_verified=True)
    with (dest/"report.json").open("x") as f:
        json.dump(report, f, indent=2)
    return report


if __name__ == "__main__":
    import tempfile
    import taverngym
    parser = argparse.ArgumentParser()
    parser.add_argument("--smoke", action="store_true", help="tiny end-to-end run")
    parser.add_argument("--attention", choices=("4x4", "4x8", "8x4", "8x8"))
    parser.add_argument("--historical", action="store_true", help="isolated TavernBench 36.6.3 environment")
    args = parser.parse_args()
    build = HISTORICAL if args.historical else BUILD
    attention = tuple(map(int, args.attention.split("x"))) if args.attention else None
    os.umask(0o077)
    base = Path.home()/"Library/Application Support/FirestoneUIPrototype/AITrainer/sandbox"/build
    base.mkdir(parents=True, exist_ok=True)
    dest = Path(tempfile.mkdtemp(dir=base))
    print(dest, flush=True)
    splits = schedule(2, 1, 2, 2, 2) if args.smoke else schedule(32, 4, 24, 24, 48)
    if attention and not args.smoke:
        splits = schedule(16, 4, 24, 24, 48, start=5000)
    run(taverngym, dest, splits, 1 if args.smoke else (4 if attention else 8), attention, build)
