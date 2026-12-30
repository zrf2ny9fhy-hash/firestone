"""Within-board ridge ranker. Only visible friendly features enter the model."""
from dataclasses import replace
from itertools import combinations
from math import log1p
from statistics import fmean

from directions import BUILD, normal

BASE = ("attack_first","health_first","shield_first","reborn_first","venom_first",
        "windfury_first","rally_first","deathrattle_first","taunt_first",
        "aura_first","cleave_first","adjacent_taunt_value","trigger_order")
FIELDS = BASE + tuple("risk_"+s for s in BASE)
AURAS = {"BG25_354","BG33_884","BG37_876","BG37_019","BG26_802","BG34_Giant_595"}
CLEAVE = {"BG26_817","BG34_Giant_680","BG31_HERO_811t10","BG34_Treasure_994",
          "BG_GVG_113","BG_LOOT_078","TB_BaconUps_151","TB_BaconUps_153"}
RIDGE = 0.02


def scenarios(start):
    return {"observed":start, "five":replace(start,mine=replace(start.mine,life=5))}


def candidates(start):
    n = len(start.mine.units)
    if not 2 <= n <= 7:
        raise ValueError("no valid swap")
    same = tuple(range(n))
    orders = [same]
    for i, j in combinations(same, 2):
        order = list(same)
        order[i], order[j] = order[j], order[i]
        orders.append(tuple(order))
    return orders


def attack_first(start):
    units = start.mine.units
    best = max(range(len(units)), key=lambda i:units[i]["attack"])
    order = list(range(len(units)))
    order[0], order[best] = order[best], order[0]
    return tuple(order)


def precedence(start,cards):
    """Combat role priors, never a claim about actual attack or death order."""
    units = start.mine.units
    relations = set()
    for i,unit in enumerate(units):
        core = normal(unit["card"])
        for j,other in enumerate(units):
            if i == j:
                continue
            target = normal(other["card"])
            data = cards[other["card"]]
            tags = data.get("mechanics", ())
            if ((core == "BGS_018" and target != core and {"BEAST","ALL"}.intersection(data.get("races",()))) or
                    (core == "BGS_071" and target in ("BG29_611","BG32_172")) or
                    (core == "BGS_078" and target in ("BGS_018","BG37_014"))):
                relations.add((i,j))
            if ((core in ("BG25_354","BG37_876") and "DEATHRATTLE" in tags) or
                    (core == "BG33_884" and "BACON_RALLY" in tags) or
                    (core == "BG37_019" and other["shield"] and target != core)):
                relations.add((j,i))
    # Conflicting roles do not determine a safe order.
    return {(i,j) for i,j in relations if (j,i) not in relations}


def preserves(order, relations):
    return all(order.index(i)<order.index(j) for i,j in relations if i<j)


def vector(start, order, cards):
    units = [start.mine.units[i] for i in order]
    n = len(units)
    if sorted(order) != list(range(len(start.mine.units))) or n < 2:
        raise ValueError("not a permutation")
    out = [0.]*len(BASE)
    for i, unit in enumerate(units):
        key = normal(unit["card"])
        tags = cards[unit["card"]].get("mechanics", ())
        front = (1-2*i/(n-1))/n
        values = (log1p(unit["attack"]),log1p(unit["health"]),unit["shield"],unit["reborn"],
                  unit["venom"] or unit["poison"],unit["windfury"],"BACON_RALLY" in tags,
                  "DEATHRATTLE" in tags,unit["taunt"],key in AURAS,key in CLEAVE)
        for j, v in enumerate(values):
            out[j] += v*front
        if unit["taunt"]:
            for adjacent in (i-1, i+1):
                if 0 <= adjacent < n:
                    u = units[adjacent]
                    out[-2] += log1p(u["attack"]+u["health"])/n
    edges = precedence(start,cards)
    out[-1] = sum(order.index(i)<order.index(j) for i,j in edges)/max(1,len(edges))
    # If the cap prevents lethal damage, keep the ordinary features.
    pressure = start.mine.life <= 15 and (start.cap == 0 or start.mine.life <= start.cap)
    return tuple(out + (out if pressure else [0.]*len(out)))


def utility(r):
    return r["wins"] + .5*r["ties"] - r["taken"]/15 - 2*r["deaths"]


def fit(groups, cards):
    """Each game weighs one, each turn and life setting equal within that game.
    Center by board so matchup difficulty cannot drive a position coefficient.
    """
    import torch
    if len(groups) < 2 or not all(groups):
        raise ValueError("need at least two distinct past games")
    matrix = torch.eye(len(FIELDS),dtype=torch.float64)*RIDGE
    target = torch.zeros(len(FIELDS),dtype=torch.float64)
    layouts = 0
    for examples in groups:
        for start, labels in examples:
            orders = candidates(start)
            if len(labels) != len(orders):
                raise ValueError("missing trial")
            x = torch.tensor([vector(start,o,cards) for o in orders], dtype=torch.float64)
            y = torch.tensor([utility(row) for row in labels], dtype=torch.float64)
            x -= x.mean(dim=0)
            y -= y.mean()
            weight = 1/(len(groups)*len(examples)*len(orders))
            matrix += weight*(x.T @ x)
            target += weight*(x.T @ y)
            layouts += len(orders)
    return dict(fields=list(FIELDS), build=BUILD, engine="2.1.7", ridge=RIDGE,
                games=len(groups), layouts=layouts, weights=torch.linalg.solve(matrix,target).tolist())


def pick(model,start,cards,protect=True):
    if model["fields"] != list(FIELDS) or model["build"] != BUILD or model["engine"] != "2.1.7":
        raise ValueError("wrong model schema")
    def score(order):
        return sum(w*v for w,v in zip(model["weights"],vector(start,order,cards),strict=True))
    orders = candidates(start)
    original = score(orders[0])
    if protect:
        edges = precedence(start,cards)
        orders = [o for o in orders if preserves(o,edges)]
    best = max(orders,key=score)
    gain = score(best)-original
    return (best,gain) if gain > 1e-9 else (orders[0],0.)


def select_rivals(start, earlier):
    """Use at most one near-turn board per earlier game, never this game's rival."""
    def strength(side):
        return log1p(sum(u["attack"]+u["health"] for u in side.units))
    base = strength(start.mine)
    rivals = []
    for game in earlier:
        near = [t for t in game.rivals if abs(t-start.turn) <= 1]
        if near:
            turn = min(near,key=lambda t:(abs(strength(game.rivals[t])-base),abs(t-start.turn),t))
            rivals.append(game.rivals[turn])
    return rivals


def approve(comparisons):
    # Multiple models and boards share games. These are safety filters,
    # not a confidence statement about the player population.
    if len(comparisons) < 2:
        return "insufficient"
    if any(b["deaths"] > a["deaths"] for a,b in comparisons):
        return "risk"
    deltas = [utility(b)-utility(a) for a,b in comparisons]
    if min(deltas) < 0 or sum(d > 0 for d in deltas) < 2:
        return "disagree"
    if fmean(deltas) < .05:
        return "small"
    return "swap"
