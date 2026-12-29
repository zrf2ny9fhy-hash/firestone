"""Render a private, self-contained walkthrough from trusted local training output."""
from html import escape
import json
from pathlib import Path
import sys

import torch

from recruit_catalog import verify
from recruit import FEATURES, check_scene, ensemble, partition, tensors


def render(folder):
    batch = json.loads((folder / "batch.json").read_text())
    library = json.loads((folder / "library.json").read_text())
    cards = verify(batch, library)
    report = json.loads((folder / "metrics.json").read_text())
    saved = torch.load(folder / "candidate.pt", weights_only=True, map_location="cpu")
    if (saved["version"] != 2 or saved["features"] != FEATURES
            or any(s["build"] != batch["build"] or s["mode"] != batch["mode"]
                   or s["catalog"] != library["sha256"] for s in [saved, report])):
        raise ValueError("incompatible recruit features")
    _, _, rows = partition(batch["rows"])
    x, mask, y = tensors(rows, cards, saved["popularity"])
    kind = saved["kind"]
    def probability(z):
        return ensemble(kind, saved["weights"], (z, mask, y)).softmax(-1)
    proba = probability(x)
    modified = x.clone()
    modified[:, :, 9:11] = 0
    no_tribe = probability(modified)
    score = report["evaluation"][kind]
    if int((proba.argmax(1) == y).sum()) != score["top1"]:
        raise ValueError("cannot reproduce report")
    def name(key):
        return escape(cards.get(key, {}).get("name") or key)
    html = """<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>战棋模型 · 招募复盘</title>
<style>
*{box-sizing:border-box}body{background:#160e1a;color:#f7e9d9;margin:0 auto;max-width:1000px;padding:4vw;font:16px/1.65 -apple-system,sans-serif}
h1{font-size:clamp(26px,4vw,42px);line-height:1.24;margin:14px 0}strong,b{color:#ffbe63}
small,p{color:#cfb9cc}header,details{background:#2e192d;border-radius:12px;padding:16px 22px;margin:12px 0}
header{display:grid;grid-template-columns:repeat(3,1fr);gap:12px}header strong{display:block;font-size:24px}
summary,label{cursor:pointer}summary{font-weight:600}label{display:inline-block;margin:10px 24px 8px 0}
input{accent-color:#ffbe63}#diff:checked~details.hit{display:none}
#mask:checked~details .original,.masked{display:none}#mask:checked~details .masked{display:block}
i{display:inline-block;background:#e195c9;height:10px;border-radius:3px;margin-right:8px}
.hit summary b{color:#a5ddb4}article{padding:8px 0;border-top:1px solid #55354d}
article div{font-variant-numeric:tabular-nums;color:#f2d9e8}small{display:block}
</style><body><b>FIRESTONE　/　仅本机</b><h1>如果换你，会买哪张？</h1>"""
    n = score["n"]
    names = {"linear": "18 项线性模型", "mlp": "三组小型神经网络"}
    stream = report["sequential"]
    evaluation = report["evaluation"]
    html += f"""<p>单人战棋 · {escape(batch["build"])}　这里只比较已经决定购买时，模型能否猜中你的选择。点开任一步查看商店。百分比是模型分给每张牌的相对概率，与胜率无关。</p>
<header><div>旧版首选<strong>{report["evaluation"]["legacy"]["top1"]} / {n}</strong></div>
<div>新版首选<strong>{score["top1"]} / {n}</strong></div><div>新版前三<strong>{score["top3"]} / {n}</strong></div></header>
<details><summary>为什么选了{names[kind]}？</summary>
<p>先按整局分为训练、验证、对照三批，分别有 {report["counts"][0]}、{report["counts"][1]}、{report["counts"][2]} 次购买。用验证集的交叉熵选择模型，数值越低，给实际选择分配的概率整体越高。</p>
<p>线性模型验证损失 {min(report["choices"]["linear"]["validation"].values()):.3f}，神经网络验证损失 {min(report["choices"]["mlp"]["validation"].values()):.3f}。选定模型后再看对照局。线性首选命中 {evaluation["linear"]["top1"]} 次，神经网络 {evaluation["mlp"]["top1"]} 次，按攻防总和选 {evaluation["strength"]["top1"]} 次。</p>
<p>在回放中，每步预测之后才告诉它当时买了什么，模拟局内偏好变化。这样首选命中 {stream["top1"]} 次，改对 {report["corrected"]} 次，改错 {report["regressed"]} 次。没有把临时调整写回模型。</p></details>
<p>勾选「隐藏种族配合」会在同一组权重下把两项种族特征置零，观察预测如何变化。顶部统计与标题始终显示原始结果。开发对照用过的对局不能当作全新盲测。</p>
<input id="diff" type="checkbox"><label for="diff">只看分歧</label>
<input id="mask" type="checkbox"><label for="mask">隐藏种族配合</label>"""
    first = True
    for i, row in enumerate(rows):
        best = int(proba[i].argmax())
        target = row["target"]
        match = best == target
        label = "一致" if match else "分歧"
        expand = first and not match
        if expand:
            first = False
        html += f"""<details class="{'hit' if match else 'miss'}" {'open' if expand else ''}>
<summary><b>{label}</b>　练习 {i+1} · 第 {row['turn']} 回合　模型选 {name(row['shop'][best])}　你选 {name(row['shop'][target])}</summary>
<p>场上　{' · '.join(map(name, row['board'])) or '空场'}</p>"""
        for j, key in enumerate(row["shop"]):
            tags = [label for k, label in [(11,"场上已有两张同编号牌"),(12,"战吼"),(13,"亡语"),(14,"法术生成"),(15,"磁力")] if x[i,j,k]]
            text = " · ".join([f"匹配场上 {round(7*x[i,j,9].item())} 个随从"] + tags)
            html += f"<article>{j+1}　{name(key)}{'　<b>实际购买</b>' if j == target else ''}<small>{text}</small>"
            for source, css in [(proba,"original"), (no_tribe,"masked")]:
                value = source[i,j].item()
                html += f'<div class="{css}"><i style="width:{value*70:.2f}%"></i>{value:.1%}{"　首选" if j == int(source[i].argmax()) else ""}</div>'
            html += "</article>"
        html += "</details>"
    with (folder/"review.html").open("x",encoding="utf8") as f:
        f.write(html+"</body></html>")


if __name__ == "__main__":
    torch.set_num_threads(1)
    check_scene()
    render(Path(sys.argv[1]))
