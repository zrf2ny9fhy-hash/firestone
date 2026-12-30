"""Blind, per-session positioning practice. Only frozen choices have audit scores."""
import json

from position_policy import candidates, precedence, preserves, scenarios, vector


def render(metrics, cases, models, games, groups, cards):
    by_group = {g.group:g for g in games}
    rows = []
    for row in cases:
        game = by_group[groups[row["fold"]-1]]
        start = scenarios(game.boards[row["turn"]])[row["scenario"]]
        edges = precedence(start,cards)
        choices = [dict(order=o, x=vector(start,o,cards),safe=preserves(o,edges)) for o in candidates(start)]
        badges = (("golden","金色"),("reborn","复生"),("windfury","风怒"),
                   ("venom","烈毒"),("poison","剧毒"),("stealth","潜行"))
        extra = [[name for flag,name in badges if u.get(flag)] for u in start.mine.units]
        rows.append(dict(row, choices=choices, extra=extra, edges=sorted((i,j) for i,j in edges if i<j)))
    data = dict(rows=rows, models=models, build=metrics["build"], budget=metrics["budgets"]["audit"])
    raw = json.dumps(data,allow_nan=False,ensure_ascii=False,separators=(",",":"))
    escaped = raw.translate({ord(c):f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"})
    return PAGE.replace("__DATA__",escaped)


PAGE = r"""<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>酒馆战棋 · 站位共训</title>
<style>
:root{color-scheme:dark;--gold:#ffcc78;--mint:#91e9c4;--ink:#fff5ea;--muted:#cfbfd1;--edge:#543e58}
*{box-sizing:border-box}body{margin:0;background:linear-gradient(115deg,#281725,#141321 75%);color:var(--ink);
font:15px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;min-height:100vh}
main{max-width:1080px;margin:auto;padding:32px 24px 54px}
h1,h2,p{margin:0}h1{font-size:29px;letter-spacing:1px}h2{font-size:16px;margin-bottom:8px;color:var(--gold)}
header,.bar,nav{display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap}
nav{justify-content:flex-start}section{background:#2e2032;padding:20px;margin:16px 0;border-radius:15px;border:1px solid var(--edge)}
small,.muted,footer{color:var(--muted);font-size:13px}.gold{color:var(--gold)}strong{color:var(--mint)}
button,select,input{border:1px solid #765875;border-radius:8px;background:#3c2b41;padding:9px 13px;font:inherit;line-height:1.35;color:var(--ink)}
input{width:165px}button,select{cursor:pointer}button:disabled{opacity:.44;cursor:default}button:hover:not(:disabled){border-color:var(--gold)}
button.primary{background:var(--gold);color:#281725;font-weight:600}
#board{display:grid;grid-template-columns:repeat(auto-fit,minmax(102px,1fr));gap:9px;margin:14px 0}
#board button{display:flex;align-items:center;flex-direction:column;text-align:center;justify-content:space-between;
padding:10px 5px;gap:7px;background:#201a2c;min-height:143px}
#board .chosen{background:#50303b;border:2px solid var(--gold)}#board b{font-size:17px}
#board span{font-size:12px;color:var(--gold)}.unitname{font-size:14px;max-width:10em}
#preview{padding:12px 0}#status{min-height:24px;margin-top:8px}
table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums;margin:14px 0}
th,td{text-align:right;padding:9px 6px;border-bottom:1px solid var(--edge)}
th{font-size:13px;color:var(--muted)}td:first-child,th:first-child{text-align:left}
@media(max-width:680px){main{padding:18px 10px}section{padding:12px}body,button{font-size:13px}
#board{grid-template-columns:repeat(auto-fit,minmax(78px,1fr))}th,td{font-size:12px;padding:7px 2px}}
</style></head>
<body><main>
<header><div><small class="gold">酒馆战棋　/　离线练习</small><h1>这轮，谁先上？</h1></div>
<div><small id="build"></small><nav><select aria-label="选择血甲" id="scenario"><option value="observed">原血甲</option><option value="five">压力测试 · 5 血甲</option></select>
<button id="prev">上一题</button><select id="question" aria-label="选择局面"></select><button id="next">下一题</button></nav></div></header>
<section><div class="bar"><h2 id="title"></h2><strong id="vitals"></strong></div>
<p class="muted">下方是原站位。点两个位置，或输入「1 换 3」。每题只换一次，也可以保留原位。</p>
<div id="board"></div>
<div class="bar"><nav><button id="hold">保留原位</button><input id="cmd" aria-label="换位指令" placeholder="例　1 换 3" maxlength="32"><button id="parse">预览指令</button></nav>
<strong id="preview" aria-live="polite"></strong></div>
<nav><button class="primary" id="teach">确认并学习</button><button id="undo">撤销最近指导</button><small id="count"></small></nav>
<div id="status" role="status"></div></section>
<section><div class="bar"><h2>AI 的选择</h2><button id="reveal">揭晓当轮模拟</button></div>
<p id="model"></p><p class="muted" id="rule"></p><p class="muted" id="screen"></p><p id="personal"></p>
<div id="answer" hidden></div></section>
<footer>每次指导仅在此页临时调整排序，可撤销。关闭或刷新即清空。不会改动客户端或历史成绩。揭晓后同一局面的两种血甲均停止接收指导。</footer>
</main><script type="application/json" id="data">__DATA__</script>
<script>
'use strict';
const $=id=>document.getElementById(id),{rows,models,build,budget}=JSON.parse($('data').textContent);
const texts={keep:'模型选择原位',risk:'旧对手模拟中，至少一次出局风险升高',insufficient:'可对照的历史对手不足两局',
disagree:'不同对手下，换位收益不一致',small:'预估改善幅度过小',swap:'换位通过历史对手复核'};
const title={keep:'原站位',attack:'高攻前置',raw:'无顺序限制',model:'保留触发顺序',screened:'复核后'};
const node=(tag,str)=>{const n=document.createElement(tag);n.textContent=str;return n};
const pair=o=>o.map((a,i)=>a===i?0:i+1).filter(Boolean);
const explain=o=>pair(o).length?pair(o).join(' ↔ ')+' 位':'保留原位';
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0);
const key=r=>r.fold+'-'+r.turn, identity=r=>key(r)+'-'+r.scenario;
let row,first=null,selected=null,subset=[],index=0;
const seen=new Set(),lessons=[];
function ranked(){
  const base=models[row.fold-1].weights;
  const w=base.map((v,j)=>v+lessons.reduce((s,l)=>s+l.delta[j],0));
  return row.choices.map((c,i)=>({i,x:c.x,score:dot(c.x,w)})).filter(c=>row.choices[c.i].safe)
    .sort((a,b)=>b.score-a.score||a.i-b.i)
}
function update(){
  const locked=seen.has(key(row)),taught=lessons.some(l=>l.id===identity(row));
  const invalid=selected!==null&&!row.choices[selected].safe;
  $('teach').disabled=locked||taught||selected===null||invalid||ranked().length<2;
  $('undo').disabled=!lessons.length;
  $('count').textContent='本页已指导 '+lessons.length+' 次';
  const broken=invalid&&row.edges.find(([i,j])=>row.choices[selected].order.indexOf(i)>row.choices[selected].order.indexOf(j));
  $('preview').textContent=broken?'保留 '+(broken[0]+1)+' 号在 '+(broken[1]+1)+' 号之前，本次换位不参与学习':ranked().length<2?'无可比较的安全换位':
     selected!==null?'你的选择　'+explain(row.choices[selected].order):
     first===null?'等待选择':'已选第 '+(first+1)+' 位，请再选一位';
  $('personal').textContent='当前练习偏好　'+explain(row.choices[ranked()[0].i].order);
  Array.from($('board').children).forEach((b,i)=>{
    const on=first===i||(selected!==null&&row.choices[selected].order[i]!==i);
    b.className=on?'chosen':'';b.setAttribute('aria-pressed',String(on))
  });
}
function select(i,j){
  first=null;selected=null;$('status').textContent='';
  if(i===null)selected=0;
  else if(i!==j&&i>=0&&j>=0&&i<row.units.length&&j<row.units.length)
    selected=row.choices.findIndex(c=>c.order[i]===j);
  else $('status').textContent='请指定场上两个不同的位置。';
  update()
}
function parse(){
  const s=$('cmd').value.trim();
  if(/^(保留|原位|保留原位|不换)$/.test(s))return select(null);
  const match=s.match(/^第?([1-7])位?\s*(?:与|和|换|交换|↔|、|,|，|\s)\s*第?([1-7])位?(?:交换|互换)?$/);
  if(match)return select(+match[1]-1,+match[2]-1);
  first=null;selected=null;$('status').textContent='请输入「1 换 3」或「保留」。';update()
}
function teach(){
  if($('teach').disabled)return;
  const order=ranked(),chosen=order.find(c=>c.i===selected),against=order.find(c=>c.i!==selected);
  const d=chosen.x.map((x,i)=>x-against.x[i]),norm=dot(d,d);
  if(norm<1e-10){$('status').textContent='两个方案的特征相同，未调整偏好。';return}
  // Passive-aggressive pairwise update with a bounded step, separate from audit scores.
  const step=Math.min(.3,Math.max(0,.05+against.score-chosen.score)/norm);
  if(!step){$('status').textContent='模型已明显偏向此方案，无需更新。';return}
  lessons.push({id:identity(row),delta:d.map(v=>v*step)});
  $('status').textContent='已学习本题选择。切换其他题目可以查看偏好变化。';update()
}
function reveal(){
  const box=$('answer');box.hidden=false;box.replaceChildren();
  seen.add(key(row));$('reveal').disabled=true;$('status').textContent='此局面已揭晓，不能再作为指导题。';update();
  if(!row.scores){box.append(node('p','当轮对手信息不完整，跳过计分。'));return}
  const table=node('table',''),pct=x=>(x*100).toFixed(1)+'%';
  function line(tag,values){const tr=node('tr','');values.forEach(s=>tr.append(node(tag,s)));table.append(tr)}
  line('th',['方案','位置','胜率','平均掉血','出局率']);
  for(const [k,v] of Object.entries(row.scores))
    line('td',[title[k],explain(row.orders[k]),pct(v.wins),v.taken.toFixed(2),pct(v.deaths)]);
  box.append(table,node('small','冻结方案后，每种不同站位独立模拟 '+budget+' 次。只比较当轮战力，未模拟个人新选方案。'))
}
function show(){
  row=subset[index];first=null;selected=null;
  $('question').value=String(index);$('prev').disabled=index===0;$('next').disabled=index===subset.length-1;
  $('title').textContent='第 '+row.fold+' 组　·　第 '+row.turn+' 回合';
  $('vitals').textContent=(row.scenario==='five'?'假设血甲 ':'原血甲 ')+row.life+'　/　伤害上限 '+(row.cap||'无');
  $('board').replaceChildren();$('cmd').value='';$('status').textContent='';
  row.units.forEach((u,i)=>{
    const b=node('button',''),name=node('div',u.name);name.className='unitname';
    b.append(node('span',String(i+1)+' 号位'),name,node('b',u.attack+' / '+u.health),
        node('small',[u.shield?'圣盾':'',u.taunt?'嘲讽':'',...row.extra[i]].filter(Boolean).join(' · ')||'　'));
    b.onclick=()=>{if(first===null){first=i;selected=null;$('status').textContent='';update()}else select(first,i)};
    $('board').append(b)
  });
  $('model').textContent='无顺序限制　'+explain(row.orders.raw)+'　　保留触发顺序　'+explain(row.orders.model)+'　　复核后　'+explain(row.orders.screened);
  const limits=row.edges.map(([i,j])=>(i+1)+' 号先于 '+(j+1)+' 号');
  $('rule').textContent=limits.length?'站位假设　'+limits.join('，')+'。战斗中实际触发顺序仍会变化。':'';
  $('screen').textContent=texts[row.gate]+'。对照历史对手 '+row.checks.length+' 局。';
  $('answer').hidden=true;$('answer').replaceChildren();$('reveal').disabled=false;
  if(seen.has(key(row)))$('status').textContent='该局面已揭晓，指导已锁定。';
  update()
}
function load(){
  subset=rows.filter(r=>r.scenario===$('scenario').value);$('question').replaceChildren();
  subset.forEach((r,i)=>{const o=node('option','组 '+r.fold+' · T'+r.turn);o.value=String(i);$('question').append(o)});
  if(subset.length)show()
}
$('build').textContent='构建 '+build+'　·　模拟器 2.1.7';
$('scenario').onchange=load;$('question').onchange=()=>{index=+$('question').value;show()};
$('prev').onclick=()=>{index--;show()};$('next').onclick=()=>{index++;show()};
$('cmd').oninput=()=>{first=null;selected=null;update()};$('cmd').onkeydown=e=>{if(e.key==='Enter')parse()};
$('parse').onclick=parse;$('hold').onclick=()=>select(null);$('teach').onclick=teach;
$('undo').onclick=()=>{lessons.pop();$('status').textContent='已撤销最近一次指导。';update()};
$('reveal').onclick=reveal;load();
</script></body></html>"""
