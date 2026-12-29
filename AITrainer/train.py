"""本地离线训练入口。自动选择 Apple MPS 或 CPU，不连接云端。"""
import argparse
import json
import math
import tempfile
from pathlib import Path

import torch
from torch import nn
from torch.utils.data import DataLoader

from dataset import Samples, prepare, read_rows, split_games, vocabulary
from models import ACTIONS, OUTCOMES, CombatValue, VideoPolicy

LABELS = {"combat": OUTCOMES, "video": ACTIONS}


def device_for(name):
    available = torch.backends.mps.is_available()
    if name == "mps" and not available:
        raise ValueError("当前 PyTorch 无法使用 MPS，请改用 --device cpu")
    return torch.device("mps" if name == "mps" or (name == "auto" and available) else "cpu")


def model_for(task, vocab):
    return CombatValue(len(vocab) + 2) if task == "combat" else VideoPolicy()


def epoch(model, loader, device, optimizer=None):
    training = optimizer is not None
    model.train(training)
    total = 0.0
    with torch.set_grad_enabled(training):
        for inputs, target in loader:
            if training:
                optimizer.zero_grad(set_to_none=True)
            scores = model(*(x.to(device) for x in inputs))
            # 同一个损失函数接受模拟器软分布或审核过的单一动作类别。
            loss = nn.functional.cross_entropy(scores, target.to(device))
            if not math.isfinite(loss.item()):
                raise ValueError("出现非有限损失，已中止训练")
            if training:
                loss.backward()
                nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                optimizer.step()
            total += loss.item() * len(target)
    return total / len(loader.dataset)


def train(args):
    if args.output.exists():
        raise ValueError("模型文件已存在，请使用新文件名")
    torch.manual_seed(args.seed)
    device = device_for(args.device)
    rows = read_rows(args.input, args.task)
    train_rows, val_rows = split_games(rows, args.seed)
    vocab = vocabulary(train_rows) if args.task == "combat" else {}
    model = model_for(args.task, vocab).to(device)
    optimizer = torch.optim.AdamW(model.parameters(), lr=3e-4)

    def loader(subset, shuffle):
        data = Samples(subset, args.task, args.input.parent, vocab)
        return DataLoader(data, batch_size=args.batch, shuffle=shuffle)

    train_data, val_data = loader(train_rows, True), loader(val_rows, False)
    print(f"设备 {device}，训练 {len(train_rows)}，验证 {len(val_rows)}")
    best = float("inf")
    for step in range(1, args.epochs + 1):
        loss = epoch(model, train_data, device, optimizer)
        score = epoch(model, val_data, device)
        print(f"第 {step} 轮 训练交叉熵 {loss:.5f} 验证交叉熵 {score:.5f}")
        if score < best:
            # 保存词表和标签顺序。先在同一目录写临时文件，训练中断时保留上一次最佳模型。
            best = score
            state = dict(version=1, task=args.task, vocab=vocab, labels=LABELS[args.task],
                         weights=model.state_dict(), epoch=step, validation=best, seed=args.seed)
            with tempfile.TemporaryDirectory(dir=args.output.parent) as folder:
                temp = Path(folder) / "model.pt"
                torch.save(state, temp)
                temp.replace(args.output)


@torch.no_grad()
def predict(args):
    device = device_for(args.device)
    state = torch.load(args.model, map_location="cpu", weights_only=True)
    task = state["task"]
    if state["version"] != 1 or state["labels"] != LABELS[task]:
        raise ValueError("模型格式或标签版本不匹配")
    model = model_for(task, state["vocab"])
    model.load_state_dict(state["weights"])
    model.to(device).eval()
    rows = read_rows(args.input, task, training=False)
    data = Samples(rows, task, args.input.parent, state["vocab"], labeled=False)
    for row, inputs in zip(rows, DataLoader(data, batch_size=1)):
        prob = model(*(x.to(device) for x in inputs)).softmax(-1)[0].cpu().tolist()
        key = "turn" if task == "combat" else "frames"
        print(json.dumps({"game": row["game"], key: row[key],
                          "probability": dict(zip(state["labels"], prob))}, ensure_ascii=False))


def positive(value):
    n = int(value)
    if n < 1:
        raise argparse.ArgumentTypeError("必须是正整数")
    return n


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    frames = commands.add_parser("prepare", help="在图片目录创建待审核清单")
    frames.add_argument("folder", type=Path)
    learn = commands.add_parser("train", help="训练并保存验证损失最低的模型")
    learn.add_argument("task", choices=LABELS)
    learn.add_argument("output", type=Path, metavar="MODEL")
    learn.add_argument("--epochs", type=positive, default=5)
    learn.add_argument("--batch", type=positive, default=16)
    learn.add_argument("--seed", type=int, default=42)
    infer = commands.add_parser("predict", help="用本机模型预测每条输入")
    infer.add_argument("model", type=Path)
    for cmd in (learn, infer):
        cmd.add_argument("input", type=Path, metavar="JSONL")
        cmd.add_argument("--device", choices=["auto", "cpu", "mps"], default="auto")
    args = parser.parse_args()
    try:
        if args.command == "prepare":
            dest = args.folder / "clips.jsonl"
            print(f"已生成 {prepare(args.folder, dest)} 个待审核片段，清单保存在 {dest}")
        elif args.command == "train":
            train(args)
        else:
            predict(args)
    except (ValueError, OSError, RuntimeError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
