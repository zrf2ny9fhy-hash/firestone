"""按局离线跟练。仅在整局预测结束后揭晓标签并训练，固定留出局永不更新权重。"""
import argparse
import hashlib
import io
import json
import math
import os
import random
import tempfile
from pathlib import Path

import torch
from torch import nn

from dataset import image_tensor, read_rows
from models import ACTIONS, VideoPolicy
from recruit import check_scene
from video_shadow_report import render
from video_sources import BUILD, ID, partition_sources, room_hints


def frame_bytes(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError("找不到本地输入图")
    with path.open("rb") as stream:
        raw = stream.read(24 * 1024 * 1024 + 1)
    if not raw or len(raw) > 24 * 1024 * 1024:
        raise ValueError("输入图片为空或过大")
    return raw, hashlib.sha256(raw).digest()


def group_manifest(manifest, build, holdout, kinds, rows):
    if not BUILD.fullmatch(build):
        raise ValueError("需要完整的游戏构建号")
    # Strict mode rejects a broken export instead of silently dropping rows.
    if kinds and set(kinds) != {row["game"] for row in rows}:
        raise ValueError("来源清单必须逐局对应导出的样本")
    groups, digests, owners, windows = {}, {}, {}, set()
    for i, row in enumerate(rows):
        if i % 16 == 0:
            check_scene()
        game = row["game"]
        if row.get("build") != build or row.get("reviewed") is not True:
            raise ValueError("清单含未审核记录或不同游戏版本")
        if row.get("action") not in ACTIONS or not ID.fullmatch(game):
            raise ValueError("需要有效的匿名局号和动作")
        if row["frames"][0][10:46].lower() == game.lower():
            raise ValueError("不能用采样批次号代替对局编号")
        for name in row["frames"]:
            if name not in digests:
                digests[name] = frame_bytes(manifest.parent / name)[1]
            digest = digests[name]
            if owners.setdefault(digest, game) != game:
                raise ValueError("不同对局共用了图片内容")
        window = tuple(digests[name] for name in row["frames"])
        if len(set(window)) == 1 or window in windows:
            raise ValueError("停帧或重复的三帧窗口")
        windows.add(window)
        groups.setdefault(game, []).append(row)
    if not holdout or not holdout < set(groups):
        raise ValueError("留出局需要存在，且至少保留一局用于学习")
    return groups, digests


def inputs(folder, frames, digests):
    # Keep both the future frames and all metadata out of the model.
    def load(name):
        raw, digest = frame_bytes(folder / name)
        if digests[name] != digest:
            raise ValueError("运行时图片发生变化，请重新审核")
        data = io.BytesIO(raw)
        data.name = name
        return image_tensor(data)

    return torch.stack([torch.stack([load(name) for name in triplet]) for triplet in frames])


def chunks(rows, size):
    for start in range(0, len(rows), size):
        check_scene()
        yield rows[start:start+size]


@torch.inference_mode()
def blind(model, folder, frames, digests, batch):
    model.eval()
    scores = []
    for part in chunks(frames, batch):
        logits = model(inputs(folder, part, digests))
        if not torch.isfinite(logits).all():
            raise ValueError("预测数值异常")
        scores.append(logits.log_softmax(dim=-1))
    return torch.cat(scores)


def reveal(predictions, rows, ids):
    target = torch.tensor([ACTIONS.index(row["action"]) for row in rows])
    top = predictions.topk(3, dim=1).indices
    hits = top.eq(target[:, None])
    stats = dict(count=len(rows), top1=hits[:, 0].float().mean().item(),
                 top3=hits.any(dim=1).float().mean().item(),
                 loss=nn.functional.nll_loss(predictions, target).item())
    examples = []
    for i, row in enumerate(rows):
        choices = [[ACTIONS[k], math.exp(predictions[i, k].item())] for k in top[i].tolist()]
        examples.append(dict(game=ids[row["game"]], clip=i+1, actual=row["action"], choices=choices))
    return stats, examples


def fit(manifest, output, *, build, holdout, source, sources=None, seed=42, epochs=1, batch=4):
    check_scene()
    if source not in ("synthetic", "reviewed") or batch < 1 or epochs < 1:
        raise ValueError("请检查数据来源、训练轮数与批量大小")
    if output.exists() or output.is_symlink():
        raise ValueError("输出已存在，请换用新目录")
    if source == "reviewed" and sources is None:
        raise ValueError("真实样本需要 --sources 来源清单，请先运行 video_sources.py")
    rows = read_rows(manifest, "video", training=False)
    hints = room_hints(rows)
    if hints and source != "reviewed":
        raise ValueError("带房间编号的采样不能作为合成示范")
    kinds, challenges = ({}, set()) if sources is None else partition_sources(
        Path(sources), build, holdout, hints=hints)
    groups, digests = group_manifest(manifest, build, holdout, kinds, rows)
    ids = {name: i+1 for i, name in enumerate(groups)}
    held = [r for game, rows in groups.items() if game in holdout for r in rows]
    held_inputs = [r["frames"] for r in held]
    highlights = [r for game, rows in groups.items() if game in challenges for r in rows]
    highlight_inputs = [r["frames"] for r in highlights]
    folder = manifest.parent
    torch.manual_seed(seed)
    rng = random.Random(seed)
    model = VideoPolicy()
    optimizer = torch.optim.AdamW(model.parameters(), lr=3e-4)
    report = dict(schema=1, source=source, build=build, actions=ACTIONS, seed=seed, epochs=epochs,
                  batch=batch, heldGames=len(holdout), rounds=[])
    # Only coarse categories appear in the local report. No source identifiers go
    # into model inputs, checkpoint, or output examples.
    report["gameKinds"] = {str(ids[name]): kind for name, kind in kinds.items()}
    report["challengeGames"] = len(challenges)
    report["directoryRooms"] = {key: len({hints[g] for g in split if g in hints})
                                for key, split in (("learn", groups.keys() - holdout - challenges),
                                                   ("holdout", holdout), ("challenge", challenges))}
    learned = 0

    def evaluate(**metrics):
        # Repeat on the same held-out games for diagnostics only. Never use
        # their scores to pick a checkpoint, stop, tune or weight an update.
        scores = blind(model, folder, held_inputs, digests, batch)
        stats, examples = reveal(scores, held, ids)
        if highlights:
            extra = blind(model, folder, highlight_inputs, digests, batch)
            metrics["challenge"], metrics["challengeExamples"] = reveal(extra, highlights, ids)
        step = len(report["rounds"])
        report["rounds"].append(dict(step=step, learnedGames=step, learnedClips=learned,
                                     holdout=stats, examples=examples, **metrics))
        print(f"训练 {step} 局 {learned} 条，留出 {stats['count']} 条，"
              f"第一候选 {stats['top1']:.1%}，前三候选 {stats['top3']:.1%}，损失 {stats['loss']:.4f}")

    evaluate()
    for game, rows in groups.items():
        if game in holdout or game in challenges:
            continue
        scores = blind(model, folder, [r["frames"] for r in rows], digests, batch)
        stats, predictions = reveal(scores, rows, ids)
        model.train()
        order = list(rows)
        for _ in range(epochs):
            rng.shuffle(order)
            for part in chunks(order, batch):
                images = inputs(folder, [r["frames"] for r in part], digests)
                target = torch.tensor([ACTIONS.index(r["action"]) for r in part])
                optimizer.zero_grad(set_to_none=True)
                loss = nn.functional.cross_entropy(model(images), target)
                if not torch.isfinite(loss):
                    raise ValueError("训练损失异常")
                loss.backward()
                nn.utils.clip_grad_norm_(model.parameters(), 1.0, error_if_nonfinite=True)
                optimizer.step()
        learned += len(rows)
        evaluate(beforeLearning=stats, beforeExamples=predictions)

    check_scene()
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        path = Path(tmp)
        torch.save(dict(version=1, task="video", vocab={}, labels=ACTIONS, build=build, source=source,
                        learnedGames=len(groups)-len(holdout)-len(challenges), seed=seed, weights=model.state_dict()),
                   path / "model.pt")
        (path / "report.json").write_text(json.dumps(report, ensure_ascii=False, allow_nan=False), encoding="utf8")
        (path / "review.html").write_text(render(report), encoding="utf8")
        check_scene()
        if output.exists() or output.is_symlink():
            raise ValueError("输出目录已被使用")
        path.rename(output)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--build", required=True)
    parser.add_argument("--holdout", nargs="+", required=True, help="固定留出的匿名局号，多个编号用空格分开")
    parser.add_argument("--source", choices=["synthetic", "reviewed"], required=True)
    parser.add_argument("--sources", type=Path, help="本机逐局来源表，真实示范必填")
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--epochs", type=int, default=1)
    parser.add_argument("--batch", type=int, default=4)
    args = parser.parse_args()
    if hasattr(os, "nice"):
        os.nice(12)
    torch.set_num_threads(1)
    try:
        fit(args.manifest, args.output, build=args.build, holdout=set(args.holdout),
            source=args.source, sources=args.sources, seed=args.seed, epochs=args.epochs, batch=args.batch)
    except (ValueError, OSError, RuntimeError) as err:
        parser.error(str(err))
