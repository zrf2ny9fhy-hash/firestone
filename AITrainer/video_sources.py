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


def prepare(manifest, output):
    """No permission or gameplay assumptions can be made from an export."""
    rows = read_rows(manifest, "video", training=False)
    records = {}
    for row in rows:
        game, build = row["game"], row.get("build")
        if not ID.fullmatch(game) or not isinstance(build, str) or not BUILD.fullmatch(build):
            raise ValueError("需要匿名局号和完整游戏构建号")
        if row.get("reviewed") is not True or game.lower() == row["frames"][0][10:46].lower():
            raise ValueError("请先完成对局编号和样本审核")
        if game in records and records[game]["build"] != build:
            raise ValueError("同局出现多个游戏版本")
        records[game] = dict(game=game, build=build, kind="", permission="pending",
                             mode="", scope="", perspective="", continuous=False, match="", origin="")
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


def partition_sources(path, build, holdout):
    """A match has one viewpoint. Never split a broadcast/event across roles."""
    if path.is_symlink() or not path.is_file():
        raise ValueError("需要本机来源清单")
    records = json.loads(path.read_text(encoding="utf8"), object_pairs_hook=_unique)
    if not isinstance(records, list) or not records:
        raise ValueError("来源清单应为非空数组")
    kinds, matches, origins, challenges, games = {}, set(), {}, set(), set()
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
