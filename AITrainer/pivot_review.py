"""Private local report. Serialize the display fields, never a replay or entity identifiers."""
import json


def render(report, rows):
    def project(source, fields):
        return {k: source[k] for k in fields.split() if k in source}

    display = []
    for row in rows:
        x = project(row, "fold turn tier gold life board shop prices probs original learned priority routePriority buy actual")
        x["ideas"] = [project(q, "name target decision need order") for q in row["ideas"]]
        if row.get("usage"):
            x["usage"] = project(row["usage"], "result boughtGold playedAt lastSlot soldGold lineup")
        if row.get("trials") or row.get("stress"):
            x["layouts"] = row["layouts"]
            for name in ("trials", "stress"):
                if row.get(name):
                    x[name] = [project(t, "wins losses ties deaths taken") for t in row[name]]
            x["plans"] = [project(p, "labels targets sold cost left base moved") for p in row["plans"]]
        display.append(x)
    public = dict(build=report["build"], engine=report["combat"].get("engine"),
                  draws=report["combat"].get("draws", 0), extra=report.get("stress", {}).get("draws", 0), rows=display)
    payload = json.dumps(public, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    safe = payload.translate({ord(c): f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"})
    return PAGE.replace("__DATA__", safe)


PAGE = """<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>酒馆战棋 · 买哪张，怎么站</title>
<style>
:root{color-scheme:dark;--muted:#cebfd2;--edge:#5b425c;--gold:#ffd692;--mint:#85e2ce}
*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at 0 0,#46223c,transparent 72%),#18141f;color:#fff4eb;
font:15px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;font-variant-numeric:tabular-nums}
main{margin:auto;width:min(1090px,94%);padding:28px 0 70px;overflow-wrap:anywhere}
h1,h2,p{margin:0}h1{font-size:clamp(24px,3.5vw,32px)}h2{font-size:17px}
small,.muted{color:var(--muted);font-size:13px}.bar,.row,nav{display:flex;align-items:center;gap:8px;flex-wrap:wrap}.bar{justify-content:space-between}
section,.metric{border:1px solid var(--edge);background:#271c2d;border-radius:13px;padding:14px 17px}
section,.cards,.grid,nav,#pager,footer{margin-top:13px}.grid{display:grid;gap:10px;grid-template-columns:repeat(4,minmax(0,1fr))}
.metric b{display:block;font-size:23px;color:var(--gold)}.metric:last-child b,.mint{color:var(--mint)}
button{border:1px solid #836080;background:#412b44;color:inherit;padding:6px 11px;border-radius:8px;font:inherit;cursor:pointer}
button[aria-pressed=true],#reveal{background:var(--gold);color:#251d24;border-color:var(--gold);font-weight:650}
button:hover:enabled{border-color:var(--mint)}button:focus-visible{outline:3px solid var(--mint)}
button:disabled{opacity:.42;cursor:default}button span{opacity:.8;margin-left:6px}
.cards{display:flex;gap:6px;align-items:center;flex-wrap:wrap}.cards>span{background:#402c49;border-radius:7px;padding:4px 8px;font-size:14px}
.cards b{color:var(--gold);padding-right:6px}.cards .added{background:#174039;color:#cbfff3}
.cards .core{border:1px solid #c89664}.cards small{display:block}
#picks,#details{margin-top:10px}#details p{margin-top:6px}
#answer{flex:1;min-width:min(250px,100%)}#answer b{color:var(--mint)}
#lab{background:#211c2b}.compare{display:grid;grid-template-columns:minmax(170px,2.25fr) 1fr 1fr 1fr 1fr;align-items:center;text-align:right;gap:7px}
.compare>*:first-child{text-align:left}.head{color:var(--muted);font-size:13px;padding:10px}
#choices button{width:100%;margin-bottom:5px;background:#312537;color:inherit;padding:8px 10px}
#choices button[aria-pressed=true]{background:#25403e;border-color:var(--mint);font-weight:normal}
#choices b{color:var(--gold)}#choices em{font-style:normal;display:block;color:var(--muted);font-size:12px}
#layout{padding:10px 0;border-bottom:1px solid var(--edge);margin-bottom:8px}#delta{color:var(--mint);margin-top:8px}
footer{color:var(--muted);font-size:13px}summary{color:var(--gold);cursor:pointer}[hidden]{display:none!important}
@media(max-width:730px){main{padding-top:12px}.grid{grid-template-columns:1fr 1fr;gap:7px}.metric,section{padding:10px}
.metric b{font-size:20px}nav{gap:5px}button{font-size:14px;padding:5px 7px}.compare{font-size:13px;gap:4px;grid-template-columns:1fr 1fr 1fr 1fr}
.compare>*:first-child{grid-column:1/-1}.head span:first-child{display:none}.head{padding:6px}
#choices em{display:inline;margin-left:7px}.cards>span{font-size:13px}}
</style></head><body><main>
<header class="bar"><h1>酒馆战棋 · 买哪张，怎么站</h1><small id="build"></small></header>
<p class="muted">同一商店对照选牌目标。只有猜对要买和具体随从，才算完整命中。以下汇总固定为全部开发记录。</p>
<div class="grid" id="metrics"></div><p id="summary" class="muted"></p>
<nav aria-label="筛选记录"></nav>
<div class="bar" id="pager"><strong id="where"></strong><div class="row"><button id="back">← 上一条</button><button id="next">下一条 →</button></div></div>
<section><div class="bar"><h2 id="context"></h2><span class="mint" id="action"></span></div>
<div id="mine" class="cards"></div><div id="shop" class="cards"></div>
<div id="picks"></div><div id="details" class="muted"></div>
<small>金框标出已识别的核心牌。商店百分比是购买模型在决定买随从后，对各个目标的预测。</small>
</section>
<section class="bar"><div id="answer" aria-live="polite"></div><button id="reveal">揭晓实际选择</button></section>
<section id="lab">
<div class="bar"><h2 id="match"></h2><small>每种站位 1,024 次</small></div>
<div id="switch" class="row"><button id="real">当轮对手</button><button id="test">压力对照</button></div>
<p class="mint" id="notice"></p>
<p class="muted">点击方案查看买卖和从左到右的顺序。胜率、掉血和出局率均按调整后站位计算，位次不变时沿用原结果。</p>
<div class="compare head"><span>方案</span><span>原序胜率</span><span>调位胜率</span><span>平均掉血</span><span>出局率</span></div>
<div id="choices"></div><div id="layout" aria-live="polite"></div>
<details><summary>这次模拟算了什么</summary>
<p class="muted">把操作前的场上随从与假设买入的商店随从直接排入战斗，对面取该回合实际阵容。先生成方案，后读取对手。双方使用中立英雄，不重放英雄技能、手牌、招募战吼或回合末成长。按普通出售加 1 金估算，替换位需要复核。特殊费用和动态附魔可能不同。这里衡量当轮即时战力，不能推断最终名次，也不能作为实战时已知的对手信息。</p>
</details></section>
<footer id="foot"></footer>
</main><script type="application/json" id="data">__DATA__</script><script>
'use strict';
const $=id=>document.getElementById(id), {build,engine,draws,extra,rows}=JSON.parse($('data').textContent);
const tag=(kind,s)=>{const t=document.createElement(kind);t.textContent=s;return t};
const pct=x=>(100*x).toFixed(1)+'%';
const bought=rows.filter(r=>r.actual!=null),correct=bought.filter(r=>r.buy);
$('build').textContent='构建 '+build+' · 本机离线';
for(const [label,key] of [['原路线','original'],['独立购买模型','learned'],['购买模型＋核心优先','priority'],['原路线＋核心优先','routePriority']]){
 const t=document.createElement('div');t.className='metric';
 const count=sample=>sample.filter(x=>x[key]===x.actual).length;
 t.append(tag('small',label),tag('b',count(correct)+' / '+bought.length+' 全中'),tag('small','只看选牌目标　'+count(bought)+' / '+bought.length));
 $('metrics').append(t);
}
$('summary').textContent='原模型猜中购买动作 '+correct.length+' 次。核心优先只改变目标，未改动购买时机。';
const filters=[['下一战对照',r=>r.trials],['调位差 ≥10 点',r=>r.trials&&r.plans.some(p=>Math.abs(r.trials[p.base].wins-r.trials[p.moved].wins)>=102.4)],
 ['双卡方案',r=>r.plans?.some(p=>p.targets.length===2)],['核心优先改选',r=>r.routePriority!==r.original],
 ['模型分歧',r=>r.original!==r.learned],['实际购买',r=>r.actual!=null],['全部可买',()=>true],
 ['打出后卖掉',r=>r.usage?.result==='sold'],['末次在场',r=>r.usage?.result==='board'],
 ['末次在手',r=>r.usage?.result==='hand'],['去向待核',r=>r.usage?.result==='unknown']];
let list=[],pos=0,revealed=false;
const nav=document.querySelector('nav');
for(const [name,fn] of filters){
 const sub=rows.filter(fn),b=tag('button',name);b.append(tag('span',sub.length));b.disabled=!sub.length;
 b.onclick=()=>{for(const t of nav.children)t.setAttribute('aria-pressed',String(t===b));list=sub;pos=0;show()};nav.append(b);
}
function cards(x,box,title,slots,shop=false){
 box.replaceChildren(tag('strong',title));
 if(!slots.length)box.append('空');
 slots.forEach((i,j)=>{
  const target=i<0?-i-1:null;
  const t=document.createElement('span');t.append(tag('b',j+1),i<0?x.shop[target]:x.board[i]);
  if(i<0&&!shop)t.className='added';
  if(shop){
   if(x.ideas.some(q=>q.target===target))t.className='core';
   t.append(tag('small',(x.prices[target]??'未知')+' 金 · '+pct(x.probs[target])));
  }
  box.append(t);
 });
}
function answer(){
 const x=list[pos];$('reveal').textContent=revealed?'收起答案':'揭晓实际选择';
 const text=x.actual==null?'本步未购买随从':'实际购买第 '+(x.actual+1)+' 位「'+x.shop[x.actual]+'」';
 $('answer').replaceChildren(tag('b',revealed?text:'实际选择已隐藏'));
 if(revealed&&x.actual!=null)$('answer').append(tag('p',!x.buy?'原路线没有选择购买。':x.routePriority===x.actual?'原路线加核心优先选中了这张牌。':'原路线加核心优先仍选错了目标。'));
 if(revealed&&x.usage){
  const u=x.usage,steps=['买后余 '+(u.boughtGold??'未知')+' 金'];
  if(u.playedAt)steps.push('打到第 '+u.playedAt+' 位');
  if(u.result==='sold')steps.push('本轮卖掉，卖后余 '+(u.soldGold??'未知')+' 金');
  else if(u.result==='board')steps.push('末次在场第 '+u.lastSlot+' 位');
  else if(u.result==='hand')steps.push('末次仍在手中');
  else steps.push('证据不足，后续待核');
  const check={same:'与战斗开始时的整排卡牌顺序一致。',different:'与战斗开始时的整排卡牌顺序有差异。',missing:'缺少可核对的战斗开场记录。'};
  $('answer').append(tag('p',steps.join(' → ')),tag('small','末次指本轮最后的招募记录。'+(check[u.lineup]||'')+'同名卡无法仅凭顺序区分。'));
 }
}
function combat(x,stress=!x.trials,selected=0){
 const results=stress?x.stress:x.trials;
 $('lab').hidden=!results;if(!results)return;
 $('match').textContent=stress?'压力对照 · 另一局的历史对手':'下一战对照 · 当轮对手';
 $('switch').hidden=!x.stress;
 $('test').setAttribute('aria-pressed',String(stress));$('real').setAttribute('aria-pressed',String(!stress));
 $('real').disabled=!x.trials;
 $('notice').textContent=stress?'另取更早对局中相差不超过两回合、与原阵攻血总和最接近的对手。仅用于测试，非当轮遭遇。':'';
 const holder=$('choices');holder.replaceChildren();
 for(const [idx,plan] of x.plans.entries()){
  const a=results[plan.base],b=results[plan.moved],button=document.createElement('button');
  button.className='compare';
  const title=tag('div',plan.targets.map(j=>x.shop[j]).join(' ＋ ')||'保留原阵');title.append(tag('em',plan.labels.join(' · ')));
  button.append(title,tag('span',pct(a.wins/1024)),tag('b',pct(b.wins/1024)),tag('span',(b.taken/1024).toFixed(2)),tag('span',pct(b.deaths/1024)));
  button.onclick=()=>{
   $('real').onclick=()=>combat(x,false,idx);$('test').onclick=()=>combat(x,true,idx);
   for(const t of holder.children)t.setAttribute('aria-pressed',String(t===button));
   const sell=plan.sold.map(i=>'第 '+(i+1)+' 位「'+x.board[i]+'」').join('、');
   const cost=(sell?'假设卖出'+sell+'，':'')+'花费 '+plan.cost+' 金，预计剩余 '+plan.left+' 金';
   const box=$('layout');box.replaceChildren(tag('div',cost));
   for(const [label,i] of plan.base===plan.moved?[['站位不变',plan.base]]:[['原序',plan.base],['调位',plan.moved]]){
    const r=document.createElement('div');r.className='cards';cards(x,r,label,x.layouts[i]);box.append(r);
   }
   const change=(b.wins-a.wins)/1024,delta=tag('p','模拟战绩　'+b.wins+' 胜 · '+b.ties+' 平 · '+b.losses+' 负'+(plan.base===plan.moved?'':'　调位胜率变化 '+(change>0?'+':'')+(100*change).toFixed(1)+' 个百分点'));
   delta.id='delta';box.append(delta);
  };
  holder.append(button);
 }
 holder.children[selected].click();
}
function show(){
 const x=list[pos];revealed=false;
 $('where').textContent='第 '+(pos+1)+' / '+list.length+' 条 · 第 '+x.fold+' 组';
 $('back').disabled=pos===0;$('next').disabled=pos===list.length-1;
 $('context').textContent='第 '+x.turn+' 回合　酒馆 '+x.tier+' 级　血甲 '+(x.life??'未知')+'　金币 '+(x.gold??'未知');
 $('action').textContent=x.buy?'原路线选择买随从':'原路线选择其他动作';
 cards(x,$('mine'),'场上',x.board.map((_,i)=>i));cards(x,$('shop'),'商店',x.shop.map((_,i)=>-i-1),true);
 const name=i=>'第 '+(i+1)+' 位「'+x.shop[i]+'」';
 $('picks').textContent='若买随从　原路线 '+name(x.original)+' · 购买模型 '+name(x.learned);
 $('details').replaceChildren();
 for(const q of x.ideas)$('details').append(tag('p',q.name+'　'+name(q.target)+' · '+q.decision+'。'+q.order));
 if(x.routePriority!==x.original||x.priority!==x.learned)$('details').prepend(tag('strong','核心优先改选 '+name(x.routePriority)));
 answer();combat(x);
}
$('reveal').onclick=()=>{revealed=!revealed;answer()};
$('back').onclick=()=>{if(pos>0){pos--;show()}};$('next').onclick=()=>{if(pos+1<list.length){pos++;show()}};
$('foot').textContent='引擎 '+(engine||'无可用模拟')+' · 当轮对手 '+draws.toLocaleString('zh-CN')+' 次，压力对照 '+extra.toLocaleString('zh-CN')+' 次。样本共享同一批对局。小幅胜率变化可能来自抽样波动。';
nav.querySelector('button:not(:disabled)')?.click();
</script></body></html>"""
