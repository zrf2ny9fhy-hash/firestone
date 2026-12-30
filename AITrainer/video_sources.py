"""Prepare and validate private game-level provenance for offline imitation."""
import argparse
import json
import os
import re
from pathlib import Path

from dataset import read_rows

ID = re.compile(r"[A-Za-z0-9_-]{1,48}")
BUILD = re.compile(r"[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{4,10}")
KINDS = ("personal", "stream", "tournament")
ROOM = re.compile(r"S(?:0[1-9]|1[0-3])|E01")


def room_hints(rows):
    """A directory code is evidence of a room, not permission or a player identity."""
    hints = {}
    for row in rows:
        if "sourceCode" not in row:
            continue
        code = row["sourceCode"]
        if not isinstance(code, str) or not ROOM.fullmatch(code):
            raise ValueError("无法识别客户端房间来源编号")
        if hints.setdefault(row["game"], code) != code:
            raise ValueError("同一局出现多个房间来源，请只保留一个视角")
    return hints


def prepare(manifest, output):
    """No permission or gameplay assumptions can be made from an export."""
    rows = read_rows(manifest, "video", training=False)
    hints = room_hints(rows)
    records = {}
    for row in rows:
        game, build = row["game"], row.get("build")
        if not ID.fullmatch(game) or not isinstance(build, str) or not BUILD.fullmatch(build):
            raise ValueError("需要匿名局号和完整游戏构建号")
        if row.get("reviewed") is not True or game.lower() == row["frames"][0][10:46].lower():
            raise ValueError("请先完成对局编号和样本审核")
        if game in records and records[game]["build"] != build:
            raise ValueError("同局出现多个游戏版本")
        code = hints.get(game, "")
        kind = ("stream" if code.startswith("S") else "tournament") if code else ""
        records[game] = dict(game=game, build=build, kind=kind, permission="pending",
                             mode="", scope="", perspective="", continuous=False, match="", origin=code,
                             sourceCode=code, player=code if kind == "stream" else "")
    with output.open("x", encoding="utf8") as dest:
        json.dump(list(records.values()), dest, indent=2, ensure_ascii=False)
        dest.write("\n")
    return len(records)


def _unique(pairs):
    record = {}
    for key, value in pairs:
        if key in record:
            raise ValueError("来源清单含重复字段")
        record[key] = value
    return record


def partition_sources(path, build, holdout, *, hints=None):
    """A match has one viewpoint. Never split a broadcast/event across roles."""
    if path.is_symlink() or not path.is_file():
        raise ValueError("需要本机来源清单")
    records = json.loads(path.read_text(encoding="utf8"), object_pairs_hook=_unique)
    if not isinstance(records, list) or not records:
        raise ValueError("来源清单应为非空数组")
    kinds, matches, origins, challenges, games = {}, set(), {}, set(), set()
    rooms, players = {}, {}
    # Older manifests have only an origin. A mixed run needs explicit player
    # groups for event footage so a participant cannot leak via a second channel.
    grouped = bool(hints) or any(isinstance(r, dict) and (r.get("sourceCode") or r.get("player"))
                                 for r in records)
    for i, row in enumerate(records, 1):
        where = f"来源清单第 {i} 项"
        if not isinstance(row, dict) or not all(isinstance(row.get(k), str) and ID.fullmatch(row[k])
                                               for k in ("game", "match", "origin")):
            raise ValueError(where + "需要匿名局号、同桌编号和来源分组")
        game, match, origin = (row[k].lower() for k in ("game", "match", "origin"))
        if game in games or match in matches:
            raise ValueError(where + "重复收录同一对局，请只保留一个视角")
        games.add(game)
        matches.add(match)
        kind = row.get("kind")
        if kind == "firestone":
            raise ValueError("原版 Firestone 仅有汇总展示授权，不能用于跟练或评测")
        if kind not in KINDS or row.get("build") != build or row.get("mode") != "bg-solo":
            raise ValueError(where + "仅接受指定构建号的单人战棋和已支持的来源")
        if row.get("perspective") != "player" or row.get("continuous") is not True:
            raise ValueError(where + "请确认连续的本人视角，无转播切换或额外信息")
        if row.get("scope") not in ("full", "highlight"):
            raise ValueError(where + "需注明完整对局或精选片段")
        key = row["game"]
        code = row.get("sourceCode", "")
        if not isinstance(code, str) or (code and not ROOM.fullmatch(code)):
            raise ValueError(where + "房间来源编号无效")
        if hints is not None and code != hints.get(key, ""):
            raise ValueError(where + "房间编号与客户端记录不一致，请重新生成来源表")
        if code and kind != ("stream" if code.startswith("S") else "tournament"):
            raise ValueError(where + "房间与来源类型不一致")
        player = row.get("player", "")
        if not isinstance(player, str) or (player and not ID.fullmatch(player)):
            raise ValueError(where + "选手分组无效")
        if grouped and kind in ("stream", "tournament") and not player:
            raise ValueError(where + "需核对本人视角并填写匿名选手分组")
        role = "held" if key in holdout else "learn"
        if row["scope"] == "highlight":
            if role == "held":
                raise ValueError(where + "精选片段须与普通留出局分开")
            challenges.add(key)
            role = "challenge"
        if row.get("permission") != "train" and not (role != "learn" and row.get("permission") == "evaluate"):
            raise ValueError(where + "当前用途未获授权")
        if origins.setdefault(origin, role) != role:
            raise ValueError(where + "同一来源分组不能跨学习、留出或精选挑战集")
        if code and rooms.setdefault(code, role) != role:
            raise ValueError(where + "同一房间不能跨学习、留出或精选挑战集")
        if player and players.setdefault(player.lower(), role) != role:
            raise ValueError(where + "同一选手不能跨学习、留出或精选挑战集")
        kinds[key] = kind
    if not holdout or not holdout <= set(kinds) or not (kinds.keys() - holdout - challenges):
        raise ValueError("至少需要一局学习和一局完整留出")
    return kinds, challenges


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="从客户端清单生成待确认来源表，不读取图像内容或联网")
    parser.add_argument("manifest", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    os.umask(0o077)
    try:
        count = prepare(args.manifest, args.output)
        print(f"已生成 {count} 局来源模板，全部待确认。")
    except (ValueError, OSError) as err:
        parser.error(str(err))
