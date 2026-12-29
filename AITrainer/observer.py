"""Offline observation from two settled, visible snapshots. No policy training."""
from collections import Counter
import json
from pathlib import Path
import sys

ZONES = ("shop", "spells", "board", "hand")
SOURCES = dict(buy="shop", spell="spells", sell="board", play="hand", move="board")
EFFECTS = dict(buy="商店随从进入手牌", spell="商店法术进入手牌", sell="场上随从减少，金币增加",
               play="手牌离手，效果待核对", move="场上随从顺序改变", freeze="商店冻结状态改变",
               refresh="商店更换随从", upgrade="酒馆等级提高一级", unknown="证据不足，需回看")


def visible(s):
    # The oracle has instance tokens. The observer gets only card identities.
    if not s:
        return None
    return dict(gold=s.get("gold"), tier=s["tier"], frozen=bool(s["frozen"]),
                **{k: [c["card"] for c in s[k]] for k in ZONES})


def infer(a, b):
    unknown = {"kind": "unknown"}
    if not a or not b or any(not c for s in (a, b) for k in ZONES for c in s[k]):
        return unknown
    if any(s.get("gold") is None for s in (a, b)):
        return unknown
    gold = b["gold"] - a["gold"]
    removed = {k:list((Counter(a[k])-Counter(b[k])).elements()) for k in ZONES}
    added = {k:list((Counter(b[k])-Counter(a[k])).elements()) for k in ZONES}
    changed = {k for k in ZONES if a[k] != b[k]}
    def choose(kind, card):
        zone = a[SOURCES[kind]]
        slot = zone.index(card)+1 if zone.count(card) == 1 and kind != "play" else None
        return dict(kind=kind, card=card, slot=slot)
    if a["tier"] != b["tier"]:
        if a["tier"] + 1 == b["tier"] and not changed and gold <= 0:
            return dict(kind="upgrade")
        return unknown
    for zone, kind in (("shop", "buy"), ("spells", "spell")):
        if (changed == {zone, "hand"} and gold <= 0 and len(removed[zone]) == 1
                and removed[zone] == added["hand"] and not removed["hand"] and not added[zone]):
            return choose(kind, removed[zone][0])
    if changed == {"board"}:
        if gold > 0 and len(removed["board"]) == 1 and not added["board"]:
            return choose("sell", removed["board"][0])
        if not gold and not added["board"] and not removed["board"]:
            old, new = a["board"], b["board"]
            slots = []
            for i, c in enumerate(old):
                rest = old[:i] + old[i+1:]
                for j in range(len(old)):
                    if rest[:j]+[c]+rest[j:] == new:
                        slots.append((i+1, j+1))
            if len(slots) == 1:
                i, j = slots[0]
                return dict(kind="move", card=old[i-1], slot=i, destination=j)
            if slots:
                return dict(kind="move", slot=None)
    if len(removed["hand"]) == 1 and not removed["shop"] and not removed["spells"]:
        return choose("play", removed["hand"][0])
    if changed <= {"shop", "spells"} and gold <= 0 and removed["shop"] and added["shop"]:
        return dict(kind="refresh")
    if not changed and not gold and a["frozen"] != b["frozen"]:
        return dict(kind="freeze")
    return unknown


def annotate(steps):
    for s in steps:
        result = infer(s["before"], s["after"]) if s["usable"] else {"kind": "unknown"}
        result.update(effect=EFFECTS[result["kind"]], intent="unknown")
        s["observation"] = result
    for first, second in zip(steps, steps[1:]):
        sale, buy = first["observation"], second["observation"]
        if (sale["kind"] != "sell" or buy["kind"] not in ("buy", "spell")
                or not second["continuous"] or first["after"] != second["before"]):
            continue
        a, b, c = first["before"], first["after"], second["after"]
        spend = b["gold"] - c["gold"]
        if a["gold"] < spend <= b["gold"]:
            # This is a retrospective hypothesis. Never passed to encode().
            sale.update(intent="inferred", reason="可能为下一次购买凑金币", next_card=buy["card"],
                        spend=spend)


def analyze(events):
    steps = []
    for i, e in enumerate(events):
        prev = events[i-1] if i else None
        same = prev and all(prev[k] == e[k] for k in ("group", "segment", "turn"))
        steps.append(dict(before=visible(e["before"]), after=visible(e.get("after")),
                          usable=e["boundary"] in ("end", "options"),
                          continuous=bool(same and prev.get("after") == e["before"])))
    annotate(steps)
    stats = Counter()
    per_kind = {}
    # Only here do we read labels, target instances, or outcome verification.
    for e, s in zip(events, steps, strict=True):
        result = e["observation"] = s["observation"]
        actual, guess = e["kind"], result["kind"]
        per_kind.setdefault(actual, Counter())[guess] += 1
        stats["total"] += 1
        stats["abstained" if guess == "unknown" else "matched" if actual == guess else "wrong"] += 1
        if result["intent"] == "inferred":
            stats["possible_funding"] += 1
        if "row" not in e:
            continue
        stats["market"] += 1
        stats["kind_correct"] += int(actual == guess)
        if actual in ("buy", "sell", "spell"):
            stats["target_total"] += 1
            zone = e["before"][SOURCES[actual]]
            slot = result.get("slot")
            if actual == guess and slot and zone[slot-1] == e["target"]:
                stats["target_correct"] += 1
    return dict(counts=stats, by_action=per_kind)


if __name__ == "__main__":
    from recruit import check_scene
    check_scene()
    folder = Path(sys.argv[1])
    report = analyze(json.loads((folder/"trace.json").read_text())["events"])
    print(json.dumps(report, ensure_ascii=False))
