"""Read-only, build-pinned Battlegrounds combat starts and review-only recruit notes."""
from collections import Counter, defaultdict
from contextlib import closing
from dataclasses import dataclass
import hashlib
import json
import sqlite3

from directions import BUILD, IDEAS, normal
from recruit_catalog import CATALOGS


@dataclass(frozen=True)
class Board:
    turn: int
    tier: int
    life: int
    cards: tuple
    stats: tuple
    shields: int

    @property
    def strength(self):
        return sum(self.stats)


@dataclass(frozen=True)
class Game:
    group: int
    start: float
    end: float | None
    turns: dict


def catalog(path):
    raw = path.read_bytes()
    if hashlib.sha256(raw).hexdigest() != CATALOGS[BUILD]:
        raise ValueError("wrong full card catalog")
    return {c["id"]: {k:c[k] for k in ("name", "mechanics", "races") if k in c}
            for c in json.loads(raw) if c.get("type") == "MINION"}


def board(r, me, cards):
    seats = [p for p in r["players"] if p["id"] == me]
    if len(seats) != 1:
        return None
    life, tier = seats[0].get("health"), seats[0].get("tier")
    units = r["mine"]
    if (type(life) is not int or life <= 0 or type(tier) is not int or not 1 <= tier <= 7
            or len(units) > 7 or any(u["card"] not in cards for u in units)):
        return None
    if any(type(u.get(k)) is not int or u[k] < int(k == "health")
           for u in units for k in ("attack", "health")):
        return None
    return Board(r["id"], tier, life, tuple(u["card"] for u in units),
                 tuple(u["attack"]+u["health"] for u in units),
                 sum(u.get("shield") is True for u in units))


def archive_prefix(root, last):
    # Limit the query before decoding. A newly finished game cannot move the
    # reserved boundary in an older training export.
    if type(last) is not int or last < 0:
        raise ValueError("invalid development boundary")
    url = (root/"battlegrounds.sqlite").resolve().as_uri()+"?mode=ro"
    restored = root/"restored-ids.json"
    excluded = set(json.loads(restored.read_text())) if restored.exists() else set()
    sql = """
        SELECT snapshot FROM bg_games
        WHERE json_extract(CAST(snapshot AS TEXT),'$.mode') = 'GT_BATTLEGROUNDS'
          AND json_extract(CAST(snapshot AS TEXT),'$.clientBuild') IN (?,?)
        ORDER BY json_extract(CAST(snapshot AS TEXT),'$.start') LIMIT ?
    """
    with closing(sqlite3.connect(url, uri=True, timeout=1)) as db:
        records = [json.loads(x) for x, in db.execute(sql, (BUILD, "客户端 "+BUILD, last+1))]
    if (len(records) != last+1 or len({g["start"] for g in records}) != len(records)
            or len({g["id"] for g in records}) != len(records)):
        raise ValueError("archive order cannot be verified")
    parts = {s for g in records for s in g.get("segments", []) if s != g["id"]}
    result, skipped = [], Counter()
    for i, g in enumerate(records):
        if hashlib.sha256(("bg:"+g["id"]).encode()).hexdigest() in excluded:
            skipped["restored"] += 1
            continue
        if g["id"] in parts or g.get("reconnectRound") is not None or len(g.get("segments", [])) > 1:
            skipped["reconnect"] += 1
            continue
        result.append((i, g))
    return result, dict(skipped)


def as_game(i, g, cards):
    turns = {}
    for r in g["rounds"]:
        turn = r["id"]
        if type(turn) is not int or turn < 1 or turn in turns:
            raise ValueError("ambiguous combat number")
        turns[turn] = board(r, g["me"], cards)
    end = g["start"]+g["duration"] if g["ended"] and g["duration"] > 0 else None
    return Game(i, g["start"], end, {t:b for t,b in turns.items() if b})


def archives(root, last, cards):
    records, skipped = archive_prefix(root, last)
    return [as_game(i, g, cards) for i, g in records], skipped


def recruit_notes(events, games, cards):
    """Link to an archived formation before displaying any gold or purchase.
    Never transfer an entity identity from one combat board to another.
    """
    history = defaultdict(list)
    for e in events:
        history[e["group"],e["turn"]].append(e)
    notes = {}
    for game in games:
        previous = {}
        for turn, start in sorted(game.turns.items()):
            series = history[game.group, turn]
            if not series:
                continue
            final = series[-1]
            after = final.get("after") or {}
            segments = {e["segment"] for e in series}
            if (len(segments) != 1 or final["boundary"] not in ("end", "options") or
                    tuple(c["card"] for c in after.get("board", ())) != start.cards):
                continue
            segment = final["segment"]
            actions = [e for e in series if "row" in e]
            offers = dict.fromkeys(normal(c["card"]) for e in actions if "buy" in e["allowed"]
                                   for c in e["before"]["shop"] if normal(c["card"]) in IDEAS)
            held, moves = {}, []
            for e in series:
                if e["status"] != "confirmed" or e["kind"] not in ("buy","play","sell"):
                    continue
                kind = e["kind"]
                unit = e.get("source" if kind == "play" else "target")
                if not unit or normal(unit["card"]) not in IDEAS:
                    continue
                origin = None
                token = unit["token"]
                if kind == "buy":
                    if "row" not in e:
                        continue
                    held[token] = unit
                elif kind == "play":
                    if held.get(token) == unit:
                        origin = turn
                    elif (previous.get((turn-1,segment,token)) == unit
                          and unit in series[0]["before"]["hand"]):
                        origin = turn-1
                moves.append(dict(kind=kind, name=cards[unit["card"]]["name"],
                                  inHand=kind=="buy" and unit in after["hand"],
                                  before=e["before"].get("gold"), after=e["after"].get("gold"),
                                  origin=origin))
            previous = {(turn,segment,k):u for k,u in held.items() if u in after["hand"]}
            notes[game.group,turn] = dict(
                first=actions[0]["before"].get("gold") if actions else None,
                last=after.get("gold"), moves=moves,
                offers=[cards[k]["name"] for k in offers])
        if not any(k[0] == game.group and n["first"] is not None for k,n in notes.items()):
            raise ValueError("no matching recruitment record for this archive")
    return notes
