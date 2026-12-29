"""Self-contained, local comparison of structured recruit models."""
import json


def render(build, examples):
    payload = json.dumps(dict(build=build, rows=examples), allow_nan=False, separators=(",", ":"))
    return PAGE.replace("__DATA__", payload.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026"))


PAGE = """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>酒馆战棋 · 真实决策复盘</title>
<style>
:root{color-scheme:dark;--gold:#ffd281;--grey:#c7afc5;--line:#57334d}
*{box-sizing:border-box}body{background:radial-gradient(ellipse at top,#402037,#190f1a 80%);color:#fff4ec;
font:15px/1.55 -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif;font-variant-numeric:tabular-nums}
main{max-width:1050px;margin:36px auto;padding:0 16px}h1{font-size:32px;margin:10px 0}
small,p{color:var(--grey);margin:6px 0}small{font-size:13px}h2{font-size:18px;margin:6px 0}
.top,.toolbar{display:flex;gap:10px;align-items:center;justify-content:space-between;flex-wrap:wrap}
section,article{border:1px solid var(--line);border-radius:16px;padding:18px;background:#2b182a}
.grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px;margin:18px 0}
article b,.accent{color:var(--gold)}article b{font-size:24px;display:block}
button,select{font:inherit;color:inherit;background:#47263d;border:1px solid #7c4a69;border-radius:8px;
padding:7px 14px;cursor:pointer}button:hover,select:hover{border-color:var(--gold)}
button:disabled{opacity:.4;cursor:default}.cta{font-weight:650;color:#35132d;background:var(--gold)}
#context{font-size:17px;margin-top:22px;line-height:1.8}
#picks article{padding:15px;background:#391f34}
#answer{display:flex;gap:10px;flex-wrap:wrap;align-items:center;min-height:45px}
#reality{font-size:17px;font-weight:bold;color:#9ce6c6}
#summary{margin:12px 0 0}footer{margin-top:16px;color:var(--grey);font-size:13px}
@media(max-width:710px){.grid{grid-template-columns:1fr;gap:8px}article,section{padding:12px}main{margin:16px 0}h1{font-size:25px}article b{font-size:19px}button,select{padding:6px 9px}}
</style></head><body><main>
<div class="top"><b class="accent">本机真实记录 · 开发验证</b><small id="build"></small></div>
<h1>加上费用信息，AI 会改选什么？</h1>
<p>先看模型猜测，再揭晓当时的实际操作。同一阶段的模型只用更早的对局分组训练。历史选择是模仿目标，命中率不能推算胜率。</p>
<div id="totals" class="grid"></div>
<section><div class="toolbar"><h2>逐步对照</h2>
<select id="filter" aria-label="筛选决策"><option value="all">全部决策</option><option value="after_sell">卖出后</option><option value="after_refresh">刷新后</option>
<option value="diff">费用模型改选</option>
<option value="gain">费用模型改对</option><option value="lost">费用模型改错</option><option value="spell">实际购买法术</option></select>
<div><button id="prev">← 上一条</button> <button id="next">下一条 →</button></div></div>
<p id="summary"></p>
<div id="step"><div id="context"></div><div class="grid" id="picks"></div>
<div id="answer"><button class="cta" id="show">揭晓实际操作</button><span id="reality" aria-live="polite"></span></div></div>
</section>
<footer>顶部统计随筛选更新。「卖出后」和「刷新后」仅看同一局、同一回合中紧接该动作的多选决策，跳过断点。<br>这是对已看过的旧回放做的滚动验证，最后一个分组始终隔离。每步都以当时的可见状态为准，没有接管游戏。概率是模型分配给合法动作的相对权重。未记录的动作类型不在本轮比较中。</footer>
</main>
<script type="application/json" id="payload">__DATA__</script>
<script>
const $=id=>document.getElementById(id), {rows,build}=JSON.parse($('payload').textContent);
const names=['买随从','买法术','出售','刷新','升级'],nets={base:'原始特征',prices:'加入费用',blend:'等权混合'};
const first=v=>v.indexOf(Math.max(...v)),hit=(r,k)=>first(r.scores[k])===r.actual;
const pct=x=>(x*100).toFixed(1)+'%';
const filters={all:()=>true,after_sell:r=>r.previous==='sell',after_refresh:r=>r.previous==='refresh',
diff:r=>first(r.scores.base)!==first(r.scores.prices),
gain:r=>!hit(r,'base')&&hit(r,'prices'),lost:r=>hit(r,'base')&&!hit(r,'prices'),spell:r=>r.actual===1};
function card(target,a,b,c){const e=document.createElement('article');
for(const [tag,text] of [['small',a],['b',b],['p',c]]){const n=document.createElement(tag);n.textContent=text;e.append(n)}
$(target).append(e);return e}
$('build').textContent='游戏构建号 '+build;
let list=rows,i=0,revealed=false;
function totals(){
 $('totals').replaceChildren();
 const optional=list.filter(r=>r.canRefresh);
 const again=optional.filter(r=>r.actual===3),stop=optional.filter(r=>r.actual!==3);
 for(const [k,title] of Object.entries(nets)){
   if(!list.length){card('totals',title,'—','无匹配记录');continue}
   const score=list.filter(r=>hit(r,k)).length,loss=list.reduce((x,r)=>x-Math.log(r.scores[k][r.actual]),0)/list.length;
   const tile=card('totals',title,pct(score/list.length),score+' / '+list.length+' 次 · 平均损失 '+loss.toFixed(3));
   if($('filter').value==='after_refresh'&&optional.length){
     const note=document.createElement('small'),roll=r=>first(r.scores[k])===3;
     note.textContent='可再刷时，猜中连刷 '+again.filter(roll).length+' / '+again.length+
       ' 次，误报连刷 '+stop.filter(roll).length+' / '+stop.length+' 次';
     tile.append(note);
   }
 }
}
function draw(){
 const r=list[i];revealed=false;$('reality').textContent='';$('show').textContent='揭晓实际操作';
 $('prev').disabled=!i;$('next').disabled=i+1>=list.length;$('step').hidden=!r;
 $('summary').textContent=r?'第 '+(i+1)+' / '+list.length+' 条 · 第 '+r.fold+' 轮验证 · 第 '+r.turn+' 回合':'没有符合条件的决策';
 if(!r)return;
 const prior=r.previous==='sell'?'上一步卖出　':r.previous==='refresh'?'上一步刷新　':'';
 $('context').textContent=prior+'酒馆 '+r.tier+' 星　金币 '+(r.gold??'未知')+'　手牌 '+r.hand+' 张　场上 '+r.board+' 个随从';
 $('picks').replaceChildren();
 for(const [k,title] of Object.entries(nets)){
   const p=r.scores[k],best=first(p);
   const rest=p.map((v,j)=>({v,j})).filter(x=>x.v>0&&x.j!==best).sort((x,y)=>y.v-x.v);
   card('picks',title,names[best]+' '+pct(p[best]),rest.map(x=>names[x.j]+' '+pct(x.v)).join(' · '));
 }
}
$('filter').onchange=()=>{list=rows.filter(filters[$('filter').value]);i=0;totals();draw()};
$('prev').onclick=()=>{if(i>0){i--;draw()}};
$('next').onclick=()=>{if(i+1<list.length){i++;draw()}};
$('show').onclick=()=>{revealed=!revealed;$('show').textContent=revealed?'隐藏实际操作':'揭晓实际操作';
 $('reality').textContent=revealed?'实际选择　'+names[list[i].actual]:''};
totals();draw();
</script></body></html>"""
