"""Local combat starts for the positioning lab. Keep rival state out of policy inputs."""
from collections import Counter
from dataclasses import dataclass
import json
import subprocess

from directions import BUILD
from horizon_data import archive_prefix, as_game, catalog, recruit_notes
from scene_guard import check_scene


@dataclass(frozen=True)
class Side:
    units: tuple
    tier: int
    life: int


@dataclass(frozen=True)
class Start:
    turn: int
    cap: int
    tribes: tuple
    mine: Side


@dataclass(frozen=True)
class Episode:
    group: int
    start: float
    end: float | None
    boards: dict
    rivals: dict


def side(r, seat, field, cards):
    people = [p for p in r["players"] if p["id"] == seat]
    if len(people) != 1 or not 1 <= len(r[field]) <= 7:
        return None
    life, tier = people[0].get("health"), people[0].get("tier")
    if type(life) is not int or life <= 0 or type(tier) is not int or not 1 <= tier <= 7:
        return None
    units = []
    for i, raw in enumerate(r[field]):
        if raw["card"] not in cards or not 1 <= raw["tier"] <= 7 or raw["health"] <= 0 or raw["attack"] < 0:
            return None
        unit = {k: raw[k] for k in ("card","attack","health","maxHealth","tier","shield","taunt",
                "venom","windfury","reborn","golden","poison","stealth","scripts") if k in raw}
        # Keep slot identities stable across permutations without reusing raw entity IDs.
        unit["id"] = (1000 if field == "mine" else 2000) + i
        units.append(unit)
    return Side(tuple(units), tier, life)


def load(folder, root):
    check_scene()
    from phase_one import read
    from price_walkforward import development
    from recruit_catalog import verify
    batch, trace = read(folder, "batch.json"), read(folder, "trace.json")
    verify(batch, read(folder, "library.json"))
    if batch["build"] != BUILD:
        raise ValueError("incompatible patch")
    _, _, groups, reserved, _ = development(batch, trace)
    tests = [g for g in groups if g >= 0]
    if not tests:
        raise ValueError("no archived development games")
    check_scene()
    cards = catalog(root/"AITrainer"/"catalogs"/(BUILD.split(".")[-1]+".json"))
    records, skipped = archive_prefix(root, max(tests))
    games = [as_game(i, g, cards) for i,g in records]
    # Confirm chronological group-to-archive alignment. Discard action annotations.
    recruit_notes([e for e in trace["events"] if e["group"] in tests],
                  [g for g in games if g.group in tests], cards)
    counts = Counter()
    episodes = []
    for (i, raw), game in zip(records, games, strict=True):
        boards, rivals = {}, {}
        for r in raw["rounds"]:
            turn = r["id"]
            rival = side(r, r["rival"], "theirs", cards) if r["rival"] != raw["me"] else None
            if rival:
                rivals[turn] = rival
            own = side(r, raw["me"], "mine", cards)
            if not own or len(own.units) < 2:
                counts["no_swap"] += 1
                continue
            if type(r.get("cap")) is not int or not 0 <= r["cap"] <= 100:
                counts["missing_cap"] += 1
                continue
            boards[turn] = Start(turn, r["cap"], tuple(raw["tribes"]), own)
            if not rival:
                counts["missing_rival"] += 1
        episodes.append(Episode(i, game.start, game.end, boards, rivals))
    return episodes, tests, cards, dict(skipped=skipped, coverage=dict(counts), reserved=reserved)


def battle(start, rival, orders):
    return dict(mine=start.mine.units, theirs=rival.units, tier=start.mine.tier, rivalTier=rival.tier,
                life=start.mine.life, rivalLife=rival.life, cap=start.cap, turn=start.turn,
                tribes=start.tribes, layouts=orders)


def check_stats(result, budget, cap, life):
    if (set(result) != {"wins","ties","losses","taken","deaths"} or
            not all(type(n) is int and n >= 0 for n in result.values()) or
            result["wins"]+result["ties"]+result["losses"] != budget or
            result["deaths"] > result["losses"] or result["taken"] < life*result["deaths"] or
            (cap and result["taken"] > cap*result["losses"]) or
            (cap and cap < life and result["deaths"])):
        raise ValueError("invalid simulator output or damage cap")
    return {k:v/budget for k,v in result.items()}


class Simulator:
    def __init__(self, executable):
        self.executable = executable
        self.counts = Counter()

    def __call__(self, jobs, budget, stage):
        if not jobs:
            return []
        check_scene()
        data = json.dumps(dict(build=BUILD, budget=budget, fixtures=jobs), allow_nan=False)
        raw = subprocess.run([self.executable], input=data.encode(), stdout=subprocess.PIPE, check=True)
        check_scene()
        batches = []
        for job, batch in zip(jobs, json.loads(raw.stdout), strict=True):
            if len(batch) != len(job["layouts"]):
                raise ValueError("incomplete layout comparison")
            batches.append([check_stats(v, budget, job["cap"], job["life"]) for v in batch])
            self.counts[stage] += budget*len(batch)
        return batches
