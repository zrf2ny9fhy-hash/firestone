"""Make an offline, self-contained local report without logs or player identifiers."""
import json
import statistics
import sys
from html import escape
from pathlib import Path


def report(folder, cards, repeat=None):
    def load(name):
        return [json.loads(line) for line in (folder / name).read_text().splitlines()]
    names = {r["id"]: r["name"] for r in json.loads(cards.read_text())
             if r.get("id") and isinstance(r.get("name"), str)} if cards.exists() else {}
    train, valid, test = (load(f"{kind}.jsonl") for kind in ("train", "validation", "test"))
    scores = json.loads((folder / "scores.json").read_text())["all"]
    swaps = load("positions.jsonl")
    rounds = {(r["game"], r["turn"]): r for r in valid}
    games = list(dict.fromkeys(r["game"] for r in valid))
    def pct(x):
        return x[0]*100/sum(x)
    def gain(s):
        return pct(s["candidate"]) - pct(s["original"])
    repeated, note = {}, ""
    if repeat:
        for kind in ("train", "validation", "test", "results"):
            name = kind + ".jsonl"
            if load(name) != [json.loads(x) for x in (repeat / name).read_text().splitlines()]:
                raise ValueError("两次实验的样本不同，不能按局内编号比较")
        second = [json.loads(x) for x in (repeat / "positions.jsonl").read_text().splitlines()]
        repeated = {(s["game"],s["turn"]): s for s in second}
        if set(repeated) != {(s["game"],s["turn"]) for s in swaps} or len(second) != len(swaps):
            raise ValueError("两次初筛的局面不同")
        if second:
            same = sum(repeated[s["game"],s["turn"]]["swapped"] == s["swapped"] for s in swaps)
            note = (f"<p>对同一组局面再次搜索，{same} / {len(second)} 个局面选中相同站位。"
                    f"第二次模拟胜率变化中位数为 {statistics.median(map(gain,second)):+.1f} 个百分点。"
                    "两次选择不同的局面不宜据此推荐固定换位。</p>")
    def board(units, positions=()):
        items = []
        for i, u in enumerate(units, 1):
            name = escape(names.get(u["card"],u["card"]))
            css = ' class="changed"' if i in positions else ""
            items.append(f'<li{css}><small>{i}</small><b>{name}</b><em>{u["attack"]} / {u["health"]}</em></li>')
        return '<ol>'+''.join(items)+'</ol>'
    def line(label, data):
        a,b,c = [n*100/sum(data) for n in data]
        return f'<div class="bar"><b>{label}</b><div><i style="width:{a}%"></i><i style="width:{b}%"></i></div><span>{a:.1f}%　{b:.1f}%　{c:.1f}%</span></div>'
    examples = []
    for s in sorted(swaps, key=gain, reverse=True):
        row = rounds[s["game"],s["turn"]]
        pos = s["swapped"]
        before = row["mine"]
        after = before.copy()
        if len(pos) == 2:
            i,j = pos[0]-1,pos[1]-1
            after[i],after[j] = before[j],before[i]
            change = f'{pos[0]} ↔ {pos[1]} 号位'
        elif not pos:
            change = "保留原站位"
        else:
            raise ValueError("换位索引无效")
        n,m = sum(s["original"]),sum(s["candidate"])
        check = ""
        again = repeated.get((s["game"],s["turn"]))
        if again:
            other = again["swapped"]
            which = " ↔ ".join(str(int(v)) for v in other) + " 号位" if other else "保留原站位"
            check = (f'<p>第二次搜索选中 {which}，模拟胜率从 {pct(again["original"]):.1f}% '
                     f'变为 {pct(again["candidate"]):.1f}%（{gain(again):+.1f} 个百分点）。</p>')
        examples.append(f"""<details {'open' if not examples else ''}><summary>验证局 {games.index(s["game"])+1}　·　第 {s["turn"]} 回合　·　{change}<strong>{gain(s):+.1f} 个百分点</strong></summary>
          <section><aside>胜　／　平　／　负</aside>
          {line('原站位',s['original'])}{line('候选站位',s['candidate'])}
          <p>初筛 {s["searched"]} 种站位。原站位和候选站位分别完成 {n:,} 和 {m:,} 次独立复算。</p>
          {check}<h4>我方原站位</h4>{board(before,pos)}<h4>我方候选站位</h4>{board(after,pos)}
          <h4>对手阵容保持不变</h4>{board(row['theirs'])}</section></details>""")
    table = []
    for key,title in [('simulator','本地模拟器'),('compact','轻量模型 · 12 个参数'),
                      ('transformer-42','Transformer · 42'),('transformer-43','Transformer · 43'),
                      ('transformer-44','Transformer · 44'),('mean','训练集平均值')]:
        s = scores[key]
        err = '参照值' if key=='simulator' else f"{s['mae']*100:.1f} 个百分点"
        table.append(f"<tr><td>{title}</td><td>{s['correct']} / {s['scored']}</td><td>{s['brier']:.3f}</td><td>{err}</td></tr>")
    def count(rows):
        return f'{len(set(r["game"] for r in rows))} 局 · {len(rows)} 回合'
    certain = sum(max(r["counts"])==sum(r["counts"]) for r in test)
    median = statistics.median(map(gain,swaps)) if swaps else 0
    html = """<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>战棋 AI · 本地对照实验</title><style>
*{box-sizing:border-box}body{margin:0 auto;max-width:1040px;padding:48px 4%;font:15px/1.65 -apple-system,BlinkMacSystemFont,sans-serif;background:#140f1b;color:#f6edf6;font-variant-numeric:tabular-nums}
header{color:#f4c16c;font-size:13px;letter-spacing:2px}h1{font-size:32px;margin:10px 0}h2{font-size:22px;margin-top:36px}h4{margin:18px 0 4px}p,aside,small{color:#c7b6cb}strong{float:right;color:#ffcf7a}details,article{margin:10px 0;background:#241a2e;border:1px solid #48334e;border-radius:12px}article{padding:16px 20px;overflow:auto}summary{padding:15px;cursor:pointer;font-weight:600}section{padding:0 18px 20px}ol{display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:6px;margin:0;padding:0}li{list-style:none;background:#31253b;border-radius:7px;padding:6px 7px;display:flex;flex-direction:column}b{font-size:13px;overflow-wrap:anywhere}li.changed{background:#513148;outline:1px solid #e3a956}em{margin-top:auto;color:#f8c574;font-style:normal}aside{text-align:right;font-size:12px}.bar{display:grid;grid-template-columns:65px 1fr 200px;align-items:center;gap:10px}.bar div{background:#da6b80;display:flex;height:12px;border-radius:4px;overflow:hidden}i{background:#70cfb3}i+i{background:#baa9e5}.bar span{text-align:right;font-size:13px}table{width:100%;border-collapse:collapse;text-align:right;white-space:nowrap}td,th{padding:9px 10px;border-bottom:1px solid #453449}td:first-child,th:first-child{text-align:left}th{font-size:13px;color:#dac6da}tr:nth-child(2) td{color:#ffcf7a}footer{margin-top:30px;color:#c6aeca}
@media(max-width:700px){ol{grid-template-columns:repeat(3,1fr)}strong{float:none;display:block}.bar{grid-template-columns:64px 1fr}.bar span{grid-column:2}body{padding-top:24px}}
</style>""" + f"""
<header>FIRESTONE　/　酒馆战棋　/　离线实验 01</header><h1>模型预测与站位复盘</h1>
<p>训练 {count(train)}　　验证 {count(valid)}　　独立测试 {count(test)}</p>
<h2>对照实际战果</h2><article><table><thead><tr><th>方法</th><th>胜平负猜对次数</th><th>Brier 分数 ↓</th><th>与模拟概率平均误差 ↓</th></tr></thead><tbody>{''.join(table)}</tbody></table>
<p>以最高概率对应的胜、平或负计算命中次数。Brier 分数为三个结果的概率与实际结果之差的平方和，再按回合求平均。两列误差均越低越好。42、43、44 为随机种子。</p>
<p>按时间整局切分。测试集中有 {certain} 个回合的模拟结果全部一致，同一局内的多个回合相互关联。结果仅反映这批单人战绩。</p></article>
<h2>换位后模拟胜率会变多少？</h2>
<p>验证集中选择我方至少两名随从、原模拟最高单项概率低于 95% 的 {len(swaps)} 个局面。枚举原站位和所有单次两两交换，再对原站位和筛出的候选站位分别复算。胜率变化中位数为 {median:+.1f} 个百分点。展开查看阵容。</p>
{note}{''.join(examples)}
<footer>复盘使用战斗时已知的对手快照。对手下一轮可能改变阵容，模拟结果不能当作实战收益承诺。轻量模型不识别站位，换位比较均由本地模拟器完成。</footer></html>"""
    (folder / "report.html").write_text(html,encoding="utf8")


if __name__ == "__main__":
    report(Path(sys.argv[1]),Path(sys.argv[2]),Path(sys.argv[3]) if len(sys.argv) == 4 else None)
