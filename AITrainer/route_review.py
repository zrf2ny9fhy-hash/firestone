"""Private, standalone comparison of legal first actions and hypothetical sale continuations."""
import json


def render(build, examples):
    fields = "fold turn tier gold hand board shop old new actual sold follow target bought".split()
    route_keys = "action sold follow target cost left assumed".split()
    evidence_keys = "kind previousCost cost gold board".split()
    idea_keys = "name target need supported replace cost order decision high low trial".split()
    rows = []
    for example in examples:
        row = {k: example[k] for k in fields}
        row["routes"] = [{k: route[k] for k in route_keys} for route in example["routes"]]
        if "strategic" in example:
            alt, outlook = example["strategic"], example["outlook"]
            row["strategy"] = dict(new=alt["new"], routes=[{k: r[k] for k in route_keys} for r in alt["routes"]])
            row["outlook"] = {k: outlook[k] for k in ("health", "armor", "life", "positions")}
            row["outlook"]["ideas"] = [{k: idea[k] for k in idea_keys} for idea in outlook["ideas"]]
        facts = example.get("evidence")
        row["evidence"] = {k: facts.get(k) for k in evidence_keys} if facts else None
        rows.append(row)
    payload = json.dumps(dict(build=build, rows=rows), ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    safe = payload.translate({ord(c): f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"})
    return PAGE.replace("__PAYLOAD__", safe)


PAGE = """<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>酒馆战棋 · 转型与站位复盘</title>
<style>
:root{color-scheme:dark;--gold:#ffd18c;--mint:#92e6c8;--muted:#d6bbcd;--edge:#60405e}
*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at top left,#492242,transparent 78%),#1a101f;
color:#fff2e9;font:15px/1.55 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;font-variant-numeric:tabular-nums;min-height:100vh}
main{width:min(1050px,94%);margin:auto;padding:24px 0;overflow-wrap:anywhere}
p,h1,h2{margin:0}p,small,footer{color:var(--muted)}small,footer{font-size:13px}h1{font-size:clamp(24px,4vw,32px)}h2{font-size:16px}
nav,.flex,.bar,.cards{display:flex;gap:8px;align-items:center;flex-wrap:wrap}
.bar{justify-content:space-between}nav{margin:16px 0 10px}
button{padding:6px 14px;border:1px solid #8d5881;font:inherit;color:inherit;border-radius:8px;background:#472540;cursor:pointer}
button:hover:enabled{border-color:var(--gold)}button:focus-visible{outline:3px solid var(--mint);outline-offset:2px}
button:disabled{cursor:default;opacity:.4}button[aria-pressed=true],#reveal{color:#291526;background:var(--gold);font-weight:700}
.grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px}
.grid>div,article,section{border:1px solid var(--edge);border-radius:12px;padding:12px 16px;background:#311c33}
.grid b{display:block;color:var(--gold);font-size:clamp(18px,3vw,24px)}#newScore,#verdict{color:var(--mint)}
#pager{margin:16px 0 10px}.cards{margin-top:8px}.cards span{background:#492846;padding:4px 8px;border-radius:6px;font-size:14px}
.cards b{color:var(--gold);margin-right:6px}.pair{grid-template-columns:repeat(2,minmax(0,1fr));margin:10px 0}
.pair strong{display:block;color:var(--gold);font-size:17px;margin:4px 0}.pair article:first-child strong{color:var(--mint)}
#routes{list-style:none;margin:6px 0 0;padding:0}
li{display:grid;grid-template-columns:3fr 2fr 2fr 60px;align-items:center;gap:10px;padding:6px 0;border-top:1px solid var(--edge)}
li.selected{color:var(--gold)}li b{text-align:right}progress{width:100%;height:9px;accent-color:var(--gold)}
label{cursor:pointer}input{accent-color:var(--gold);width:17px;height:17px;margin:0}#rules{margin:16px 0 0}
select{font:inherit;background:#472540;color:inherit;border:1px solid #8d5881;border-radius:8px;padding:5px}
details{background:#26172c;border:1px solid var(--edge);border-radius:10px;margin-top:10px;padding:10px 14px}
summary{cursor:pointer;color:var(--gold)}#notes strong{display:block;color:var(--mint);margin-top:8px}
#notes p{margin-bottom:4px}
#result{margin-top:10px;background:#211325}#result>div{flex:1;min-width:min(350px,100%)}
#empty,footer{margin-top:14px}[hidden]{display:none!important}
@media(max-width:650px){main{padding-top:12px}.grid{gap:5px}.grid>div{padding:6px}.grid small{font-size:12px}.grid b{font-size:16px}
.pair{grid-template-columns:1fr}article,section{padding:10px}button{font-size:14px;padding:6px 9px}
li{grid-template-columns:2fr 1fr 56px;gap:4px}li small{grid-row:2;grid-column:1/-1}.cards{gap:5px}}
</style></head><body><main>
<header class="bar"><h1>酒馆战棋 · 转型与站位复盘</h1><small id="build"></small></header>
<p>对照两个模型能否猜中玩家的第一步。误卖指玩家没卖、模型选卖，漏卖则相反。命中率不代表胜率。</p>
<div class="bar" id="rules"><label class="flex">实验模型<select id="variant"><option value="strategy">路线＋血甲与流派</option><option value="plain">仅路线</option></select></label>
<label class="flex"><input type="checkbox" id="cautious">出售概率超过 50% 才卖</label>
<small id="tradeoffs" aria-live="polite"></small></div>
<nav aria-label="筛选决策">
<button data-filter="all">全部</button><button data-filter="gain">改对</button><button data-filter="loss">改错</button>
<button data-filter="falseSell">误卖</button><button data-filter="missSell">漏卖</button><button data-filter="buy">实际卖后买随从</button>
<button data-filter="core">出现核心</button><button data-filter="trial">补强或试转</button><button data-filter="low">低血甲</button>
<button data-filter="formation">场上站位</button>
<button data-filter="wrongTarget">买错随从</button>
</nav>
<div class="grid" aria-live="polite">
<div><small>原模型首选命中</small><b id="oldScore"></b></div><div><small>实验模型首选命中</small><b id="newScore"></b></div>
<div><small>实验模型卖买全中</small><b id="complete"></b></div></div>
<p id="buyScore"></p><p id="empty" hidden>当前筛选下没有记录。</p><div id="detail">
<div id="pager" class="bar"><span id="position" aria-live="polite"></span>
<div class="flex"><button id="prev">← 上一条</button><button id="next">下一条 →</button></div></div>
<section><h2 id="context"></h2><div id="board" class="cards"></div><div id="shop" class="cards"></div></section>
<details id="directions" open><summary id="risk"></summary><div id="notes"></div>
<small>规则推演独立于模型概率。血甲为生命加护甲。≤15 先保战力，≥26 放宽试转条件，中间档要求更多配合。只按当前卡面和顺序提示，需核实临时效果。没有下一战伤害预测。</small></details>
<div class="grid pair"><article><h2>保留场上随从 · 首选</h2><div id="keep"></div></article>
<article><h2>假设卖出 · 后续推演</h2><div id="sell"></div></article></div>
<section><div class="bar"><h2>按实验模型概率排序 · 金色为首选</h2><span id="picks"></span></div>
<ol id="routes"></ol>
<small>每类动作展示一个方案。卖牌假设获得 1 金、商店不变，卖位和后续动作都需核实。切换规则只改变首选，概率保持不变。</small></section>
<section class="bar" id="result"><div aria-live="polite"><strong id="answer"></strong><p id="verdict"></p><p id="evidence"></p></div>
<button id="reveal">揭晓实际动作</button></section></div>
<footer>本地离线复盘 · 统计随筛选更新。卖买完整命中要求首选出售、卖谁、接着买随从及买谁全部一致。槽位从左向右编号。</footer>
<noscript>请在本地浏览器中启用 JavaScript 查看对照。</noscript>
</main><script type="application/json" id="data">__PAYLOAD__</script>
<script>
'use strict';
const $=id=>document.getElementById(id),{build,rows:source}=JSON.parse($('data').textContent);
let rows=[];
function variant(){
 rows=source.map(x=>$('variant').value==='strategy'&&x.strategy?{...x,...x.strategy}:x);
}
variant();
$('build').textContent='游戏构建号 '+build;
const names=['买随从','买法术','出售','刷新','升级'],pick=p=>p.indexOf(Math.max(...p));
function selected(x){
 if(!$('cautious').checked||x.new[2]>.5)return pick(x.new);
 return [0,1,3,4].reduce((i,j)=>x.new[j]>x.new[i]?j:i);
}
const pct=p=>(100*p).toFixed(1)+'%',hit=(x,key)=>(key==='new'?selected(x):pick(x.old))===x.actual;
const boughtRight=x=>x.actual===0&&selected(x)===0&&x.bought!=null&&x.routes.some(r=>r.action===0&&r.target===x.bought);
const filters={all:()=>true,gain:x=>!hit(x,'old')&&hit(x,'new'),loss:x=>hit(x,'old')&&!hit(x,'new'),
 core:x=>!!x.outlook?.ideas.length,trial:x=>x.outlook?.ideas.some(q=>q.trial),
 low:x=>x.outlook?.life!=null&&x.outlook.life<=15,formation:x=>!!x.outlook?.positions.length,
 wrongTarget:x=>x.actual===0&&selected(x)===0&&x.bought!=null&&!boughtRight(x),
 falseSell:x=>selected(x)===2&&x.actual!==2,missSell:x=>selected(x)!==2&&x.actual===2,buy:x=>x.actual===2&&x.follow===0};
const sale=x=>x.routes.find(r=>r.action===2);
function complete(x){
 const r=sale(x);
 return filters.buy(x)&&hit(x,'new')&&r&&r.follow===0&&x.sold!=null&&x.sold===r.sold&&x.target!=null&&x.target===r.target;
}
let list=[],index=0,shown=false;
function tag(type,text){const e=document.createElement(type);e.textContent=text;return e}
function cards(id,label,items){
 const box=$(id);box.replaceChildren(tag('strong',label));
 if(!items.length)box.append('空');
 items.forEach((name,i)=>{const t=document.createElement('span');t.append(tag('b',i+1),name);box.append(t)});
}
const slot=(items,i)=>i!=null&&items[i]!=null?'第 '+(i+1)+' 位「'+items[i]+'」':'目标未知';
function describe(x,r){
 if(r.action===0)return '买商店'+slot(x.shop,r.target);
 if(r.action!==2)return names[r.action];
 const next=r.follow==null?'下步未知':r.follow===0?'买原商店'+slot(x.shop,r.target):names[r.follow];
 return '卖场上'+slot(x.board,r.sold)+' → '+next;
}
const money=(n,estimate)=>n==null?'未知':(estimate?'约 ':'')+n+' 金';
const budget=r=>'花费 '+money(r.cost,r.assumed)+' · 余 '+money(r.left,r.assumed||r.action===2);
function plan(id,x,r){
 const el=$(id);el.replaceChildren();
 if(!r){el.textContent='当前无此选项';return}
 el.append(tag('strong',describe(x,r)),tag('span',budget(r)));
}
function direction(x){
 const o=x.outlook,notes=$('notes');notes.replaceChildren();
 $('directions').hidden=!o;
 if(!o)return;
 $('risk').textContent='生命 '+(o.health??'未知')+' ＋ 护甲 '+(o.armor??'未知')+'　·　'+
 (o.life==null?'信息不足':o.life<=15?'优先稳住本轮':o.life>=26?'可考虑提前转型':'先确认配合')+'　·　站位与转型';
 if(!o.ideas.length&&!o.positions.length)notes.append(tag('p','当前没有匹配的核心牌。先比较即时战力和预算。'));
 for(const s of o.positions)notes.append(tag('p',s));
 for(const q of o.ideas){
  notes.append(tag('strong',q.name+' · 商店'+slot(x.shop,q.target)+' · '+q.decision),
   tag('p','条件　'+q.need+'。'+(q.supported?'发现相关配合。':'场上配合未确认。')+'标价 '+money(q.cost,false)+
    (q.replace!=null?'。可比较替换场上'+slot(x.board,q.replace)+'的代价。':'。')),
   tag('p','若上场　'+q.order),tag('p','同一局面　血甲 30 时'+q.high+'　/　血甲 10 时'+q.low));
 }
}
function answer(){
 const x=list[index],e=shown&&x.evidence;
 $('reveal').textContent=shown?'隐藏实际动作':'揭晓实际动作';
 $('answer').textContent=shown?'实际选择　'+describe(x,{...x,action:x.actual,target:x.actual===0?x.bought:x.target}):'实际动作已隐藏';
 const verdict=['原模型','实验模型'].map((s,i)=>s+(hit(x,i?'new':'old')?'首选命中':'首选未命中'));
 if(x.actual===0&&selected(x)===0)verdict.push(boughtRight(x)?'买入目标一致':'买入目标不一致');
 if(filters.buy(x))verdict.push(complete(x)?'实验模型卖买全中':'实验模型卖买未全中');
 $('verdict').textContent=shown?verdict.join(' · '):'';
 const note=e&&e.kind==='exact'?'卖后刚好够买。':e&&e.kind==='offered'?'卖前可买，标价 '+money(e.previousCost,false)+'。':'';
 $('evidence').textContent=e?'金币 '+(x.gold??'未知')+' → '+(e.gold??'未知')+'，场上 '+x.board.length+' → '+(e.board??'未知')+' 个随从，卖后标价 '+money(e.cost,false)+'。'+note:'';
}
function show(){
 const x=list[index];$('detail').hidden=!x;$('empty').hidden=!!x;
 $('prev').disabled=!index;$('next').disabled=index+1>=list.length;
 if(!x)return;
 $('position').textContent='第 '+(index+1)+' / '+list.length+' 条　·　分组 '+x.fold;
 $('context').textContent='第 '+x.turn+' 回合　酒馆 '+x.tier+' 级　金币 '+(x.gold??'未知')+'　手牌 '+x.hand;
 cards('board','场上',x.board);cards('shop','商店',x.shop);
 direction(x);
 const ranked=x.routes.slice().sort((a,b)=>x.new[b.action]-x.new[a.action]||a.action-b.action);
 plan('keep',x,ranked.find(r=>r.action!==2));plan('sell',x,sale(x));
 $('picks').textContent='原模型 '+names[pick(x.old)]+' → 实验模型 '+names[selected(x)];
 $('routes').replaceChildren();
 for(const r of ranked){
  const li=document.createElement('li'),p=document.createElement('progress');
  p.max=1;p.value=x.new[r.action];p.setAttribute('aria-label',names[r.action]+'首选概率');
  li.classList.toggle('selected',r.action===selected(x));
  li.append(tag('strong',describe(x,r)),tag('small',budget(r)),p,tag('b',pct(p.value)));
  $('routes').append(li);
 }
 shown=false;answer();
}
const buttons=document.querySelectorAll('[data-filter]');
function filter(key,keep){
 list=rows.filter(filters[key]);index=Math.max(0,list.indexOf(keep));
 $('tradeoffs').textContent='实验模型全部 '+rows.length+' 条 · 误卖 '+rows.filter(filters.falseSell).length+' · 漏卖 '+rows.filter(filters.missSell).length;
 buttons.forEach(b=>{
  b.setAttribute('aria-pressed',String(b.dataset.filter===key));
  b.dataset.label??=b.textContent;
  b.textContent=b.dataset.label+' '+rows.filter(filters[b.dataset.filter]).length;
 });
 for(const name of ['old','new']){
  const n=list.filter(x=>hit(x,name)).length;
  $(name+'Score').textContent=list.length?n+' / '+list.length+' · '+pct(n/list.length):'—';
 }
 const buys=list.filter(filters.buy);
 const direct=list.filter(x=>x.actual===0);
 $('buyScore').textContent=direct.length?'实际买随从 '+direct.length+' 次，实验模型猜中购买动作 '+direct.filter(x=>selected(x)===0).length+' 次，连同目标一起猜中 '+direct.filter(boughtRight).length+' 次。':'';
 $('complete').textContent=buys.length?buys.filter(complete).length+' / '+buys.length:'—';
 show();
}
buttons.forEach(b=>b.onclick=()=>filter(b.dataset.filter));
$('cautious').onchange=()=>filter(document.querySelector('[data-filter][aria-pressed=true]').dataset.filter,list[index]);
$('variant').onchange=()=>{
 const at=rows.indexOf(list[index]);variant();
 filter(document.querySelector('[data-filter][aria-pressed=true]').dataset.filter,rows[at]);
};
$('prev').onclick=()=>{if(index>0){index--;show()}};
$('next').onclick=()=>{if(index+1<list.length){index++;show()}};
$('reveal').onclick=()=>{shown=!shown;answer()};
filter('all');
</script></body></html>"""
