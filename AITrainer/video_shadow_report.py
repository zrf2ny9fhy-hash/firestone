"""Private, standalone review of next-action scores on a fixed holdout."""
import json


def render(report: dict) -> str:
    """Build a local viewer. Keep paths and any extra training metadata out."""
    if report["schema"] != 1 or report["source"] not in ("synthetic", "reviewed"):
        raise ValueError("unsupported video report")
    data = {key: report[key] for key in ("build", "source")}
    counts = report.get("directoryRooms", {})
    data["directoryRooms"] = {k: counts[k] for k in ("learn", "holdout", "challenge")
                              if type(counts.get(k)) is int and counts[k] >= 0}
    data["gameKinds"] = {k: v for k, v in report.get("gameKinds", {}).items()
                         if k.isdecimal() and v in ("personal", "stream", "tournament")}
    data["rounds"] = []
    for item in report["rounds"]:
        row = {key: item[key] for key in ("step", "learnedGames", "learnedClips")}
        row["holdout"] = {key: item["holdout"][key] for key in ("count", "top1", "top3", "loss")}
        if "challenge" in item:
            row["challenge"] = {key: item["challenge"][key] for key in ("count", "top1", "top3")}
        for key in ("examples", "beforeExamples", "challengeExamples"):
            row[key] = [
                dict(game=x["game"], clip=x["clip"], actual=x["actual"],
                     choices=[[name, prob] for name, prob in x["choices"][:3]])
                for x in item.get(key, [])
            ]
        data["rounds"].append(row)
    # JSON script blocks still honor HTML's closing script tag.
    payload = json.dumps(data, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    payload = payload.translate({ord(c): f"\\u{ord(c):04x}" for c in "<>&\u2028\u2029"})
    return _PAGE.replace("__PAYLOAD__", payload)


_PAGE = """<!doctype html>
<html lang="zh-CN"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>酒馆战棋 · 跟练复盘</title>
<style>
:root{color-scheme:dark;--gold:#ffca79;--muted:#d1b8ca;--line:#58344c;--jade:#91e3c4}
*{box-sizing:border-box}
body{margin:0;color:#fff0df;background:radial-gradient(ellipse at 20% 0,#402038,transparent 65%),#190f1a;
font:15px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;font-variant-numeric:tabular-nums}
main{width:min(1080px,94%);margin:auto;padding:34px 0 52px;overflow-wrap:anywhere}
h1,h2,p{margin:0}h1{font-size:clamp(26px,4vw,38px);letter-spacing:1px;margin:8px 0}h2{font-size:19px}
p,small,footer{color:var(--muted)}small,footer{font-size:13px}
.flex{display:flex;align-items:center;gap:10px;justify-content:space-between;flex-wrap:wrap}
#source{font-size:14px;color:var(--jade);font-weight:700;border:1px solid currentColor;padding:4px 12px;border-radius:6px}
#source.test{background:var(--gold);color:#341628;border-color:var(--gold)}
header{margin-bottom:22px}
section{border:1px solid var(--line);border-radius:16px;background:#2c1829;padding:clamp(14px,2vw,24px);min-width:0}
button,select{font:inherit;background:#48233e;border:1px solid #7b4a67;color:inherit;border-radius:8px;padding:6px 12px;cursor:pointer;max-width:100%}
button:hover:enabled,select:hover{border-color:var(--gold)}
button:focus-visible,select:focus-visible,input:focus-visible{outline:2px solid var(--gold);outline-offset:3px}
button:disabled{opacity:.38;cursor:default}
label{cursor:pointer}input{accent-color:var(--gold)}
#round{margin-left:7px}
.metrics{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px;margin-top:16px}
.metrics div{background:#3b2035;padding:12px 16px;border-radius:10px}
.metrics b{display:block;color:var(--gold);font-size:clamp(22px,3.3vw,30px)}
.split{display:grid;grid-template-columns:1.1fr 1fr;gap:16px;margin:16px 0}
#position{display:block;margin-top:16px;color:var(--gold)}
ol{padding:0;list-style:none;margin:14px 0}
li{display:grid;grid-template-columns:22px minmax(52px,auto) 1fr 66px;gap:10px;align-items:center;padding:9px 0}
li strong{text-align:right}li:first-child strong,li:first-child b{color:var(--gold)}
progress{appearance:none;width:100%;min-width:0;height:9px;border:none;background:#543349;accent-color:#d282bd}
progress,progress::-webkit-progress-bar{background:#543349;border-radius:8px}
progress::-webkit-progress-value{background:#d282bd;border-radius:8px}
li:first-child progress::-webkit-progress-value{background:var(--gold)}
.answer{background:#201220;border-radius:10px;padding:14px;margin-bottom:16px;min-height:70px}
#reveal{background:var(--gold);color:#321421;font-weight:bold}
#result{font-weight:600;color:#ffb190}#result.hit{color:var(--jade)}
.scroll{overflow:auto;max-height:320px;margin:12px 0}
table{width:100%;border-collapse:collapse;text-align:right;white-space:nowrap;font-size:14px}
th,td{padding:8px 7px;border-bottom:1px solid var(--line)}
th{font-weight:500;color:var(--muted);position:sticky;top:0;background:#2c1829}
th:first-child,td:first-child{text-align:left}
td button{padding:2px 9px;font-size:14px}
tr.active{background:#4a263e;color:var(--gold)}tr.active button{border-color:var(--gold)}
#timeline{color:var(--gold);margin-top:10px}
[hidden]{display:none!important}
@media(max-width:850px){.split{grid-template-columns:1fr}}
@media(max-width:540px){main{padding-top:18px}.metrics{gap:6px}.metrics div{padding:8px}.metrics small,table{font-size:12px}
.metrics b{font-size:20px}th,td{padding:7px 4px}button,select{padding:6px 9px}.flex{gap:7px}li{gap:6px}}
</style></head><body><main>
<header><div class="flex"><span id="source"></span><small id="build"></small></div>
<h1>酒馆战棋 · 跟练复盘</h1>
<p>用同一批留出样本，比较每学完一局后对下一步动作类型的预测。命中率衡量与示范动作的一致程度，无法推算胜率或名次。</p></header>
<noscript>请在启用 JavaScript 的浏览器中打开这份离线报告。</noscript>
<div id="content" hidden>
<section>
<div class="flex"><div><h2>留出集表现</h2><p id="summary"></p></div>
<label>查看轮次<select id="round"></select></label></div>
<div class="metrics">
<div><small>首选命中率</small><b id="top1"></b><small id="delta1"></small></div>
<div><small>前三命中率</small><b id="top3"></b><small id="delta3"></small></div>
<div><small>交叉熵损失</small><b id="loss"></b><small>越低越好</small></div>
</div>
<div id="extra" hidden style="margin-top:16px;border-top:1px solid var(--line);padding-top:12px">
<div class="flex"><h2>精彩片段挑战</h2><button id="inspect">逐条查看</button></div>
<div id="challenge"></div><small>精选片段只考察特殊场面，单独计分。它们不参与训练，也不计入上方留出集。</small>
</div></section>
<div class="split">
<section><div class="flex"><h2>逐条核对</h2><label><input id="diff" type="checkbox"> 仅看首选分歧</label></div>
<div class="flex" style="margin-top:12px"><select id="stream" aria-label="切换核对样本">
<option value="held">固定留出局</option><option value="before">本轮学前预测</option>
</select><button id="play">连续揭晓</button></div>
<small id="scope"></small>
<small id="position" aria-live="polite"></small>
<div id="example"><ol id="choices" aria-label="模型前三项预测及概率"></ol>
<div class="answer flex"><span id="result" aria-live="polite"></span><button id="reveal"></button></div>
<div class="flex"><button id="prev">← 上一条</button><small id="counter"></small><button id="next">下一条 →</button></div>
<p id="timeline"></p></div>
</section>
<section><h2>逐局学习轨迹</h2><small>第 0 轮为未训练基线。点轮次切换。表格只统计固定留出局。</small>
<div class="scroll"><table><thead><tr><th>轮次</th><th>已学局数</th><th>首选</th><th>前三</th><th>损失</th></tr></thead>
<tbody id="history"></tbody></table></div>
<small>默认保留同一条样本。筛选后若该条不在列表内，将展示首条符合条件的记录。</small>
</section></div></div>
<p id="empty" hidden>暂无留出集评测结果。</p>
<footer>本地离线报告 · 只展示匿名编号、预测与标签。不会连接直播间、采集画面或操作游戏。</footer>
</main>
<script type="application/json" id="data">__PAYLOAD__</script>
<script>
'use strict';
const $=id=>document.getElementById(id);
const {source,build,rounds,gameKinds,directoryRooms}=JSON.parse($('data').textContent);
const kinds={personal:'本机',stream:'主播',tournament:'赛事'};
const test=source==='synthetic';
$('source').textContent=test?'合成数据测试 · 仅验证流程，不能代表真实水平':'已审核示范 · 离线评测';
$('source').classList.toggle('test',test);
if(Object.values(directoryRooms).some(n=>n>0)){
  const el=document.createElement('small');
  el.textContent='已匹配目录房间 · 学习 '+(directoryRooms.learn||0)+' · 留出 '+(directoryRooms.holdout||0)+
    ' · 精选 '+(directoryRooms.challenge||0)+'　仅统计有编号的房间';
  document.querySelector('header').append(el);
}
$('build').textContent='游戏构建号 '+build;
const pct=v=>(100*v).toFixed(1)+'%';
const key=x=>JSON.stringify([x.game,x.clip]);
const first=x=>x.choices[0]?.[0];
const base=rounds.find(r=>r.step===0);
const initial=new Map([...(base?.examples||[]),...(base?.challengeExamples||[])].map(x=>[key(x),x]));
if(base?.challenge)$('stream').add(new Option('精彩片段挑战','challenge'));
const change=(v,k)=>{
  if(!base)return '未提供第 0 轮';
  const d=+(100*(v-base.holdout[k])).toFixed(1);
  return d===0?'与第 0 轮持平':(d>0?'较基线 +':'较基线 ')+d.toFixed(1)+' 个百分点';
};
function tag(type,text){const el=document.createElement(type);el.textContent=text;return el}
let examples=[],pos=0,revealed=false,timer=null;
function pause(){
  clearInterval(timer);
  timer=null;
  $('play').textContent='连续揭晓';
}
document.addEventListener('visibilitychange',()=>{if(document.hidden)pause()});
function show(){
  revealed=false;
  const x=examples[pos];
  $('example').hidden=!x;
  $('play').disabled=!x;
  if(!x){
    $('position').textContent=$('diff').checked?'本轮没有符合条件的分歧样本。':'本轮没有可展示的样本。';
    return;
  }
  const kind=kinds[gameKinds[x.game]];
  $('position').textContent=(kind?((test?'模拟':'')+kind+' · '):'')+'匿名对局 '+x.game+'　·　样本 '+x.clip;
  $('counter').textContent=(pos+1)+' / '+examples.length;
  $('prev').disabled=pos===0;
  $('next').disabled=pos+1>=examples.length;
  $('choices').replaceChildren();
  x.choices.forEach(([name,value],i)=>{
    const li=tag('li',''),bar=document.createElement('progress');
    bar.max=1;bar.value=value;bar.setAttribute('aria-label',name+' '+pct(value));
    li.append(tag('small',i+1),tag('b',name),bar,tag('strong',pct(value)));
    $('choices').append(li);
  });
  $('result').classList.remove('hit');
  $('result').textContent=test?'合成标签已隐藏':'人工标签已隐藏';
  $('reveal').textContent='揭晓标签';
  const prior=initial.get(key(x));
  $('timeline').textContent=prior && first(prior) && first(x)
    ? '同一条的首选变化　'+first(prior)+' → '+first(x) : '';
}
function selectRound(i){
  pause();
  const r=rounds[i],h=r.holdout,old=examples[pos];
  $('round').selectedIndex=i;
  Array.from($('history').rows).forEach((row,j)=>row.classList.toggle('active',i===j));
  $('summary').textContent='累计学习 '+r.learnedGames+' 局 · '+r.learnedClips+' 条　留出 '+h.count+' 条';
  for(const k of [1,3]){
    $('top'+k).textContent=pct(h['top'+k]);
    $('delta'+k).textContent=change(h['top'+k],'top'+k);
  }
  $('loss').textContent=h.loss.toFixed(3);
  const c=r.challenge;
  $('extra').hidden=!c;
  if(c)$('challenge').textContent=c.count+' 条 · 首选 '+pct(c.top1)+' · 前三 '+pct(c.top3);
  const selected=$('stream').value;
  const available={held:r.examples,before:r.beforeExamples,challenge:r.challengeExamples}[selected];
  $('scope').textContent={
    before:r.step===0?'第 0 轮尚未开始学习，请选择后续轮次。':'先预测这一整局，再用这局标签更新模型。',
    held:'同一组样本只用于对照，不参与更新。',
    challenge:'这里只看精选片段，不据此推算整局表现。'
  }[selected];
  examples=$('diff').checked?available.filter(x=>first(x)!==x.actual):available;
  pos=old?Math.max(0,examples.findIndex(x=>key(x)===key(old))):0;
  show();
}
rounds.forEach((r,i)=>{
  $('round').add(new Option('第 '+r.step+' 轮'+(r.step===0?' · 未训练':''),i));
  const row=tag('tr',''),td=tag('td',''),btn=tag('button',r.step);
  btn.setAttribute('aria-label','查看第 '+r.step+' 轮');
  btn.onclick=()=>selectRound(i);
  td.append(btn);row.append(td);
  for(const value of [r.learnedGames,pct(r.holdout.top1),pct(r.holdout.top3),r.holdout.loss.toFixed(3)])
    row.append(tag('td',value));
  $('history').append(row);
});
$('round').onchange=$('diff').onchange=$('stream').onchange=()=>selectRound($('round').selectedIndex);
$('inspect').onclick=()=>{$('stream').value='challenge';$('stream').onchange();$('stream').focus()};
$('prev').onclick=()=>{pause();if(pos>0){pos--;show()}};
$('next').onclick=()=>{pause();if(pos+1<examples.length){pos++;show()}};
function reveal(){
  if(revealed){show();return}
  const x=examples[pos],rank=x.choices.findIndex(([name])=>name===x.actual);
  $('result').classList.toggle('hit',rank===0);
  $('result').textContent=(test?'合成标签　':'人工标签　')+x.actual+' · '+(rank<0?'未进前三':'排第 '+(rank+1));
  $('reveal').textContent='隐藏标签';
  revealed=true;
};
$('reveal').onclick=()=>{pause();reveal()};
$('play').onclick=()=>{
  if(timer!==null){pause();return}
  if(!examples.length)return;
  if(pos===examples.length-1 && revealed)pos=0;
  show();
  $('play').textContent='暂停';
  timer=setInterval(()=>{
    if(!revealed){reveal();if(pos===examples.length-1)pause()}
    else if(pos+1<examples.length){pos++;show()}
    else pause();
  },1800);
};
if(rounds.length){$('content').hidden=false;selectRound(rounds.length-1)}
else $('empty').hidden=false;
</script></body></html>"""
