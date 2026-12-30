"""Private static shop practice, with a temporary softmax residual per action and target."""
import hashlib
import json


def render(build, cases):
    if not cases:
        raise ValueError("no decisions to review")
    data = json.dumps(dict(build=build, cases=cases), ensure_ascii=False, allow_nan=False,
                      sort_keys=True, separators=(",", ":"))
    key = hashlib.sha256(data.encode()).hexdigest()
    safe = data.translate({ord(c): f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"})
    return PAGE.replace("@FINGERPRINT@", key).replace("@DATA@", safe)


PAGE = r"""<!doctype html>
<html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none';script-src 'unsafe-inline';style-src 'unsafe-inline';base-uri 'none';form-action 'none'">
<title>连续运营共训 · 酒馆战棋</title>
<style>
:root{color-scheme:dark;--g:#ffcc78;--m:#8de6cc;--quiet:#ceb5c5;--line:#56374f}
*{box-sizing:border-box}
body{margin:auto;max-width:1120px;padding:28px 22px 48px;background:radial-gradient(ellipse at top left,#37172e,transparent 60%),#140f1b;color:#f8edf4;font:15px/1.6 -apple-system,BlinkMacSystemFont,sans-serif}
header,nav,.row,.inline,footer{display:flex;align-items:center;flex-wrap:wrap;gap:9px}header,nav,footer{justify-content:space-between}
h1,h2,p{margin:0}h1{font-size:28px}h2{font-size:16px;color:var(--g);margin-bottom:8px}
b{color:var(--g)}small,#meta,footer,.note{color:var(--quiet);font-size:13px}
section{background:#281929;border:1px solid var(--line);border-radius:16px;padding:17px;margin:14px 0}
nav{margin:18px 0 12px}.layout{display:grid;grid-template-columns:1.1fr 1fr;gap:16px}
.layout section{margin:0;min-width:0}button,select,input,.file{border-radius:9px;padding:8px 13px;border:1px solid #73506c;color:inherit;background:#3c233a;font:inherit;max-width:100%;min-width:0}
button,.file{cursor:pointer}button:hover:enabled,.file:hover{border-color:var(--g)}
button:disabled{opacity:.45;cursor:default}button:focus-visible,.file:focus-within{outline:3px solid var(--m)}
#teach{color:#291325;background:var(--g);font-weight:700}#cmd{flex:1;min-width:126px}
.zone{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(128px,100%),1fr));gap:7px;margin-bottom:14px}
.zone button,.choice{text-align:left;overflow-wrap:anywhere;background:#352237}
.zone button:disabled{opacity:.85;border-color:#493347}
.zone button b{margin-right:7px}.zone small{display:block}
.choice{display:grid;width:100%;grid-template-columns:1fr auto;align-items:center;gap:3px 8px;margin-bottom:8px}
.choice small{grid-column:1/-1}.choice strong,#answer,#status{color:var(--m)}
button.active{background:#563143;border-color:var(--g)}
#facts{display:flex;gap:8px 22px;flex-wrap:wrap;margin-bottom:13px}
#preview{margin:14px 0;background:#190f1d;color:var(--g);border-radius:9px;padding:11px;min-height:46px}
#answer{margin-top:12px}footer{margin-top:18px}
#load{position:absolute;width:1px;height:1px;opacity:0}#status{width:100%}
@media(max-width:760px){body{padding:15px 12px}.layout{grid-template-columns:1fr}h1{font-size:24px}section{padding:13px}nav{justify-content:flex-start}}
</style>
<header><div><b>FIRESTONE　/　酒馆战棋</b><h1>连续运营共训</h1></div><div id="meta"></div></header>
<nav>
<div class="inline"><select id="filter" aria-label="练习内容">
<option value="all">全部局面</option><option value="sell">可以出售</option><option value="again">刷新后仍能刷</option>
<option value="upgrade">可以升本</option><option value="low">血甲不超过 15</option><option value="diff">新旧目标不同</option>
</select><button id="prev">上一题</button><label id="count"></label><button id="next">下一题</button></div>
<div class="inline"><span id="taught"></span><button id="undo">撤销上次指导</button></div>
</nav>
<div class="layout"><section>
<div id="facts"></div><h2>我方场上　<small>点随从预选出售</small></h2><div class="zone" id="board"></div>
<h2>本次商店　<small>点随从预选购买</small></h2><div class="zone" id="shop"></div>
<p id="fees"></p><p class="note">数值为攻击与生命之和。问号表示报价待核。法术仅比较动作，显示可核最低价。只看到手牌张数。</p>
</section><section>
<h2>AI 怎么选　<small>百分比为动作偏好，不代表胜率</small></h2>
<div id="choices"></div>
<p id="tip" class="note"></p></section></div>
<section>
<h2>你会怎么做</h2><div class="row"><input id="cmd" placeholder="卖2、买3、买法术、刷新、升本" aria-label="指导指令" maxlength="32" autocomplete="off">
<button id="parse">预览指令</button><button id="adopt">采用 AI 首选</button></div>
<p id="preview" aria-live="polite"></p>
<div class="row"><button id="teach">确认并学习</button><button id="reveal">揭晓实际操作</button></div>
<p id="answer" aria-live="polite"></p>
<button hidden id="after"></button><p id="chain" aria-live="polite"></p>
</section>
<footer><div class="inline"><button id="save">导出指导</button><label class="file">读入指导<input type="file" accept=".json" id="load"></label></div>
<span>本机离线练习 · 不操作游戏 · 刷新前请导出</span><p id="status" role="status"></p>
<p>仅核对历史选择，无法判断最优打法。可操作类别来自当时的日志，具体卖位和卖后计划是推演，需重新核对。揭晓后本题锁定。指导只调整本页动作与目标偏好，导出不含原话、卡名或对局日志。</p></footer>
<script>
"use strict";
const data=@DATA@, fingerprint="@FINGERPRINT@", rows=data.cases;
const $=id=>document.getElementById(id), names=["买随从","买法术","出售","刷新","升本"];
const best=a=>a.indexOf(Math.max(...a)), pct=n=>(100*n).toFixed(1)+"%", cost=x=>(x??"?")+" 金";
const element=(tag,text)=>{const e=document.createElement(tag);e.textContent=text;return e};
const revealed=new Set(),seenAfter=new Set();
let pool=[],pos=0,lessons=[],draft=null,model;
function current(){return rows[pool[pos]]}
function facts(r){return [1,r.tier/7,(r.gold??0)/10,r.gold==null,r.hand/10,r.board.length/7,
 r.board.length===7,Math.min(4,r.streak)/4,r.previous===2,r.life!=null&&r.life<=15]}
function softmax(z){
 const peak=Math.max(...z),w=z.map(t=>Math.exp(t-peak)),s=w.reduce((a,b)=>a+b,0);return w.map(v=>v/s)
}
function dot(w,x){return x.reduce((s,v,i)=>s+(w[i]||0)*v,0)}
function change(w,x,d){x.forEach((v,j)=>w[j]=(w[j]||0)+d*v)}
function fresh(){return {act:names.map(()=>[]),slots:{0:[],2:[]}}}
function actions(r,m){const x=facts(r);return softmax(r.scores.map((p,a)=>Math.log(p)+dot(m.act[a],x)))}
function targets(r,m,a){return softmax(r.slots[a].map(t=>t.logit+dot(m.slots[a],t.x)))}
function update(m,d){
 const r=rows[d.i],p=actions(r,m),x=facts(r);
 p.forEach((v,a)=>change(m.act[a],x,.10*((a===d.a)-v)));
 if(r.slots[d.a])targets(r,m,d.a).forEach((v,j)=>change(m.slots[d.a],r.slots[d.a][j].x,.12*((j===d.j)-v)))
}
function replay(){model=fresh();lessons.forEach(d=>update(model,d))}
function recommend(r,m,a){return r.slots[a]?best(targets(r,m,a)):null}
function valid(d){
 if(!d||!Number.isInteger(d.i)||!rows[d.i]||!Number.isInteger(d.a)||!(rows[d.i].scores[d.a]>0))return false;
 const slots=rows[d.i].slots[d.a];
 return slots?Number.isInteger(d.j)&&d.j>=0&&d.j<slots.length:d.j===null
}
function describe(r,a,j){
 if(a!==0&&a!==2)return names[a];
 const items=a===0?r.shop:r.board;
 return (a===0?"买":"卖")+(items[j]?(" "+(j+1)+" 号 · "+items[j].name):"（目标待核）")
}
function follow(r,j){
 const t=r.slots[2][j];
 return "卖后推演 → "+describe(r,t.follow,t.target)
}
function original(q){return q.action===0?q.target:q.sold}
function differs(r){return r.plans.some(q=>r.slots[q.action]&&original(q)!==recommend(r,fresh(),q.action))}
function matches(f,r){
 return f==="all"||f==="sell"&&r.scores[2]>0||
 f==="again"&&r.streak>0&&r.scores[3]>0||f==="upgrade"&&r.scores[4]>0||
 f==="low"&&r.life!=null&&r.life<=15||f==="diff"&&differs(r)
}
function filter(){
 pool=rows.map((r,i)=>i).filter(i=>matches($("filter").value,rows[i]));
 pos=0;draw()
}
function choose(a,j){
 const d={i:pool[pos],a,j};
 if(!valid(d))return preview(null,"当前没有此动作或位置，请按上方候选重新选择。");
 preview(d,"待确认　"+describe(current(),a,j)+(a===2?"　·　"+follow(current(),j):""))
}
function preview(d,text){
 draft=d;$("preview").textContent=text;$("teach").disabled=!d;
 document.querySelectorAll("[data-kind]").forEach(b=>b.classList.toggle("active",!!d&&
 Number(b.dataset.kind)===d.a&&(b.dataset.slot===undefined||Number(b.dataset.slot)===d.j)))
}
function zone(r,a,locked){
 const area=$(a===0?"shop":"board"),items=a===0?r.shop:r.board;
 area.replaceChildren();
 if(!items.length)area.textContent="空";
 items.forEach((c,j)=>{
  const b=element("button","");b.dataset.kind=a;b.dataset.slot=j;b.disabled=locked||!r.slots[a];
  b.append(element("b",j+1),c.name,element("small","攻血 "+c.power+(a===0?" · "+cost(r.buy[j]):"")));
  b.onclick=()=>choose(a,j);area.append(b)
 })
}
function draw(){
 const i=pool[pos],r=current(),lesson=lessons.find(d=>d.i===i),shown=revealed.has(i),locked=shown||!!lesson;
 $("count").textContent=(pos+1)+" / "+pool.length;
 $("taught").textContent="已指导 "+lessons.length+" 题";
 $("save").disabled=$("undo").disabled=!lessons.length;
 $("prev").disabled=pos===0;$("next").disabled=pos+1>=pool.length;
 $("cmd").value="";["cmd","parse","adopt"].forEach(s=>$(s).disabled=locked);
 $("reveal").disabled=shown;
 const factsBox=$("facts");factsBox.replaceChildren();
 ["第 "+r.turn+" 回合",r.tier+" 本",cost(r.gold),"血甲 "+(r.life??"?"),"手牌 "+r.hand,
 r.streak?"刚连刷 "+r.streak+" 次":r.previous==null?"片段起点":"上一步 "+names[r.previous]].forEach(s=>factsBox.append(element("b",s)));
 zone(r,2,locked);zone(r,0,locked);
 const fees=["法术 "+r.spells+" 张"];
 for(const [a,c] of [[1,r.spell],[3,r.roll],[4,r.upgrade]])if(r.scores[a]>0)fees.push(names[a]+" "+cost(c));
 $("fees").textContent=fees.join("　");
 const box=$("choices"),p=actions(r,model);box.replaceChildren();
 r.plans.slice().sort((a,b)=>p[b.action]-p[a.action]).forEach(q=>{
  const a=q.action,j=recommend(r,model,a),b=element("button","");
  b.className="choice";b.disabled=locked;b.dataset.kind=a;
  b.append(element("span",describe(r,a,j)),element("strong",pct(p[a])));
  if(a===2)b.append(element("small",follow(r,j)));
  const old=original(q);
  if(r.slots[a]&&old!==j)b.append(element("small","原路线模型建议 "+describe(r,a,old)));
  if(lessons.length)b.append(element("small","指导前 "+pct(r.scores[a])+" · "+describe(r,a,recommend(r,fresh(),a))));
  b.onclick=()=>choose(a,j);box.append(b)
 });
 $("tip").textContent=r.streak&&r.scores[3]>0?"还可以刷新时，比较继续搜牌和马上转为其他动作。缺少结束回合记录时无法判断是否留钱。":
 "先看血甲、金币和空位。卖后计划假设通常获得 1 金且商店不变，不会当作已确认的下一步。";
 preview(null,lesson?"已指导　"+describe(r,lesson.a,lesson.j):shown?"已揭晓，不能再指导本题。":"点选候选或输入指令，确认后再学习。");
 $("answer").textContent=shown?"历史选择　"+describe(r,r.actual,r.actual===0?r.bought:r.sold):"";
 $("after").hidden=!shown||!r.after||seenAfter.has(i);
 $("after").textContent=r.after?.listed?"揭晓卖后动作并锁定对应练习":"揭晓卖后动作";
 $("chain").textContent="";
 if(shown&&r.actual===2&&!r.after)$("chain").textContent="没有连续记录，无法核对卖后动作。";
 if(seenAfter.has(i)){
   const t=r.after,slot=recommend(r,fresh(),2),plan=r.slots[2][slot];
   const what=t.action===2?"再次出售":describe(r,t.action,t.target);
   const why=best(r.scores)!==2?"首选未卖":slot!==r.sold?"卖位不同":plan.follow!==t.action?"下一步不同":
    t.action!==0?"卖位与后续动作相符":t.target==null?"原商店位置待核":plan.target===t.target?"卖位、后续和购买目标全中":"购买目标不同";
   $("chain").textContent="实际下一步　"+what+"　·　指导前模型　"+why
 }
}
$("parse").onclick=()=>{
 const text=$("cmd").value.trim().replace(/\s+/g,""),m=/^(卖|买)([1-7])$/.exec(text);
 if(m)return choose(m[1]==="卖"?2:0,Number(m[2])-1);
 const a=new Map([["买法术",1],["刷新",3],["升本",4],["升级",4]]).get(text);
 if(a!==undefined)return choose(a,null);
 preview(null,"请指定一个动作，如「卖2」「买3」「买法术」「刷新」「升本」。")
};
$("cmd").oninput=()=>preview(null,"请预览修改后的指令。");
$("cmd").onkeydown=e=>{if(e.key==="Enter"&&!e.isComposing)$("parse").click()};
$("teach").onclick=()=>{
 if(!valid(draft)||draft.i!==pool[pos]||revealed.has(draft.i)||lessons.some(d=>d.i===draft.i))return;
 lessons.push(draft);update(model,draft);draw()
};
$("adopt").onclick=()=>{const r=current(),a=best(actions(r,model));choose(a,recommend(r,model,a))};
$("undo").onclick=()=>{if(lessons.length){lessons.pop();replay();draw()}};
$("reveal").onclick=()=>{revealed.add(pool[pos]);draw()};
$("after").onclick=()=>{
 const i=pool[pos];if(!revealed.has(i)||!rows[i].after)return;
 if(rows[i].after.listed)revealed.add(i+1);
 seenAfter.add(i);draw()
};
$("prev").onclick=()=>{if(pos>0){pos--;draw()}};
$("next").onclick=()=>{if(pos+1<pool.length){pos++;draw()}};
$("filter").onchange=filter;
function pack(){return JSON.stringify({schema:1,fingerprint,lessons})}
function restore(text){
 const d=JSON.parse(text);
 if(d.schema!==1||d.fingerprint!==fingerprint||!Array.isArray(d.lessons)||d.lessons.length>rows.length||
  new Set(d.lessons.map(t=>t.i)).size!==d.lessons.length||d.lessons.some(t=>!valid(t)||revealed.has(t.i)))throw Error("invalid");
 if(lessons.length)throw Error("active");
 lessons=d.lessons.map(({i,a,j})=>({i,a,j}));replay();draw()
}
$("save").onclick=()=>{
 const url=URL.createObjectURL(new Blob([pack()],{type:"application/json"})),link=element("a","");
 link.href=url;link.download="shop-lessons.json";link.click();setTimeout(()=>URL.revokeObjectURL(url),10000)
};
$("load").onchange=async e=>{
 const file=e.target.files[0];if(!file)return;e.target.value="";
 try{if(file.size>65536)throw Error("size");restore(await file.text());$("status").textContent="已恢复 "+lessons.length+" 条本机指导。"}
 catch(err){$("status").textContent=err.message==="active"?"请先导出当前指导，重新打开本页后再读入。":"文件不匹配、含无效选择或与本次已揭晓题目冲突。未修改指导。"}
};
$("meta").textContent="构建 "+data.build+"　·　"+rows.length+" 个历史决策";
replay();
for(const o of $("filter").options)o.disabled=!rows.some(r=>matches(o.value,r));
$("filter").value="all";filter();
</script></html>"""
