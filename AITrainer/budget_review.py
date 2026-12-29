"""Local comparison of choices made before and after receiving new information."""
from html import escape
from action_review import NAMES
from actions import LABELS

TITLES = {"chain": "连续卖买提议", "plan": "卖前计划", "recheck": "卖后复核", "roll": "刷新判断"}
REASON = {"no_sale": "实战没有卖", "other_follow": "卖后做了别的操作",
          "different_slot": "目标不同", "match": "完全一致"}


def render(folder, report, details, rows, cards, costs):
    metrics = report["metrics"]
    joint = metrics["chain"]
    summary, entries = [], []
    for key, title in TITLES.items():
        if key not in metrics:
            continue
        m = metrics[key]
        summary.append(f'<section>{title}<strong>{m["correct"]} / {m.get("n", m.get("predicted"))}</strong></section>')
    for d in details:
        i, task = d["index"], d["task"]
        r = rows[i]
        def card(side, n):
            code = r[side][n]
            return f'{n+1}号 {escape(cards[code].get("name") or code)}'
        def names(side):
            return " · ".join(card(side, j) for j in range(len(r[side]))) or "空"

        new = False
        if task == "chain":
            nxt = rows[i+1]
            correct = d["reason"] == "match"
            new = not d["old"]
            forecast = f'卖 {card("board", d["sold"])} → 买 {card("shop", d["bought"])}'
            truth = NAMES[r["label"]] + " → " + NAMES[nxt["label"]]
            note = ("本轮新增提议" if new else "两版都提议") + " · " + REASON[d["reason"]]
        else:
            labels = ["暂停", "继续刷新"] if task == "roll" else [NAMES[k] for k in LABELS]
            correct = d["answer"] == d["prediction"]
            forecast, truth = labels[d["prediction"]], labels[d["answer"]]
            note = "卖前计划" if task == "recheck" else "上一版"
            note += "　" + (labels[d["reference"]] if d["reference"] is not None else "无")
            if task == "plan":
                note += f'　实战卖后金币 {rows[i+1].get("gold", "未知")}'
        prices = "、".join(str(costs.get(c) if costs.get(c) is not None else "?") for c in r["spellCards"]) or "无"
        entries.append(f'<details data-key="{task}" data-new="{int(new)}" data-hit="{int(correct)}">'
                       f'<summary>第 {r["turn"]} 回合　<b>{forecast}</b>'
                       f'<em>{"一致" if correct else "分歧"}</em><br>实战　{truth}　 ·　{note}</summary>'
                       f'<p>当时金币 {r.get("gold","未知")}　手牌 {r["hand"]}　法术基础费用 {prices}</p>'
                       f'<p>场上　{names("board")}</p><p>商店　{names("shop")}</p></details>')
    options = "".join(f'<option value="{k}">{v}</option>' for k, v in TITLES.items() if k in metrics)
    e = joint["errors"]
    html = f"""<!doctype html><html lang="zh"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>金币与连续运营</title>
<style>
body{{margin:auto;padding:28px 5%;max-width:900px;color:#eee9f6;background:#13101f;font:16px/1.65 system-ui}}
small,p,summary{{color:#c4bacf}}h1,b{{color:#fff;margin:4px 0}}a,strong{{color:#ffcf7a}}
article{{display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:10px;margin:18px 0}}
section,details{{background:#272039;padding:13px 16px;border-radius:10px}}strong{{display:block;font-size:24px}}
details{{margin:8px 0}}summary,select{{cursor:pointer}}em{{float:right;font-style:normal;color:#ffb489}}
[data-hit="1"] em{{color:#70debc}}select{{background:#392b51;color:white;font:inherit;padding:4px}}
nav{{position:sticky;top:0;background:#13101ffa;padding:12px 0}}</style>
<small>单人战棋　/　{report["build"]}　/　同一留出局　 ·　<a href="operations.html">上一版复盘</a></small>
<h1>金币与连续运营</h1><article>{''.join(summary)}</article>
<p>连续卖买按提议次数计。上版命中 {joint["baseline_correct"]}/{joint["baseline_predicted"]}，
本轮有 {e["no_sale"]} 次实战没有卖，{e["other_follow"]} 次卖后换了操作，{e["different_slot"]} 次目标不同。
实战符合条件的连续卖买共 {joint["actual"]} 次。</p>
<p>卖前按出售收入 1 金估算。卖后复核使用实际场面。刷新只判断下一步是否继续刷。
这些数据衡量与实战操作的一致程度，无法判断哪种选择胜率更高。</p>
<nav><select id="task">{options}</select>　<label><input id="errors" type="checkbox"> 只看分歧</label>
　<label id="newlabel"><input id="added" type="checkbox"> 新增提议</label>　<small id="total"></small></nav>
{''.join(entries)}
<script>
const get=id=>document.getElementById(id);
function update() {{
 const key=get('task').value;
 get('newlabel').hidden=key!=='chain';
 let n=0;
 for(const el of document.querySelectorAll('details')) {{
   el.hidden=el.dataset.key!==key || (get('errors').checked && el.dataset.hit==='1')
    || (key==='chain' && get('added').checked && el.dataset.new==='0');
   if(!el.hidden) n++;
 }}
 get('total').textContent=n+' 条';
}}
document.querySelector('nav').onchange=update;update();
</script></html>"""
    with (folder/"budget.html").open("x") as f:
        f.write(html)
