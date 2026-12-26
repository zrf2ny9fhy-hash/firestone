#!/usr/bin/env python3
"""Build a private, offline snapshot from first-party Firestone match evidence."""
import json
import os
import sqlite3
import tempfile
from collections import Counter, defaultdict
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path.home() / "Library/Application Support/FirestoneUIPrototype"
OUTPUT = ROOT.parent / "Firestone Personal Statistics"
SWIFT_EPOCH = 978307200


def day(timestamp):
    return datetime.fromtimestamp(timestamp + SWIFT_EPOCH, timezone.utc).date().isoformat()


def read_db(file):
    db = sqlite3.connect(file.resolve().as_uri() + "?mode=ro", uri=True)
    db.execute("PRAGMA query_only=ON")
    db.execute("BEGIN")
    return closing(db)


def constructed(root, counts):
    path = root / "tracker_stats.sqlite"
    if not path.exists():
        return
    with read_db(path) as db:
        if not db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='constructed_games'").fetchone():
            return
        openings = db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='live_openings'").fetchone()
        decks = {}
        for key, raw, mode, rank, deck, won in db.execute("""
                SELECT c.game_key,c.payload,m.mode,m.rank,m.deck_id,m.won
                FROM constructed_games c JOIN match_results m ON m.id=c.result_id
                ORDER BY m.id"""):
            game = json.loads(raw)
            if type(game.get("won")) is not bool or game["won"] != won:
                continue
            group = decks.setdefault(deck, f"套牌 {len(decks)+1}")
            scope = ("构筑", day(game["started"]), game["type"] + "/" + mode, "", rank,
                     game["deck"]["heroClass"], group)
            counts[scope, "", "胜率"].update([won])
            if not openings:
                continue
            for card, kept in db.execute("""SELECT card,kept FROM live_openings
                    WHERE game_key=? AND deck=? AND won=?""", (key, deck, won)):
                if card and kept in (0, 1):
                    counts[scope, card, "留牌率"].update([kept])
                    counts[scope, card, "留牌后胜率" if kept else "换牌后胜率"].update([won])


def battlegrounds(root, counts):
    path = root / "battlegrounds.sqlite"
    if not path.exists():
        return
    with read_db(path) as db:
        games = [json.loads(row[0]) for row in db.execute("SELECT snapshot FROM bg_games WHERE ended=1")]
    merged = {part for g in games for part in g.get("segments", []) if part != g["id"]}
    for g in games:
        if not g.get("ended") or g["id"] in merged:
            continue
        place, hero = g.get("placement"), g.get("hero", "")
        duos = "DUO" in g["mode"]
        placed = type(place) is int and 1 <= place <= (4 if duos else 8)
        if not placed and not g.get("conceded"):
            continue
        rating = g.get("before")
        rank = "" if rating is None else f"{rating // 1000 * 1000}–{rating // 1000 * 1000 + 999} 分"
        scope = ("战棋", day(g["start"]), g["mode"], "", rank, "", "")
        counts[scope, "", "名次记录率"].update([int(placed)])
        offers = set(g.get("offers", [])) - {""}
        if hero in offers and len(offers) >= 2:
            for candidate in offers:
                counts[scope, candidate, "选将率"].update([int(candidate == hero)])
        if placed:
            counts[scope, hero, "前二率" if duos else "前四率"].update([int(place <= (2 if duos else 4))])
            counts[scope, hero, "第一率"].update([int(place == 1)])


def arena(root, counts):
    path = root / "arena-runs.json"
    if not path.exists():
        return
    seen_runs, seen_games = set(), set()
    for run in json.loads(path.read_bytes())["runs"]:
        if not run.get("id") or run["id"] in seen_runs:
            continue
        seen_runs.add(run["id"])
        scope = ("竞技场", day(run["created"]), run["mode"], run.get("patch") or "",
                 "", run["heroClass"], run["season"])
        wins = 0
        for game in run["games"]:
            if not game.get("key") or game["key"] in seen_games or type(game.get("won")) is not bool:
                continue
            seen_games.add(game["key"])
            won = int(game["won"])
            wins += won
            counts[scope, "", "胜率"].update([won])
            deck = game.get("deck") or []
            complete = len(deck) == 30 and all(deck)
            counts[scope, "", "牌表完整率"].update([int(complete)])
            if complete:
                for card in set(deck):
                    counts[scope, card, "携带胜率"].update([won])
                for card in set(deck).intersection(game.get("draws") or []):
                    counts[scope, card, "抽到胜率"].update([won])
        for pick in run.get("picks", []):
            offered, selected = pick["offered"], pick["selected"]
            if len(offered) != 3 or not all(offered) or selected not in offered:
                continue
            for card in set(offered):
                counts[scope, card, "选取率"].update([int(card == selected)])
                if run["mode"] == "Underground" and wins >= 6:
                    counts[scope, card, "六胜档选取率"].update([int(card == selected)])


def rebuild(root=ROOT, output=OUTPUT):
    counts = defaultdict(Counter)
    for collect in (constructed, battlegrounds, arena):
        collect(root, counts)
    if not counts:
        raise ValueError("没有可用的个人记录，保留上次结果")
    output.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as temp:
        path = Path(temp) / "personal.sqlite"
        with closing(sqlite3.connect(path)) as db, db:
            db.execute("CREATE TABLE metadata(source TEXT, refreshed_utc TEXT)")
            db.execute("INSERT INTO metadata VALUES (?,?)", ("本机个人记录", datetime.now(timezone.utc).isoformat()))
            db.execute("""CREATE TABLE metrics(
                category TEXT, day_utc TEXT, mode TEXT, patch TEXT, rank_band TEXT,
                hero_class TEXT, deck_or_season TEXT, item TEXT, metric TEXT,
                successes INTEGER, samples INTEGER CHECK(samples>0 AND successes BETWEEN 0 AND samples),
                PRIMARY KEY(category,day_utc,mode,patch,rank_band,hero_class,deck_or_season,item,metric)
                ) WITHOUT ROWID""")
            db.executemany("INSERT INTO metrics VALUES (?,?,?,?,?,?,?,?,?,?,?)",
                           [(*scope, item, metric, n[1], sum(n.values()))
                            for (scope, item, metric), n in counts.items()])
            db.execute("""CREATE VIEW opening_impact AS
                SELECT category,mode,patch,rank_band,hero_class,deck_or_season,item,
                       SUM(CASE WHEN metric='留牌后胜率' THEN samples ELSE 0 END) AS kept,
                       SUM(CASE WHEN metric='换牌后胜率' THEN samples ELSE 0 END) AS replaced,
                       100.0*SUM(CASE WHEN metric='留牌后胜率' THEN successes END)/
                       SUM(CASE WHEN metric='留牌后胜率' THEN samples END) -
                       100.0*SUM(CASE WHEN metric='换牌后胜率' THEN successes END)/
                       SUM(CASE WHEN metric='换牌后胜率' THEN samples END) AS impact_pp
                FROM metrics WHERE metric IN ('留牌后胜率','换牌后胜率') GROUP BY 1,2,3,4,5,6,7""")
        path.chmod(0o600)
        target = output / path.name
        os.replace(path, target)
    return target


def report(path):
    resources = Path(__file__).resolve().parents[1] / "Sources/FirestoneUIPrototype/Resources"
    if not resources.exists():
        resources = Path(__file__).resolve().parent / "FirestoneUIPrototype_FirestoneUIPrototype.bundle/Resources"
    catalog = resources / "OfficialAllCardsZhCN.json"
    names = {c["id"]: c.get("name") for c in json.loads(catalog.read_bytes())} if catalog.exists() else {}

    labels = {
        "GT_RANKED/Standard":"标准天梯", "GT_RANKED/Wild":"狂野天梯",
        "GT_BATTLEGROUNDS":"酒馆战棋（单人）", "GT_BATTLEGROUNDS_DUO":"酒馆战棋（双人）",
        "Underground":"地下竞技场", "Arena":"普通竞技场", "Unknown":"未知",
        "Demon Hunter":"恶魔猎手", "Death Knight":"死亡骑士", "Warrior":"战士",
        "Shaman":"萨满祭司", "Rogue":"潜行者", "Hunter":"猎人", "Paladin":"圣骑士",
        "Mage":"法师", "Druid":"德鲁伊", "Warlock":"术士", "Priest":"牧师",
    }

    def label(value):
        value = labels.get(value, value)
        for rank, translation in (("Bronze","青铜"), ("Silver","白银"), ("Gold","黄金"),
                                  ("Platinum","白金"), ("Diamond","钻石"), ("Legend","传说")):
            if value and (value == rank or value.startswith(rank+" ")):
                value = translation + value[len(rank):]
                break
        return str(value or "未知").replace("|", "／").replace("\n", " ")

    def rate(n, total):
        return f"{n}/{total}（{100*n/total:.1f}%）" if total else "—"

    with read_db(path) as db:
        stamp = db.execute("SELECT refreshed_utc FROM metadata").fetchone()[0]
        start, end = db.execute("SELECT min(day_utc),max(day_utc) FROM metrics").fetchone()
        lines = ["# Firestone 个人统计", "",
                 f"仅本机 · {start} 至 {end}（UTC） · 生成时间 {datetime.fromisoformat(stamp).astimezone():%Y-%m-%d %H:%M %Z}",
                 "", "统计覆盖本机可用历史。补丁未知的记录不会标成当前版本。下表是个人样本，不能代表社区表现。", "",
                 "| 模式 | 统计项 | 次数 / 样本量 |", "| --- | --- | ---: |"]
        for category, mode, metric, n, total in db.execute("""
                SELECT category, mode, metric, SUM(successes), SUM(samples) FROM metrics
                WHERE metric IN ('胜率','留牌率','名次记录率','前四率','前二率','第一率','牌表完整率','选取率')
                GROUP BY 1,2,3 ORDER BY 1,2,3"""):
            if metric == "选取率":
                lines.append(f"| {category} · {label(mode)} | 有效选牌与候选项 | {n} 次选牌，共 {total} 个候选项 |")
            else:
                lines.append(f"| {category} · {label(mode)} | {metric} | {rate(n,total)} |")
        decks = db.execute("""
                SELECT mode,hero_class,deck_or_season,rank_band,SUM(successes),SUM(samples)
                FROM metrics WHERE category='构筑' AND metric='胜率'
                GROUP BY 1,2,3,4 ORDER BY 1,2,3,4""").fetchall()
        if decks:
            lines += ["", "## 构筑套牌", "", "编号仅用于这份报告。同一套牌改牌前后的记录可能合并。", "",
                      "| 模式 | 职业 | 套牌 | 分段 | 胜场 / 场次 |", "| --- | --- | --- | --- | ---: |"]
            for mode, hero, deck, rank, won, total in decks:
                lines.append(f"| {label(mode)} | {label(hero)} | {label(deck)} | {label(rank)} | {rate(won,total)} |")
        if not db.execute("SELECT 1 FROM opening_impact LIMIT 1").fetchone():
            lines.extend(["", "## 构筑起手牌", "", "暂无起手记录。"])
        else:
            lines += ["", "## 构筑起手牌", "",
                      "同一套牌和分段内，影响等于留牌后的胜率减去换牌后的胜率。缺少任意一组时显示横线。小样本差异不能作为留牌建议。",
                      "", "| 模式 · 职业 · 套牌 | 分段 | 卡牌 | 留牌次数 / 起手次数 | 影响（百分点） |",
                      "| --- | --- | --- | ---: | ---: |"]
        for mode, hero, deck, rank, item, kept, replaced, impact in db.execute("""
                SELECT mode, hero_class, deck_or_season, rank_band, item, kept, replaced, impact_pp
                FROM opening_impact ORDER BY mode,hero_class,deck_or_season,rank_band,kept+replaced DESC,item"""):
            delta = "—" if impact is None else f"{impact:+.1f}"
            lines.append(f"| {label(mode)} · {label(hero)} · {label(deck)} | {label(rank)} | "
                         f"{label(names.get(item) or item)} | {rate(kept,kept+replaced)} | {delta} |")
        for category, metrics, description in [
                ("战棋", ["选将率","前四率","前二率","第一率"],
                 "已合并的重连片段不重复计数。无名次的投降只参与有依据的选将统计。单人计算前四率，双人计算前二率。"),
                ("竞技场", ["选取率","六胜档选取率","携带胜率","抽到胜率"],
                 "按轮次开始日归组。每场仅统计完整 30 张牌表中的卡牌，相同卡牌 ID 每场最多计一次。六胜档只统计已达六胜的地下竞技场轮次。")]:
            lines += ["", f"## {category}", "", description, "",
                      "| 模式 · 分组 | 英雄或卡牌 | " + " | ".join(metrics) + " |",
                      "| --- | --- |" + " ---: |" * len(metrics)]
            groups = {}
            for mode, rank, hero, season, patch, item, metric, n, total in db.execute("""
                    SELECT mode,rank_band,hero_class,deck_or_season,patch,item,metric,SUM(successes),SUM(samples)
                    FROM metrics WHERE category=? AND item<>'' GROUP BY 1,2,3,4,5,6,7 ORDER BY 1,2,3,4,5,6""", (category,)):
                group = (mode, rank or "分段未知") if category == "战棋" else (mode, hero, season, patch or "补丁未知")
                groups.setdefault((group, item), {})[metric] = rate(n, total)
            if not groups:
                lines.append("| 暂无记录 | — |" + " — |" * len(metrics))
            for (group, item), values in groups.items():
                lines.append("| " + " · ".join(map(label, group)) + " | " + label(names.get(item) or item)
                             + " | " + " | ".join(values.get(m, "—") for m in metrics) + " |")
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    snapshot = rebuild()
    target = snapshot.with_name("个人统计.md")
    with tempfile.TemporaryDirectory(dir=snapshot.parent) as temp:
        draft = Path(temp) / target.name
        draft.write_text(report(snapshot), encoding="utf-8")
        draft.chmod(0o600)
        os.replace(draft, target)
    print(target)
