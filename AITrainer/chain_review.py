"""Offline comparison of action selection and conditional sell plans."""
import json


def render(build, examples):
    fields = "fold turn tier gold hand streak board shop base policy actual sold follow target recheck canRefresh".split()
    rows = []
    for example in examples:
        row = {key: example[key] for key in fields}
        facts = example["evidence"]
        row["evidence"] = None if facts is None else {
            key: facts[key] for key in ("kind", "previousCost", "cost", "gold", "board")}
        plan = example["plan"]
        row["plan"] = None if plan is None else {key: plan[key] for key in ("sold", "follow", "target")}
        rows.append(row)
    payload = json.dumps(dict(build=build, rows=rows), ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    payload = payload.translate({ord(c): f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"})
    return _PAGE.replace("__DATA__", payload)


_PAGE = """<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>酒馆战棋 · 连续运营复盘</title>
<style>
:root{color-scheme:dark;--gold:#ffca79;--muted:#d2b8c9;--line:#603751;--jade:#94e4c3}
*{box-sizing:border-box}body{margin:0;color:#fff0e2;background:radial-gradient(ellipse at top left,#44213a,transparent 75%),#180e18;
font:15px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;font-variant-numeric:tabular-nums}
main{width:min(1060px,94%);margin:26px auto 42px;overflow-wrap:anywhere}
h1,h2,p{margin:0}h1{font-size:clamp(24px,4vw,34px)}h2{font-size:17px}
small,p,footer{color:var(--muted)}small,footer{font-size:13px}
.flex,nav,.cards{display:flex;align-items:center;flex-wrap:wrap;gap:8px}
.flex{justify-content:space-between}
button{font:inherit;font-weight:500;color:inherit;background:#492341;border:1px solid #835075;border-radius:8px;padding:7px 14px;cursor:pointer}
button:focus-visible{outline:3px solid var(--gold);outline-offset:3px}button:enabled:hover{border-color:var(--gold)}
button:disabled{opacity:.35;cursor:default}button[aria-pressed=true],#reveal{color:#2c1422;background:var(--gold);font-weight:700}
nav{margin:18px 0 12px}
.metrics,.pair{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px}
.metrics div,section,article{background:#311b2d;border-radius:12px;border:1px solid var(--line);padding:14px 18px}
.metrics b{display:block;font-size:clamp(18px,3vw,25px);color:var(--gold)}
#policyScore,#policy .pick{color:var(--jade)}
#pager{margin:16px 0 10px}#context{font-size:16px}
.zone{display:grid;grid-template-columns:48px 1fr;gap:8px;align-items:center;margin-top:12px}
.cards span{background:#49253e;border:1px solid #69405b;padding:6px 10px;border-radius:7px}
.cards b{color:var(--gold);margin-right:7px}
.pair{grid-template-columns:1fr 1fr;margin:12px 0}
.pick{color:var(--gold);font-size:22px;margin:4px 0;font-weight:700}
#plan{font-size:17px;color:var(--gold);margin:7px 0}
#answerBox{margin:12px 0;background:#211321}
#verdict{color:var(--jade)}
#empty{padding:24px 0}footer{margin-top:14px}
[hidden]{display:none!important}
@media(max-width:620px){.pair{grid-template-columns:1fr}.metrics{gap:5px}.metrics div{padding:9px}
.metrics small{font-size:12px}.metrics b{font-size:16px}button{padding:6px 9px;font-size:14px}
section,article{padding:12px}.cards span{font-size:14px;padding:4px 7px}.zone{grid-template-columns:38px 1fr}}
</style></head>
<body><main>
<header class="flex"><h1>酒馆战棋 · 连续运营复盘</h1><small id="build"></small></header>
<p>先比较两个模型现在会做什么，再看卖牌后的推演。每条记录都有多种可选动作。</p>
<nav aria-label="筛选决策">
<button data-filter="all">全部多选</button><button data-filter="sell">卖出后续可核对</button>
<button data-filter="buy">卖出后买随从</button><button data-filter="refresh">刚刷新且可再刷</button>
<button data-filter="diff">模型分歧</button><button data-filter="changed">卖后改选</button></nav>
<div class="metrics" aria-live="polite">
<div><small>基线动作命中</small><b id="baseScore"></b></div>
<div><small>分开训练后动作命中</small><b id="policyScore"></b></div>
<div><small>卖后可核对 / 总样本</small><b id="coverage"></b></div></div>
<p id="recheck"></p>
<p id="complete"></p>
<p id="empty" hidden>当前筛选下没有记录。</p>
<div id="detail">
<div id="pager" class="flex"><span id="position" aria-live="polite"></span>
<div class="flex"><button id="prev">← 上一条</button><button id="next">下一条 →</button></div></div>
<section><h2 id="context"></h2>
<div class="zone"><strong>场上</strong><div id="board" class="cards"></div></div>
<div class="zone"><strong>商店</strong><div id="shop" class="cards"></div></div></section>
<div class="pair"><article id="base"><h2>基线模型 · 现在首选</h2><div class="pick"></div><p></p></article>
<article id="policy"><h2>分开训练 · 现在首选</h2><div class="pick"></div><p></p></article></div>
<section><h2>条件推演 · 假设现在卖</h2><div id="plan"></div>
<small>假设卖出得 1 金，商店不变。卖后可能出现特殊效果或费用变化，需要重新确认。槽位按本页显示顺序编号。</small></section>
<section id="answerBox" class="flex"><div aria-live="polite"><strong id="answer"></strong><p id="verdict"></p><p id="comparison"></p><p id="evidence"></p></div>
<button id="reveal">揭晓实际动作</button></section>
</div>
<footer>本地离线复盘 · 命中按首选动作类型统计，无法推断胜率。可核对链路仅统计实际卖出且下步已知的记录。</footer>
<noscript>请启用 JavaScript 查看本地交互复盘。</noscript></main>
<script id="data" type="application/json">__DATA__</script>
<script>
'use strict';
const $=id=>document.getElementById(id);
const {build,rows}=JSON.parse($('data').textContent);
$('build').textContent='游戏构建号 '+build;
const names=['买随从','买法术','出售','刷新','升级'];
const pick=scores=>scores.indexOf(Math.max(...scores));
const pct=n=>(n*100).toFixed(1)+'%';
const chain=x=>x.actual===2 && x.follow!=null;
const filters={all:()=>true,sell:chain,buy:x=>chain(x)&&x.follow===0,
  refresh:x=>x.streak>0&&x.canRefresh,diff:x=>pick(x.base)!==pick(x.policy),
  changed:x=>x.plan&&x.recheck!=null&&x.plan.follow!==x.recheck};
let list=[],index=0,shown=false;
function cards(id,items){
  const box=$(id);box.replaceChildren();
  if(!items.length)box.textContent='空';
  items.forEach((name,i)=>{
    const token=document.createElement('span'),slot=document.createElement('b');
    slot.textContent=i+1;token.append(slot,document.createTextNode(name));box.append(token);
  });
}
function model(id,scores){
  const first=pick(scores),el=$(id);
  el.querySelector('.pick').textContent=names[first]+'　'+pct(scores[first]);
  const others=scores.map((_,i)=>i).filter(i=>i!==first&&scores[i]>0).sort((a,b)=>scores[b]-scores[a]);
  el.querySelector('p').textContent=others.map(i=>names[i]+' '+pct(scores[i])).join(' · ');
}
function slot(items,i){return i!=null && items[i]!=null?'第 '+(i+1)+' 位「'+items[i]+'」':'槽位未知'}
function route(x,p){
  const sale='出售场上'+slot(x.board,p.sold);
  if(p.follow==null)return sale+' → 下步未知';
  const buy=p.follow===0?'（原商店'+slot(x.shop,p.target)+'）':'';
  return sale+' → '+names[p.follow]+buy;
}
function answer(){
  const x=list[index];
  $('reveal').textContent=shown?'隐藏实际动作':'揭晓实际动作';
  $('answer').textContent=shown?'实际　'+(x.actual===2?route(x,x):names[x.actual]):'实际动作已隐藏';
  const recheck=x.recheck==null?'':' · 卖后复查选「'+names[x.recheck]+'」'+(x.recheck===x.follow?'，命中':'，未命中');
  $('verdict').textContent=shown?['基线','分开训练'].map((label,i)=>label+(pick(i?x.policy:x.base)===x.actual?'命中':'未命中')).join(' · ')+recheck:'';
  const checks=[];
  if(shown&&x.plan&&x.actual===2){
    checks.push(x.sold===x.plan.sold?'卖牌目标一致':'卖牌目标不同');
    if(chain(x))checks.push(x.follow===x.plan.follow?'下步动作一致':'下步动作不同');
    if(x.follow===0&&x.plan.follow===0)checks.push(x.target==null?'原商店目标待核对':x.target===x.plan.target?'买牌目标一致':'买牌目标不同');
  }
  $('comparison').textContent=checks.join(' · ');
  const e=shown&&x.evidence;
  const note=e&&e.kind==='exact'?'卖后金币刚好够买这张牌。':e&&e.kind==='offered'?'卖前已有购买选项，费用 '+e.previousCost+' 金。':'';
  $('evidence').textContent=e?'金币 '+(x.gold??'未知')+' → '+(e.gold??'未知')+'，场上 '+x.board.length+' → '+e.board+' 个随从，卖后标价 '+(e.cost??'未知')+' 金。'+note:'';
}
function show(){
  const x=list[index];$('detail').hidden=!x;$('empty').hidden=!!x;
  if(!x)return;
  $('position').textContent='第 '+(index+1)+' / '+list.length+' 条　·　分组 '+x.fold;
  $('prev').disabled=index===0;$('next').disabled=index===list.length-1;
  $('context').textContent='第 '+x.turn+' 回合　酒馆 '+x.tier+' 级　金币 '+(x.gold??'未知')+'　手牌 '+x.hand+'　连续刷新 '+x.streak+' 次';
  cards('board',x.board);cards('shop',x.shop);
  model('base',x.base);model('policy',x.policy);
  $('plan').textContent=x.plan?route(x,x.plan):'本条没有可用的卖牌推演';
  shown=false;answer();
}
const buttons=document.querySelectorAll('[data-filter]');
function filter(key){
  list=rows.filter(filters[key]);index=0;
  buttons.forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.filter===key)));
  for(const id of ['base','policy']){
    const hits=list.filter(x=>pick(x[id])===x.actual).length;
    $(id+'Score').textContent=list.length?hits+' / '+list.length+' · '+pct(hits/list.length):'—';
  }
  $('coverage').textContent=list.filter(chain).length+' / '+list.length;
  const both=list.filter(x=>chain(x)&&x.plan&&x.recheck!=null);
  const before=both.filter(x=>x.plan.follow===x.follow).length,after=both.filter(x=>x.recheck===x.follow).length;
  const same=both.filter(x=>x.sold===x.plan.sold);
  $('recheck').textContent=both.length?'同一批 '+both.length+' 次卖出，下步动作在卖前猜中 '+before+' 次，卖后重选猜中 '+after+' 次。卖牌目标一致的有 '+same.length+' 次。':'';
  const buys=list.filter(filters.buy);
  const hits=buys.filter(x=>pick(x.policy)===2&&x.plan&&x.sold===x.plan.sold&&x.plan.follow===0&&x.target!=null&&x.target===x.plan.target);
  $('complete').textContent=buys.length?'卖出后买随从的 '+buys.length+' 次中，分开训练的模型完整猜对 '+hits.length+' 次，要求卖牌决定、卖谁、下步买随从和买谁都一致。':'';
  show();
}
buttons.forEach(b=>b.onclick=()=>filter(b.dataset.filter));
$('prev').onclick=()=>{if(index>0){index--;show()}};
$('next').onclick=()=>{if(index+1<list.length){index++;show()}};
$('reveal').onclick=()=>{shown=!shown;answer()};
filter('all');
</script></body></html>"""
