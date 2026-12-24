"""输入检查与分组切分。视频标签必须由看过原始对局的人确认。"""
import json
import math
import random
import re
from collections import Counter, defaultdict

import numpy as np
import torch
from PIL import Image
from torch.utils.data import Dataset

from models import ACTIONS, FLAGS, FRAMES

FRAME = re.compile(r"firestone-([A-Fa-f0-9-]{36})-(\d{2})\.jpg")


def prepare(folder, output):
    # 每批独立滑窗，不把相邻批次、未来画面或参考帧放进输入。
    groups = defaultdict(dict)
    for path in folder.glob("firestone-*.jpg"):
        match = FRAME.fullmatch(path.name)
        if match:
            groups[match[1]][int(match[2])] = path.name
    rows = []
    for batch, frames in sorted(groups.items()):
        for end in sorted(frames):
            indices = range(end - FRAMES + 1, end + 1)
            if all(i in frames for i in indices):
                rows.append(dict(version=1, game=batch, frames=[frames[i] for i in indices],
                                 action=None, reviewed=False))
    if not rows:
        raise ValueError("没有连续三帧，请选择直播学习中心生成的图片目录")
    with output.open("x", encoding="utf8") as out:
        for row in rows:
            print(json.dumps(row, ensure_ascii=False), file=out)
    return len(rows)


def check_combat(row, training):
    for key in ("heroes", "health", "tiers"):
        if not isinstance(row[key], list) or len(row[key]) != 2:
            raise ValueError("缺少双方英雄信息")
    if not all(isinstance(h, str) for h in row["heroes"]):
        raise ValueError("英雄 ID 无效")
    numeric = [row["turn"], row["cap"], *row["health"], *row["tiers"]]
    if any(type(n) is not int or abs(n) > 10**9 for n in numeric) or row["turn"] < 1:
        raise ValueError("回合或英雄数值无效")
    for side in ("mine", "theirs"):
        if not isinstance(row[side], list) or not 1 <= len(row[side]) <= 7:
            raise ValueError("战斗要求双方各有一到七个随从")
        for u in row[side]:
            if not isinstance(u["card"], str) or not u["card"]:
                raise ValueError("卡牌 ID 缺失")
            if any(type(u[k]) is not int or not 0 <= u[k] <= 2**63-1
                   for k in ("attack", "health", "tier")):
                raise ValueError("随从数值无效")
            if any(type(u.get(k, False)) is not bool for k in FLAGS):
                raise ValueError("随从关键词无效")
    if training:
        counts = row["counts"]
        if not isinstance(counts, list) or len(counts) != 3 or any(
                type(n) is not int or n < 0 for n in counts):
            raise ValueError("胜平负次数无效")
        if not row["engine"].startswith("Firestone ") or not 100 <= sum(counts) <= 49999:
            raise ValueError("引擎来源或模拟次数不合格")


def check_video(row, folder):
    names = row["frames"]
    if not isinstance(names, list) or len(names) != FRAMES:
        raise ValueError("需要三个连续帧文件名")
    matches = [FRAME.fullmatch(n) for n in names]
    if not all(matches) or len({m[1] for m in matches}) != 1:
        raise ValueError("文件名或采样批次无效")
    start = int(matches[0][2])
    if any(int(m[2]) != start + i for i, m in enumerate(matches)):
        raise ValueError("帧编号必须连续递增")
    for name in names:
        p = folder / name
        if p.is_symlink() or not p.is_file():
            raise ValueError(f"找不到本地图片 {name}")
    return matches[0][1]


def read_rows(path, task, training=True):
    rows, seen, batches = [], set(), {}
    rejected = Counter()
    with path.open(encoding="utf8") as src:
        for line_no, line in enumerate(src, 1):
            try:
                row = json.loads(line)
                if not isinstance(row, dict) or row.get("version") != 1:
                    raise ValueError("样本格式版本无效")
                game = row["game"]
                if not isinstance(game, str) or not game.strip():
                    raise ValueError("缺少对局分组")
                if task == "combat":
                    check_combat(row, training)
                    key = (game, row["turn"])
                else:
                    if training and row.get("reviewed") is not True:
                        rejected["未审核"] += 1
                        continue
                    if training and row.get("action") not in ACTIONS:
                        raise ValueError("动作标签无效")
                    batch = check_video(row, path.parent)
                    if training and game == batch:
                        raise ValueError("请将默认批次号改为实际对局分组")
                    if batches.setdefault(batch, game) != game:
                        raise ValueError("同一批次不能跨对局，请剔除跨局片段")
                    key = tuple(row["frames"])
                if key in seen:
                    raise ValueError("重复样本")
                seen.add(key)
                rows.append(row)
            except (ValueError, TypeError, KeyError, AttributeError) as err:
                if not training:
                    raise ValueError(f"第 {line_no} 行无效：{err}") from err
                rejected[str(err)] += 1
    if rejected:
        print("排除样本", dict(rejected))
    if not rows:
        raise ValueError("没有合格样本")
    return rows


def split_games(rows, seed):
    games = sorted({r["game"] for r in rows})
    if len(games) < 2:
        raise ValueError("至少需要两局独立数据，不能按帧随机切分")
    random.Random(seed).shuffle(games)
    valid = set(games[:max(1, len(games) // 5)])
    return [r for r in rows if r["game"] not in valid], [r for r in rows if r["game"] in valid]


def vocabulary(rows):
    # 只在训练集建表。0 是空位，1 是验证或推理阶段新出现的卡。
    cards = set()
    for r in rows:
        cards.update(r["heroes"])
        cards.update(u["card"] for side in ("mine", "theirs") for u in r[side])
    return {card: i for i, card in enumerate(sorted(cards - {""}), 2)}


def encode(row, vocab):
    ids, stats = [], []
    for i, side in enumerate(("mine", "theirs")):
        ids.append(vocab.get(row["heroes"][i], 1))
        stats.append([0, row["health"][i]/60, row["tiers"][i]/7] + [0]*len(FLAGS))
        for u in row[side]:
            ids.append(vocab.get(u["card"], 1))
            stats.append([math.log1p(u["attack"])/10, math.log1p(u["health"])/10,
                          u["tier"]/7] + [int(u.get(k, False)) for k in FLAGS])
        for _ in range(7 - len(row[side])):
            ids.append(0)
            stats.append([0]*(3 + len(FLAGS)))
    return (torch.tensor(ids), torch.tensor(stats, dtype=torch.float32),
            torch.tensor([row["turn"]/20, row["cap"]/40], dtype=torch.float32))


def image_tensor(path):
    # 缩略图用于学习粗粒度动作。保留原始 JPEG 供后续局部 OCR。
    with Image.open(path) as img:
        if img.format != "JPEG" or img.width > 3840 or img.height > 2160:
            raise ValueError(f"图片格式或尺寸不支持：{path.name}")
        img.draft("RGB", (224, 128))
        pixels = np.array(img.convert("RGB").resize((224, 128)), dtype=np.float32)
    return torch.from_numpy(pixels).permute(2, 0, 1) / 255


class Samples(Dataset):
    def __init__(self, rows, task, folder, vocab, labeled=True):
        self.rows, self.task, self.folder = rows, task, folder
        self.vocab, self.labeled = vocab, labeled

    def __len__(self):
        return len(self.rows)

    def __getitem__(self, i):
        row = self.rows[i]
        if self.task == "combat":
            x = encode(row, self.vocab)
            if self.labeled:
                counts = torch.tensor(row["counts"], dtype=torch.float32)
                return x, counts / counts.sum()
        else:
            x = (torch.stack([image_tensor(self.folder / name) for name in row["frames"]]),)
            if self.labeled:
                return x, ACTIONS.index(row["action"])
        return x
