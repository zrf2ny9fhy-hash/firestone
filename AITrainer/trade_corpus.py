"""Generate complete lobbies, retaining only own pre-combat features."""
import argparse
import os
from pathlib import Path

from scene_guard import check_scene

TRAIN_START = 1700000
MIX_START = 1710000
MIX = (0, 20, 48, 90)
BLOCK = 256
BLOCKS = 24
# The pinned engine stores board, hand and shop starting at these offsets.
BOARD, BOARD_ID, WIDTH = 68, 19, 31
GLOBAL = (0, 3, 5, 6, 7, 8, 9, 10, 27, 28, 33, 34)


def verify(gym):
    from tavern_train import validate
    layout = validate(gym)
    if any(layout[key] != n for key, n in dict(MINION_F=WIDTH, GLOBAL_F=53, ITEM_F=40,
            N_BOARD=7, N_HAND=10, N_SHOP=8, N_POWERS=2, N_QUESTS=3, N_SECRETS=5,
            A_BUY=8, A_SELL=16, A_ACTIVATE=23, A_PLAY=46, N_POS=8).items()):
        raise ValueError("incompatible recruit observation or actions")
    return layout


def outcomes(gym, seed, guard, terms=None):
    import numpy as np
    g = gym.Game(seed=seed)
    rows = []
    # Rotate who goes last. The last action may immediately run combat, so
    # never snapshot a seat for which that boundary has already been crossed.
    seats = [(seed+i) % 8 for i in range(8)]
    players = {}
    if terms is not None:
        from trade_policy import Trader
        for i, scale in enumerate(MIX):
            players[seats[2*i]] = Trader(terms, scale)
    for _ in range(128):
        guard()
        if g.is_over():
            break
        moved = False
        for seat in seats:
            if not g.needs_action(seat):
                continue
            turn = g.turn
            if seat in players:
                for step in range(200):
                    if not g.needs_action(seat) or g.turn != turn:
                        break
                    players[seat].act(g, seat)
                else:
                    raise RuntimeError("recruit sequence stalled")
            else:
                g.bot_play(seat)
            moved = True
            if (turn < 3 or turn > 16 or g.turn != turn or g.is_over()
                    or g.needs_action(seat)):
                continue
            raw, keys = g.observe(seat)
            x = np.frombuffer(raw, dtype="<f4")
            ids = np.frombuffer(keys, dtype="<i4")[BOARD_ID:BOARD_ID+7]
            board = x[BOARD:BOARD+7*WIDTH].reshape(7, WIDTH)
            if not x[4] or x[1] or x[2]:
                continue
            if (round(x[0]*20) != turn or (board[:, 0] != (ids > 0)).any()
                    or round(x[33]*7) != (ids > 0).sum()):
                raise ValueError("inconsistent snapshot")
            rows.append((seat, turn, x[list(GLOBAL)], ids.copy(), board.copy()))
        if not moved:
            raise RuntimeError("no authorized seat ready")
    if not g.is_over() or sorted(g.placements()) != list(range(1, 9)):
        raise RuntimeError("no complete eight-seat outcome")
    if len({(p, t) for p, t, *_ in rows}) != len(rows):
        raise ValueError("duplicate seat within turn")
    if g.turn_limit_end or g.truncated_combats:
        raise ValueError("incomplete combat or lobby")
    ranks = g.placements()
    return [(seed, p, t, x, ids, b, ranks[p]) for p, t, x, ids, b in rows]


def collect(gym, dest, parent=None):
    import numpy as np
    from tavern_train import IdleGuard, BUILD, ENGINES
    verify(gym)
    guard = IdleGuard()
    terms, origin, digest = None, TRAIN_START, ""
    if parent:
        from trade_value import load_terms, fingerprint
        terms = load_terms(gym, parent).mean(0).tolist()
        origin, digest = MIX_START, fingerprint(parent)
    dest.mkdir(mode=0o700, parents=True, exist_ok=True)
    for block in range(BLOCKS):
        guard()
        path = dest / f"games-{block:02d}.npz"
        if path.exists():
            continue
        start = origin + block*BLOCK
        records = [row for seed in range(start, start+BLOCK) for row in outcomes(gym, seed, guard, terms)]
        arrays = dict(zip(("seed", "seat", "turn", "context", "ids", "board", "place"),
                          map(np.stack, zip(*records, strict=True)), strict=True))
        if len(np.unique(arrays["seed"])) != BLOCK:
            raise ValueError("lobby missing")
        tmp = path.with_suffix(".partial")
        with tmp.open("wb") as f:
            np.savez(f, **arrays, build=BUILD, signature=ENGINES[BUILD][-1], parent=digest)
        check_scene()
        tmp.replace(path)
        print(block+1, BLOCKS, len(records), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--parent", type=Path)
    args = parser.parse_args()
    os.umask(0o077)
    os.nice(14)
    check_scene()
    import taverngym
    collect(taverngym, args.folder, args.parent)
