"""Offline same-build opponent boards. No player IDs, future rounds or outcomes."""
from collections import defaultdict
import hashlib
import json
import math
import os
from pathlib import Path
import sqlite3
import statistics
import sys

from recruit import check_scene
from recruit_catalog import CATALOGS

MODE = "GT_BATTLEGROUNDS"
FIELDS = ("card", "attack", "health", "tier", "shield", "taunt", "reborn", "venom",
          "poison", "windfury", "golden", "stealth")


def eligible(games, build, excluded):
    if build not in CATALOGS:
        raise ValueError("unknown build")
    merged = {s for g in games for s in (g.get("segments") or []) if s != g["id"]}
    seen = set()
    for g in sorted(games, key=lambda a: (a["start"], a["id"])):
        key = g["id"]
        if (key in seen or key in merged or not g["ended"] or g["mode"] != MODE
                or not key.startswith("Hearthstone_") or g["me"] <= 0
                or g.get("clientBuild") not in (build, "客户端 "+build)
                or hashlib.sha256(("bg:"+key).encode()).hexdigest() in excluded):
            continue
        seen.add(key)
        rounds = {}
        for turn, r in sorted({r["id"]:r for r in g["rounds"]}.items()):
            units = r["theirs"]
            if (not 1 <= turn <= 100 or r["rival"] in (g["me"], 0)
                    or not 1 <= len(units) <= 7 or not all(
                        u["card"] and 0 <= u["attack"] <= 1000000 and 1 <= u["health"] <= 1000000
                        for u in units)):
                continue
            rounds[turn] = [{k: u[k] for k in FIELDS if k in u} for u in units]
        if rounds:
            yield g["start"], g["start"]+max(0, g["duration"]), rounds


def crps(values, actual):
    """Empirical continuous ranked probability score, lower is better."""
    xs = sorted(values)
    n = len(xs)
    return (sum(abs(x-actual) for x in xs)/n
            - sum((2*i+1-n)*x for i, x in enumerate(xs))/(n*n))


def strength(board):
    return math.log1p(sum(u["attack"]+u["health"] for u in board))


def experiment(games, build, excluded):
    history = list(eligible(games, build, excluded))
    if len(history) < 3:
        raise ValueError("need at least three complete games")
    start, _, test = history[-1]
    train = [r for _, end, r in history[:-1] if end < start]
    if len(train) < 2:
        raise ValueError("overlapping games")
    library = defaultdict(list)
    for rounds in train:
        for turn, board in rounds.items():
            library[turn].append(board)
    # Compare the same holdout turns against a three-turn window and
    # turn-specific pools. The held-out game's boards never enter the library.
    scores = defaultdict(list)
    for turn, board in test.items():
        exact = library.get(turn, [])
        if len(exact) < 2:
            continue
        nearby = [b for t in range(turn-1, turn+2) for b in library.get(t, [])]
        for name, pool in [("nearby", nearby), ("exact", exact)]:
            scores[name].append(crps([strength(b) for b in pool], strength(board)))
    report = dict(build=build, mode=MODE, training_games=len(train),
                  boards=sum(map(len,library.values())), heldout_turns=len(test),
                  compared=len(scores.get("exact", [])),
                  crps={k:round(statistics.mean(v), 5) for k,v in scores.items()})
    return dict(build=build, mode=MODE, by_turn=dict(library)), report


if __name__ == "__main__":
    os.umask(0o077)
    check_scene()
    root = Path.home()/"Library/Application Support/FirestoneUIPrototype"
    excluded = root/"restored-ids.json"
    with sqlite3.connect((root/"battlegrounds.sqlite").as_uri()+"?mode=ro", uri=True) as db:
        records = [json.loads(r[0]) for r in db.execute("SELECT snapshot FROM bg_games")]
    bank, report = experiment(records, sys.argv[1], set(json.loads(excluded.read_text())) if excluded.exists() else set())
    check_scene()
    out = root/"AITrainer"/("opponents-"+sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    import tempfile
    dest = Path(tempfile.mkdtemp(dir=out))
    for name, data in (("boards", bank), ("metrics", report)):
        (dest/(name+".json")).write_text(json.dumps(data))
    print(dest)
    print(json.dumps(report))
