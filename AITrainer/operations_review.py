"""Render private, offline, inspectable decisions from the frozen checkpoint."""
from html import escape
import json
from pathlib import Path
import sys

import torch
from action_review import NAMES
from operations import CLASSES, LABELS, SCHEMAS, evaluate, observable_points, timeline
from recruit import check_scene, partition
from recruit_catalog import verify

TERMS = ("回合", "酒馆等级", "金币", "金币未知", "手牌数", "场上数量", "满场", "商店数量",
         "法术数", "商店最高身材", "商店最高星级", "商店同卡", "已有对子", "种族配合",
         "商店有战吼", "不足三金", "满手", "空场", *("上步" + NAMES[k] for k in LABELS),
         "连续刷新次数", "阵容有新随从", "新随从带战吼", "最小身材", "正好两金",
         "可买随从", "可刷新", "可买法术", "可升本")


def explain(weights, ctx):
    # Exact decomposition of the binary logit difference, relative to zero.
    w = weights["w"]
    delta = (w[:, 1] - w[:, 0]).tolist()
    terms = [(name, x*d) for name, x, d in zip(TERMS, ctx, delta, strict=True) if abs(x*d) >= .005]
    return "　".join(f"{name} {value:+.2f}" for name, value in
                    sorted(terms, key=lambda t: -abs(t[1]))[:4]) or "无显著项"


def render(folder):
    def read(name):
        return json.loads((folder/name).read_text())
    batch, library, report = read("batch.json"), read("library.json"), read("operations.json")
    cards = verify(batch, library)
    saved = torch.load(folder/"operations.pt", weights_only=True, map_location="cpu")
    if (saved["version"] != 1 or saved["features"] != SCHEMAS or saved["classes"] != CLASSES
            or saved["catalog"] != library["sha256"] or saved["build"] != batch["build"]
            or saved["mode"] != batch["mode"]):
        raise ValueError("checkpoint mismatch")
    rows = partition(batch["actions"]["rows"])[-1]
    models = saved["models"]
    metrics, joint, plans = evaluate(models, rows, cards)
    if metrics != report["metrics"] or joint != report["joint"]:
        raise ValueError("replay mismatch")
    entries = []
    observable = set(observable_points(rows, plans))

    def add(kind, actual, guess, correct, reason):
        verdict = "一致" if correct else "分歧"
        entries.append(f'<details data-kind="{kind}" data-error="{int(not correct)}">'
                       f'<summary><small>第{r["turn"]}回合 · {kind}</small> <b>{guess}</b>'
                       f'<span class="v{int(correct)}">{verdict}</span><br>实战　{actual}</summary>'
                       f'<p>{reason}</p><p>估算金币 {r.get("gold", "未知")}　手牌 {r["hand"]}　'
                       f'酒馆 {r["tier"]} 星</p><p>阵容　{names("board")}</p>'
                       f'<p>商店　{names("shop")}</p></details>')

    for i, r, ctx, _, streak in timeline(rows, cards):
        plan = plans[i]
        def name(side, slot):
            key = r[side][slot]
            return f'{slot+1}号 {escape(cards[key].get("name") or key)}'
        def names(side):
            return " · ".join(name(side, j) for j in range(len(r[side]))) or "空"
        def why(task):
            return explain(models[task]["weights"], ctx)

        sell = r["label"] == "sell"
        if "sell_now" in plan:
            add("是否卖牌", NAMES[r["label"]], ("先不卖", "现在卖")[plan["sell_now"]],
                sell == plan["sell_now"], "正值倾向卖牌，负值倾向保留。"+why("sell_now"))
        if "reroll" in plan:
            add("刷新", NAMES[r["label"]], ("暂停刷新", "继续刷新")[plan["reroll"]],
                (r["label"] == "refresh") == plan["reroll"],
                f"此前连续刷了 {streak} 次。正值倾向继续，负值倾向暂停。"+why("reroll"))
        if i in observable and plan["sell_now"] and LABELS[plan["follow"]] == "buy":
            nxt = rows[i+1]
            actual = NAMES[r["label"]] + " → " + NAMES[nxt["label"]]
            correct = False
            if sell and nxt["label"] == "buy":
                actual = "卖 "+name("board", r["soldSlot"])+" → 买 "+name("shop", nxt["previousShopSlot"])
                correct = plan["sell_slot"] == r["soldSlot"] and plan["planned_slot"] == nxt["previousShopSlot"]
            add("模型提议", actual, "卖 "+name("board", plan["sell_slot"])+" → 买 "+name("shop", plan["planned_slot"]),
                correct, "正值倾向卖牌，负值倾向保留。"+why("sell_now"))
        if not sell or "sell_slot" not in plan:
            continue
        sold, slot = r["soldSlot"], plan["sell_slot"]
        actual, guess = "卖 "+name("board", sold), "卖 "+name("board", slot)
        correct = sold == slot
        clues = ["满场，可腾出位置"] if len(r["board"]) == 7 else []
        if r.get("gold") == 2:
            clues.append("两金，可能为购买筹钱")
        if r["entered"][slot]:
            clues.append("该随从上次快照中未在场")
        if r["boardStrength"][slot] == min(r["boardStrength"]):
            clues.append("该随从身材最小或并列最小")
        reason = "卖牌前线索　"+("，".join(clues) or "没有明确线索")
        if i+1 < len(rows) and rows[i+1]["linked"]:
            after = rows[i+1]
            reason += f'。实战下一步前，估算金币 {r.get("gold", "未知")} → {after.get("gold", "未知")}'
            reason += f'，场上数量 {len(r["board"])} → {len(after["board"])}'
            if "buy" not in r["allowed"] and "buy" in after["allowed"]:
                reason += "，可用选项里新增了买随从"
        else:
            reason += "。后续无法连续核对"
        if len(r["board"]) > 1:
            add("卖谁", actual, guess, correct, reason)
        if i+1 == len(rows) or not rows[i+1]["linked"] or "follow" not in plan:
            continue
        nxt = rows[i+1]
        label = LABELS[plan["follow"]]
        same = label == nxt["label"]
        add("卖后动作", NAMES[nxt["label"]], NAMES[label], same, "假设"+guess+"。"+reason)
        if (nxt["label"] == "buy" and "previousShopSlot" in nxt and "planned_slot" in plan
                and len(r["board"]) > 1 and "sell_now" in plan):
            j, guess_j = nxt["previousShopSlot"], plan["planned_slot"]
            move = "先不卖" if not plan["sell_now"] else guess+" → "+(
                "买 "+name("shop", guess_j) if label == "buy" else NAMES[label])
            add("连续卖买", actual+" → 买 "+name("shop", j), move,
                correct and same and j == guess_j and plan["sell_now"] == 1,
                reason+"。假设卖牌再买，模型会"+guess+" → 买 "+name("shop", guess_j))

    options = "".join(f"<option>{k}</option>" for k in
                      ("连续卖买", "模型提议", "卖后动作", "刷新", "卖谁", "是否卖牌"))
    html = f"""<!doctype html><html lang="zh"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>连续运营复盘</title>
<style>
body{{max-width:820px;margin:auto;padding:30px 5%;background:#13101f;color:#e8dfef;
font:16px/1.65 system-ui}}h1{{margin:0;color:#ffd886}}p,small{{color:#c3b4d1}}
nav{{position:sticky;top:0;background:#13101ff7;padding:12px 0}}select{{font:inherit;
background:#332949;color:white;border:1px solid #745c8d;border-radius:6px;padding:4px 12px}}
details{{background:#261e38;border-radius:10px;padding:14px 18px;margin:9px auto}}
summary{{cursor:pointer}}span{{float:right}}.v0{{color:#ffab99}}.v1{{color:#7adcc6}}
b{{margin-left:12px}}a{{color:#ffd886}}[hidden]{{display:none}}</style>
<header>单人战棋　/　{batch["build"]}　/　留出局　 ·　<a href="actions.html">五类动作复盘</a></header>
<h1>连续运营复盘</h1>
<p>实战连续卖买中，完整预测命中 {joint["with_gate_correct"]} / {joint["with_gate_n"]}。
在 {joint["observable"]} 个可核对的选择点中，模型共提出 {joint["predicted"]} 次连续卖买。</p>
<p>点击展开卖牌或刷新前的局面。正负数是影响模型判断的主要分值，不能证明玩家动机。
暂停刷新表示下一步换了操作。各项独立评估，可能出现分歧。</p>
<nav><select id="kind">{options}</select>　<label><input type="checkbox" id="errors"> 只看分歧</label>
　<small id="count"></small></nav>{''.join(entries)}
<script>
const kind=document.querySelector('#kind'), errors=document.querySelector('#errors');
function filterRows() {{
 let n=0;
 for(const d of document.querySelectorAll('details')) {{
  d.hidden=d.dataset.kind!==kind.value || (errors.checked && d.dataset.error==='0');
  if(!d.hidden) n++;
 }}
 document.querySelector('#count').textContent=n+' 条';
}}
kind.onchange=errors.onchange=filterRows;filterRows();
</script></html>"""
    with (folder/"operations.html").open("x") as f:
        f.write(html)


if __name__ == "__main__":
    torch.set_num_threads(1)
    check_scene()
    render(Path(sys.argv[1]))
