"""Compare both frozen policies on the intersection of their held-out games."""
from html import escape
import json
from pathlib import Path
import sys

import torch

import actions
import recruit
from recruit_catalog import verify

NAMES = dict(buy="买随从", spell="买法术", sell="出售", refresh="刷新", upgrade="升本")


def join(rows, purchases):
    # A held-out action may belong to a game used to train the card ranker.
    # Pair only if the same game was also held out by the ranker.
    common = {r["group"] for r in rows} & {r["group"] for r in purchases}
    buy = [(i, r) for i, r in enumerate(rows) if r["group"] in common
           and r["label"] == "buy" and len(r["shop"]) > 1]
    ranks = [(j, r) for j, r in enumerate(purchases) if r["group"] in common]
    result = {}
    for (i, r), (j, p) in zip(buy, ranks, strict=True):
        if any(r[k] != p[k] for k in ("group", "turn", "board", "shop", "strength")):
            raise ValueError("mismatched shop snapshot")
        result[i] = j
    return result


def render(folder):
    def read(name):
        return json.loads((folder / name).read_text())
    batch, library = read("batch.json"), read("library.json")
    cards = verify(batch, library)
    def names(ids):
        return "、".join(escape(cards[c].get("name") or c) for c in ids) or "空"
    def load(name):
        saved = torch.load(folder/name, weights_only=True, map_location="cpu")
        if (saved["build"] != batch["build"] or saved["mode"] != batch["mode"]
                or saved["catalog"] != library["sha256"]):
            raise ValueError("checkpoint build mismatch")
        return saved
    policy, ranker = load("action-policy.pt"), load("candidate.pt")
    if (policy["version"] != 1 or policy["features"] != actions.FEATURES or policy["labels"] != actions.LABELS
            or ranker["version"] != 2 or ranker["features"] != recruit.FEATURES):
        raise ValueError("checkpoint schema mismatch")
    report = read("action-metrics.json")
    _, _, held = recruit.partition(batch["actions"]["rows"])
    _, _, buys = recruit.partition(batch["rows"])
    samples = actions.tensors(held, cards)
    scores = actions.infer(policy["kind"], policy["weights"], *samples[:2])
    k = policy["kind"]
    result = actions.evaluate(scores, samples)
    if result != report["metrics"][k]:
        raise ValueError("action replay differs")
    card_data = recruit.tensors(buys, cards, ranker["popularity"])
    ranks = recruit.ensemble(ranker["kind"], ranker["weights"], card_data).argmax(1)
    index = join(held, buys)
    total = bought = correct = 0
    items = []
    for i, r in enumerate(held):
        if len(r["allowed"]) < 2:
            continue
        probs = scores[len(items)].softmax(0)
        pred = actions.LABELS[int(probs.argmax())]
        target = r["label"]
        pair = ""
        if i in index:
            j = index[i]
            total += 1
            bought += int(pred == "buy")
            correct += int(pred == "buy" and int(ranks[j]) == buys[j]["target"])
            pick = r["shop"][int(ranks[j])]
            actual = r["shop"][buys[j]["target"]]
            pair = f'<p>假设买随从，排序模型选 {names([pick])}。实际购买 {names([actual])}。</p>'
        match = pred == target
        label, css = ("一致", "hit") if match else ("分歧", "miss")
        predictions = "".join(f'<span>{NAMES[a]} {float(probs[n]):.1%}</span>'
                              for n, a in enumerate(actions.LABELS) if a in r["allowed"])
        items.append(f"""<details class="{css}" data-label="{target}">
        <summary><b>{label}</b>　#{len(items)+1} · 第 {r['turn']} 回合　模型选 {NAMES[pred]}　你选 {NAMES[target]}</summary>
        <p>{r['tier']} 本 · 估算 {r.get('gold','未知')} 金 · 手牌 {r['hand']} 张</p>
        <p>场上　{names(r['board'])}<br>商店随从　{names(r['shop'])}</p>{predictions}{pair}</details>""")
    joint = dict(eligible=total, predicted_buy=bought, action_and_target=correct)
    baseline = report["metrics"]["frequency"]["correct"]
    buttons = "".join(f'<option value="{key}">{name}</option>' for key, name in NAMES.items())
    breakdown = "".join(f'<span>{NAMES[actions.LABELS[i]]}　{row[i]} / {sum(row)}</span>'
                        for i, row in enumerate(result["confusion"]))
    html = """<!doctype html><html lang="zh-CN"><meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>战棋 · 招募决策复盘</title>
<style>
body{max-width:950px;margin:32px auto;padding:0 4vw;background:#170f1a;color:#f4e3d9;font:16px/1.65 -apple-system,sans-serif}
h1{font-size:clamp(25px,4vw,40px);margin:8px 0}b,a{color:#ffbe63}p{color:#d7bcd1}
header,details{background:#301b2e;border-radius:12px;padding:14px 20px;margin:10px 0}
span{display:inline-block;margin:5px 15px 5px 0;font-variant-numeric:tabular-nums}
summary,select,input,label{cursor:pointer}select{padding:6px;background:#4d3047;color:white;border-radius:6px}
.hit b{color:#8fd2ac}nav{position:sticky;top:0;padding:14px 0;background:#170f1a;border-bottom:1px solid #55324c}
small{color:#bb98af} input{accent-color:#ffbe63}
</style><body>"""
    html += f"""<b>单人酒馆战棋　/　{escape(batch['build'])}</b>
<h1>这一步，你会怎么选？</h1>
<p>从五类商店操作中预测玩家的实际选择。仅评估当时至少有两类可用的步骤。每步恢复历史场面，按单步选择计分。</p>
<header>首选命中 <b>{result['correct']} / {result['n']}</b>　前两项覆盖 {result['top2']} / {result['n']}　按历史频率猜中 {baseline} 次
<br>{breakdown}</header>
<p>在两个模型共同留出的 {total} 次购买中，先猜中买随从 {bought} 次，连具体随从也选对 {correct} 次。
<a href="review.html">查看随从排序复盘</a></p>
<nav>按实际操作筛选　<select id="kind"><option value="">全部</option>{buttons}</select>　
<label><input type="checkbox" id="diff"> 只看分歧</label>　<small id="count"></small></nav>"""
    html += "".join(items)+"""<script>
const kind=document.querySelector('#kind'),diff=document.querySelector('#diff');
function filterRows(){
 let n=0;
 for(const item of document.querySelectorAll('details')){
 item.hidden=(kind.value && item.dataset.label!==kind.value) || (diff.checked && item.classList.contains('hit'));
 if(!item.hidden)n++;
 }
 document.querySelector('#count').textContent=n+' 步';
}
kind.onchange=diff.onchange=filterRows;filterRows();
</script></body></html>"""
    with (folder/"actions.html").open("x", encoding="utf-8") as f:
        f.write(html)
    with (folder/"joint.json").open("x") as f:
        json.dump(joint, f)
    print(joint)


if __name__ == "__main__":
    torch.set_num_threads(1)
    recruit.check_scene()
    render(Path(sys.argv[1]))
