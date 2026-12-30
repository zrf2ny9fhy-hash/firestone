"""Render a standalone local report with no third-party scripts or media."""
import json


def render(report, rows):
    payload = json.dumps(dict(report=report,rows=rows), allow_nan=False,ensure_ascii=False,separators=(",",":"))
    escaped = payload.translate({ord(c): f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"})
    return PAGE.replace("__REPORT__",escaped)


PAGE = """<!doctype html>
<html lang="zh-CN"><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>战棋复盘 · 转型后的两回合</title>
<style>
:root{color-scheme:dark;--ink:#fff6eb;--muted:#cbbace;--edge:#554057;--gold:#ffcf7c;--green:#7de4c4;--rose:#ff9aab}
*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at 12% 0,#432236,transparent 56%),#15121e;color:var(--ink);
 font:15px/1.58 system-ui,"PingFang SC",sans-serif;font-variant-numeric:tabular-nums}
main{margin:auto;width:min(1120px,94%);padding:28px 0 56px;overflow-wrap:anywhere}
h1,h2,p{margin:0}h1{font-size:clamp(24px,4vw,33px);letter-spacing:.02em}h2{font-size:18px}
small,.muted,footer{color:var(--muted);font-size:13px}.gold,summary{color:var(--gold)}.mint{color:var(--green)}
.bar,nav,.row{display:flex;align-items:center;gap:9px;flex-wrap:wrap}.bar{justify-content:space-between}
button,select{font:inherit;border-radius:8px;background:#37283e;border:1px solid #735672;padding:6px 12px;color:inherit;cursor:pointer}
button:disabled{opacity:.38;cursor:default}button:focus-visible,select:focus-visible,summary:focus-visible{outline:3px solid var(--green)}
button[aria-pressed=true],#reveal{background:var(--gold);border-color:var(--gold);color:#2c1821;font-weight:650}
button:hover:enabled,select:hover{border-color:var(--green)}select{max-width:100%}summary{cursor:pointer;font-weight:600}
header,section,details,nav,#pager,#boards{margin-bottom:15px}section,article,details{background:#251e2f;border:1px solid var(--edge);border-radius:14px;padding:15px 17px}
section{background:linear-gradient(105deg,#302234,#201f30)}.kicker{letter-spacing:.12em;color:var(--gold);font-size:12px}
#pred{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin:13px 0}
.forecast{border-radius:10px;background:#181520;padding:11px 14px}
.track{height:6px;margin-top:4px;background:#4b3a50;border-radius:8px;overflow:hidden}.track div{height:100%;background:var(--green)}
.loss .track div{background:var(--rose)}.loss strong{color:var(--rose)}.growth strong{color:var(--green)}.measure{margin-top:6px}
.measure b{font-size:19px}.measure .bar{gap:4px}.result{color:var(--muted);font-size:13px}
#boards{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px}
article:first-child{border-color:#a57848}article{min-width:0}
.numbers{display:flex;justify-content:space-between;gap:9px;margin:10px 0 8px}
.numbers b{display:block;font-size:22px}.numbers div:first-child b{color:var(--rose)}.numbers div:last-child b{color:var(--green)}
.line{display:grid;grid-template-columns:21px minmax(0,1fr) auto;align-items:center;gap:6px;padding:5px 7px;
 margin:3px 0;background:#32273d;font-size:14px;border-radius:6px}
.line.core{color:#ffe3aa;background:#49323a;box-shadow:inset 2px 0 var(--gold)}
.line span:first-child{color:var(--muted);font-size:12px}.line b{font-weight:600}.note{margin:11px 0 0;font-size:13px}
.note p{margin-top:5px}.conceal{min-height:182px;display:flex;flex-direction:column;justify-content:center;align-items:center;text-align:center;gap:10px;background:#211c2a}
.conceal b{font-size:22px;color:var(--muted)}.empty{border-style:dashed}.event{color:var(--green)}
table{width:100%;border-collapse:collapse;font-size:14px}th,td{padding:6px 9px;border-bottom:1px solid var(--edge);text-align:right}
th:first-child,td:first-child{text-align:left}th{font-size:13px;color:var(--muted);font-weight:500}
.table{overflow:auto;margin:12px 0}details p{margin-top:8px}footer{line-height:1.8}
@media(max-width:850px){#boards{grid-template-columns:1fr}article{padding:13px}.conceal{min-height:100px}.line{font-size:15px}}
@media(max-width:580px){main{padding-top:15px}#pred{grid-template-columns:1fr}section,details{padding:12px}button,select{font-size:14px;padding:6px 9px}
nav,.row{gap:6px}th,td{padding:5px 4px;font-size:12px}#reveal{width:100%}.numbers{justify-content:space-around}}
</style>
<main>
<header><div class="bar"><div class="kicker">酒馆战棋　/　离线训练</div><small id="version"></small></div>
<h1>转型后的两回合</h1><p class="muted">从本轮开战阵容出发，先看模型估计，再核对随后两轮的真实阵容。</p></header>
<nav aria-label="筛选记录" id="filters"></nav>
<div class="bar" id="pager"><div class="row"><button id="prev" aria-label="上一条">←</button>
<select id="pick" aria-label="选择回合"></select><button id="next" aria-label="下一条">→</button></div><span id="index" class="muted"></span></div>
<section><div class="bar"><h2>开战时的预测</h2><select id="model" aria-label="切换预测模型"><option value="full">阵容与上轮变化</option>
<option value="base">基础局面</option><option value="mean">历史均值</option></select></div>
<div id="pred"></div><div class="bar"><span id="basis" class="muted"></span><button id="reveal" aria-expanded="false" aria-controls="boards">揭晓后续</button></div>
<p id="warning" class="note gold"></p></section>
<div id="boards" aria-live="polite"></div>
<details><summary>模型对照与数据缺口</summary>
<p class="muted">按对局时间滚动验证。Brier 分数是预测概率与实际 0 或 1 之间的均方误差，越低越好。分母只包含连续记录完整的起点。</p>
<p><select id="split" aria-label="评估范围"><option value="all">全部评估组</option><option value="low">血甲 ≤ 15</option></select></p>
<div class="table"><table><thead><tr><th>预测目标</th><th>发生 / 可核</th><th>缺失</th><th>均值</th><th>基础</th><th>阵容</th></tr></thead><tbody id="metrics"></tbody></table></div>
<p id="coverage"></p><p class="muted">同一局的多个回合互有关联。缺失可能来自对局结束或日志不全，未计为零损失。高血甲的对局较多，不能据此判断残血转型效果。</p>
</details>
<footer>血甲为英雄生命与护甲之和。攻血为开战时场上随从攻击与生命的总和，无法衡量亡语、圣盾等全部战力。金币显示该轮首个核实商店操作前和末次记录的读数，中间可能有额外收入。金色标出已识别的核心牌。跨战斗按卡名比较，同名副本可能不同。<br>
后续结果来自当时玩家实际采取的操作。其他买法的结果仍然未知。所有内容保存在本机。</footer>
</main>
<script type="application/json" id="dataset">__REPORT__</script>
<script>
'use strict';
const $=id=>document.getElementById(id),{report,rows}=JSON.parse($('dataset').textContent);
const el=(tag,text,cls='')=>{const a=document.createElement(tag);a.textContent=text;a.className=cls;return a};
const pct=x=>(x*100).toFixed(1)+'%',fmt=x=>x??'—';
const names=['血甲降低','攻血翻倍'],keys=['life_drop','double_stats'];
const buys=x=>(x.frames[0].notes?.moves??[]).filter(m=>m.kind==='buy');
let subset=[],pos=0,openFuture=false;
$('version').textContent='构建 '+report.build+'　·　'+rows.length+' 个起点';
function rates(x){
 $('pred').replaceChildren();
 for(const h of [1,2]){
  const box=el('div','','forecast'), f=x.frames[h], s=x.frames[0];
  box.append(el('small',h+' 回合后　·　第 '+(s.turn+h)+' 回合开战'));
  x.predictions[h][$('model').value].forEach((p,j)=>{
   const element=el('div','','measure '+(j?'growth':'loss')), row=el('div','','bar');
   row.append(el('span',names[j]),el('strong',pct(p)));
   const track=el('div','','track'), fill=el('div','');fill.style.width=pct(p);track.append(fill);
   element.append(row,track);
   if(openFuture){
    const diff=f?f.life-s.life:null;
    const actual=!f?'后续记录不足':j?'实际为原来的 '+(f.strength/s.strength).toFixed(2)+' 倍':
      '实际血甲 '+(diff>0?'+':'')+diff;
    element.append(el('div',actual,'result'));
   }
   box.append(element);
  });$('pred').append(box);
 }
 const m=report.folds[x.fold-1].horizons;
 $('basis').textContent='此前 '+m[1].games+' 局训练　·　一步 '+m[1].training+' 条，两步 '+m[2].training+' 条';
 $('warning').textContent=x.frames[0].life<=15?
   '血甲 ≤ 15 的起点只有 '+report.lowLife[2].eligible+' 条可核对两轮结果。请勿据此判断是否可以卖血。':
   '小样本实验。攻血翻倍只描述身材变化，无法推断获胜概率。';
}
function panel(x,h){
 const t=x.frames[0].turn+h, f=x.frames[h], box=el('article','');
 if(h&&!openFuture||!f){
  box.className='conceal'+(openFuture?' empty':'');
  box.append(el('b','第 '+t+' 回合'),el('small',openFuture?'没有连续记录，跳过核对':'揭晓后可查看实际变化'));return box;
 }
 const title=el('div','','bar');
 title.append(el('h2','第 '+t+' 回合'),el('small',h?h+' 回合后':'预测起点',h?'mint':'gold'));
 const stats=el('div','','numbers');
 for(const [k,v] of [['血甲',f.life],['酒馆等级',f.tier],['攻血总和',f.strength]]){
  const item=el('div','');item.append(el('small',k),el('b',v));stats.append(item);
 }
 const n=f.notes;box.append(title,stats,el('small',n?'招募金币　'+fmt(n.first)+' → '+fmt(n.last):'招募记录未对齐'));
 f.units.forEach((u,i)=>{
  const a=el('div','',u.core?'line core':'line');a.append(el('span',i+1),el('span',u.name),el('b',u.stats));box.append(a);
 });
 const note=el('div','','note');
 if(n?.offers.length)note.append(el('p','商店出现　'+n.offers.join('、'),'muted'));
 for(const m of n?.moves??[]){
  const action=m.kind==='buy'?'买入':m.kind==='sell'?'卖出':m.origin===t-1?'打出上轮买的':'打出';
  const cost=m.kind==='play'?'':'　'+fmt(m.before)+' → '+fmt(m.after)+' 金';
  note.append(el('p',action+'「'+m.name+'」'+cost+(m.inHand?' · 末次仍在手中':''),'event'));
 }
 if(n&&!n.moves.length&&!n.offers.length)note.append(el('p','未记录到核心牌操作','muted'));
 box.append(note);return box;
}
function show(i,reveal=false){
 pos=i;openFuture=reveal;const x=subset[i];
 $('prev').disabled=i===0;$('next').disabled=i===subset.length-1;$('pick').value=String(i);
 $('index').textContent='记录 '+(i+1)+' / '+subset.length;
 $('reveal').textContent=reveal?'收起后续':'揭晓后续';$('reveal').setAttribute('aria-expanded',String(reveal));
 rates(x);$('boards').replaceChildren(...[0,1,2].map(h=>panel(x,h)));
}
const filters=[['买入核心',x=>buys(x).length],['商店有核心',x=>x.frames[0].notes?.offers.length],
 ['血甲 ≤ 15',x=>x.frames[0].life<=15],['全部回合',()=>true]];
for(const [name,filter] of filters){
 const group=rows.filter(filter),button=el('button',name+'　'+group.length);
 button.disabled=!group.length;button.onclick=()=>{
  for(const b of $('filters').children)b.setAttribute('aria-pressed',String(b===button));
  subset=group;
  $('pick').replaceChildren(...group.map((x,i)=>{
   const label='第 '+x.fold+' 组 · 第 '+x.frames[0].turn+' 回合'+(buys(x).length?' · '+buys(x)[0].name:'');
   const o=el('option',label);o.value=String(i);return o;
  }));show(0);
 };$('filters').append(button);
}
$('pick').onchange=e=>show(Number(e.target.value));$('prev').onclick=()=>show(pos-1);
$('next').onclick=()=>show(pos+1);$('reveal').onclick=()=>show(pos,!openFuture);$('model').onchange=()=>rates(subset[pos]);
for(const fold of report.folds){
 const option=el('option','第 '+fold.fold+' 组');option.value=String(fold.fold);$('split').append(option);
}
function metrics(scope){
 const data=scope==='all'?report.pooled:scope==='low'?report.lowLife:report.folds[Number(scope)-1].horizons;
 $('metrics').replaceChildren();
 for(const h of [1,2])keys.forEach((k,j)=>{
  const a=data[h],m=a[k],tr=el('tr','');
  for(const v of [h+' 轮 · '+names[j],(m?.positives??0)+' / '+a.eligible,a.missing,
   ...['mean','base','full'].map(key=>m?m.brier[key].toFixed(3):'—')])tr.append(el('td',v));
  $('metrics').append(tr);
 });
}
$('split').onchange=e=>metrics(e.target.value);metrics('all');
$('coverage').textContent=report.folds.length+' 个开发分组，核对到 '+report.purchases+' 次核心购买。留出 '+report.reserved+' 步未参与本轮训练。';
$('filters').querySelector('button:not(:disabled)')?.click();
</script></html>"""
