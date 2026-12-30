"""A standalone two-stage replay drill with no external resources."""
import json


def render(build, cases):
    if not cases:
        raise ValueError("no exercises")
    payload = json.dumps(dict(build=build, rows=cases), ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    return PAGE.replace("@DATA@", payload.translate({ord(c): f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"}))


PAGE = r"""<!doctype html>
<html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none';style-src 'unsafe-inline';script-src 'unsafe-inline';base-uri 'none';form-action 'none'">
<title>卖完以后，先做什么？ · 战棋复盘</title>
<style>
:root{color-scheme:dark;--gold:#ffd385;--green:#82dec4;--soft:#d0b8c8;--line:#613d56}
*{box-sizing:border-box}body{background:radial-gradient(ellipse at top left,#361930,transparent 70%),#150f1b;
color:#f9eff5;font:15px/1.6 -apple-system,BlinkMacSystemFont,sans-serif;max-width:1060px;margin:auto;padding:30px 22px}
h1,h2,p{margin:0}h1{font-size:clamp(22px,4vw,30px)}h2{font-size:16px;margin:12px 0 7px}
b,h2{color:var(--gold)}small,.note,footer{font-size:13px;color:var(--soft)}
header,nav,.row,.picks{display:flex;flex-wrap:wrap;align-items:center;gap:10px}
header,nav{justify-content:space-between}nav{margin:24px 0 16px}.grid{display:grid;grid-template-columns:1.35fr 1fr;gap:14px}
article,section{background:#28192a;border:1px solid var(--line);border-radius:14px;padding:19px;min-width:0}
section{margin-top:14px}button,select{max-width:100%;border:1px solid #79536d;padding:8px 12px;font:inherit;border-radius:9px;
background:#41273e;color:inherit;cursor:pointer;overflow-wrap:anywhere}button:hover:enabled{border-color:var(--gold)}
button:disabled{cursor:default;opacity:.48}button:focus-visible,select:focus-visible{outline:3px solid var(--green)}
#phase,#answer,#stats{color:var(--green)}#advance{background:var(--gold);color:#2c1322;font-weight:bold}
#facts{margin-top:6px;font-variant-numeric:tabular-nums}#prompt{font-weight:bold;margin:8px 0 10px}
#cards,#board,#shop{display:flex;flex-wrap:wrap;gap:6px}
#cards button{display:grid;text-align:left;gap:1px}#cards button.selected{background:#36504c;opacity:1;border-color:var(--green)}
.chip{display:inline-block;padding:4px 8px;border-radius:7px;background:#40263d}
.sold{color:var(--gold);border:1px solid var(--gold)}#predict{line-height:1.9;padding:12px 0}
#compare{color:var(--soft);font-size:14px}#answer{font-size:16px;margin-top:12px}#mine{margin-top:10px}
footer{padding:19px 0}#unknown{margin-top:7px}
@media(max-width:720px){body{padding:15px 11px}.grid{grid-template-columns:1fr}article,section{padding:13px}nav{margin-top:16px}}
</style>
<header><div><b>FIRESTONE　/　酒馆战棋</b><h1>卖完以后，先做什么？</h1></div><small id="build"></small></header>
<nav><div class="row"><select id="filter" aria-label="练习范围"></select>
<button id="prev">上一题</button><span id="position"></span><button id="next">下一题</button></div>
<span id="stats"></span></nav>
<div class="grid">
<article>
<strong id="phase"></strong><div id="facts"></div>
<h2>我方场上</h2><div id="board"></div>
<h2>酒馆</h2><div id="shop"></div>
</article>
<article>
<b>本步选择</b><p id="prompt"></p><div id="cards"></div><p id="unknown" class="note"></p>
<p id="mine"></p>
</article>
</div>
<section>
<div class="row"><button id="advance"></button><button id="hint">查看 AI 判断</button></div>
<div id="predict"></div><div id="compare"></div>
<p id="answer"></p></section>
<footer>只比较出手牌和商店操作。商店包括购买、出售、刷新和升本。手牌按卡牌归类，顺序不代表屏幕位置。不能由出牌推断效果已生效。历史选择供复盘，不代表最佳打法。
本页仅在内存保留你的答案，不写入模型。刷新即可重练。</footer>
<script>
"use strict";
const {build,rows}=@DATA@;
const $=id=>document.getElementById(id),states=new Map();
const actions={buy:"购买随从",spell:"购买法术",sell:"出售",refresh:"刷新",upgrade:"升本",play:"出牌"};
const filters=[
 ["卖后两步复盘",r=>r.multi],
 ["出牌或操作商店",r=>r.settled.hand.length>0],
 ["卖前卖后都有选择",r=>r.multi&&r.forecast.hand.length&&r.settled.hand.length],
 ["血甲不超过 15",r=>r.settled.hand.length&&r.settled.life!=null&&r.settled.life<=15],
 ["卖前满场",r=>r.multi&&r.forecast.board.length===7]
];
let list=[],index=0;
function el(tag,text){const a=document.createElement(tag);a.textContent=text;return a}
function chips(id,items,mark){
 const box=$(id);box.replaceChildren();
 if(!items.length)box.textContent="空";
 items.forEach((t,j)=>{const a=el("span",(mark===j?"待卖 · ":"")+t);
 a.className=mark===j?"chip sold":"chip";box.append(a)})
}
function state(){
 const key=list[index],r=rows[key];
 if(!states.has(key))states.set(key,{step:r.multi?0:1,guesses:[],seen:[]});
 const s=states.get(key),n=s.step===0?0:1,m=n?r.settled:r.forecast;
 return {r,s,n,m}
}
function choice(m,j){
 if(j===-1)return "操作商店";
 if(j==null)return "未选";
 return (m.hand[j].unit?"上随从 · ":"用法术 · ")+m.hand[j].name
}
function prediction(m,id){
 const v=m.guesses[id];
 return choice(m,v.p>.5?v.first:-1)+"（出牌倾向 "+Math.round(v.p*100)+"%）"
}
function pick(j){
 const {s,n}=state();
 if(s.step===2||s.seen[n]||s.guesses[n]!==undefined)return;
 s.guesses[n]=j;draw()
}
function draw(){
 const {r,s,n,m}=state(),done=s.step===2,pre=n===0;
 $("position").textContent=(index+1)+" / "+list.length;
 $("prev").disabled=index===0;$("next").disabled=index===list.length-1;
 $("stats").textContent="已复盘 "+list.filter(i=>states.get(i)?.step===2).length+" 题";
 $("phase").textContent=pre?"① 卖出前 · 预测下一步":r.multi?"② 卖出后 · 重新判断":"商店与手牌决策";
 $("facts").textContent="第 "+r.turn+" 回合　"+m.tier+" 本　金币 "+(m.gold??"?")+"　血甲 "+(m.life??"?");
 chips("board",m.board,pre?r.sold:null);chips("shop",m.shop,null);
 $("prompt").textContent=pre?"假设卖出「"+m.board[r.sold]+"」，接下来会做什么？":
  (r.multi?"已卖出「"+r.forecast.board[r.sold]+"」。":"")+"选择你认为会发生的下一步。";
 const box=$("cards");box.replaceChildren();
 function button(label,j,sub){
  const b=el("button",label);if(sub)b.append(el("small",sub));
  b.disabled=done||s.seen[n]||s.guesses[n]!==undefined;
  if(s.guesses[n]===j)b.classList.add("selected");b.onclick=()=>pick(j);box.append(b)
 }
 button("操作商店",-1);
 m.hand.forEach((c,j)=>button(c.name+(c.count>1?" ×"+c.count:""),j,c.unit?"随从":"法术"));
 $("unknown").textContent=pre?"按通常卖出回收 1 金推演。列出原手牌，能否打出仍待确认。":
  (m.waiting.length?"未列入候选的手牌　"+m.waiting.join("、")+"。":"")+
  (m.ambiguous?"手牌与场面有同名对象或选项数量不确定，按卡名核对。":"");
 $("mine").textContent=s.guesses[n]!==undefined?"你的选择　"+choice(m,s.guesses[n]):"";
 $("advance").disabled=done;$("advance").textContent=done?"已揭晓":pre?"查看卖后局面":"揭晓实际操作";
 $("hint").disabled=done||!!s.seen[n];
 $("predict").textContent="";$("compare").textContent="";$("answer").textContent="";
 if(s.seen[n]||done){
   $("predict").textContent="分开训练　"+prediction(m,"split");
   $("compare").textContent="仅看当前局面　"+prediction(m,"plain")+"　·　加入近期操作　"+prediction(m,"memory")+
    "　·　先分随从和法术　"+prediction(m,"typed")+(r.multi?"　·　卖后专项　"+prediction(m,"sale"):"")
 }
 if(done){
  const desc=r.action==="play"?choice(m,r.answer):actions[r.action]+(r.target?" · "+r.target:"");
  const details=["历史操作　"+desc];
  if(s.guesses[1]!==undefined)details.push(s.guesses[1]===r.answer?"你的最终判断相符":"你的最终判断不同");
  if(r.multi){
   details.push("卖前模型　"+prediction(r.forecast,"split"));
   if(s.guesses[0]!==undefined)details.push("你的卖前选择　"+choice(r.forecast,s.guesses[0])+
     (r.prior==null?"（卖前没有这张牌）":s.guesses[0]===r.prior?"（相符）":"（不同）"));
   if(r.newInstance)details.push("这张牌的实例在出售前尚未入手");
  }
  $("answer").textContent=details.join("　/　")
 }
}
function filter(){
 const f=filters[Number($("filter").value)][1];
 list=rows.map((r,i)=>i).filter(i=>f(rows[i]));index=0;draw()
}
$("build").textContent="构建 "+build+" · 本机开发回放";
filters.forEach(([name,f],i)=>{const size=rows.filter(f).length;if(size)$("filter").add(new Option(name+" · "+size,i))});
$("filter").onchange=filter;$("prev").onclick=()=>{if(index>0){index--;draw()}};
$("next").onclick=()=>{if(index+1<list.length){index++;draw()}};
$("advance").onclick=()=>{const {s}=state();if(s.step<2){s.step++;draw()}};
$("hint").onclick=()=>{const {s,n}=state();s.seen[n]=true;draw()};filter();
</script></html>"""
