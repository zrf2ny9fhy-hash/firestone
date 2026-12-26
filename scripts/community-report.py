#!/usr/bin/env python3
"""Read aggregate community data with the developer's Wrangler session."""
import csv
import datetime
import html
import json
import os
import pathlib
import sqlite3
import subprocess
import sys
import time

base = pathlib.Path(__file__).resolve().parents[1] / 'cloudflare'
query = (base / 'community/report.sql').read_text()
modes = dict(Brawl='乱斗',Standard='标准', Wild='狂野', Twist='幻变', Arena='普通竞技场',
             Underground='地下竞技场', solo='战棋单人', duo='战棋双打')
classes = dict(zip('mage priest druid demonhunter deathknight paladin shaman warlock warrior rogue hunter'.split(),
                   '法师 牧师 德鲁伊 恶魔猎手 死亡骑士 圣骑士 萨满祭司 术士 战士 潜行者 猎人'.split()))
headers = ['模式','职业或英雄 ID','贡献设备数','对局样本','指标','比例','最近提交']

def selftest():
    db = sqlite3.connect(':memory:')
    db.row_factory = sqlite3.Row
    db.executescript((base/'community/schema.sql').read_text())
    assert not db.execute(query).fetchall()
    for i in range(4):
        counters = {'deck/Standard/warrior/all/game':[2,3],'deck/Standard/warrior/X/keep':[1,3],
                    'bg/solo/all/HERO_123/place':[1,0,0,1,1,0,0,1],'bg/duo/all/HERO_2/place':[1,2,0,2],
                    'arena/Underground/deathknight/all/game':[1,3]}
        if i < 2:
            counters['deck/Wild/mage/all/game']=[1,1]
            counters['deck/Standard/mage/all/game']=[0,1]
        db.execute('INSERT INTO snapshots VALUES (?,?,?)',(str(i),int(time.time())-(31*86400 if i==3 else 0),json.dumps(counters)))
    rows = {(r['mode'],r['subject']):(r['devices'],r['samples'],r['hits']) for r in db.execute(query)}
    assert rows['Standard','warrior']==(3,9,6) and rows['Standard','']==(3,11,6)
    assert rows['Wild','']==(2,2,None) and ('Wild','mage') not in rows
    assert rows['solo','HERO_123']==(3,12,6) and rows['duo','HERO_2']==(3,15,9)
    assert rows['Underground','deathknight']==(3,9,3)
    print('PASS community report, device threshold, expiration, game denominators, solo and duo placements')

def fetch(query=query):
    cmd = ['node_modules/.bin/wrangler','d1','execute','firestone-community-stats','--remote',
           '--config','community/wrangler.toml','--json','--command='+query]
    for attempt in range(3):
        try:
            p = subprocess.run(cmd,cwd=base,capture_output=True,text=True,timeout=50)
            if not p.returncode:
                return json.loads(p.stdout)[0]['results']
        except (subprocess.TimeoutExpired,ValueError,KeyError):
            pass
        time.sleep(2)
    sys.exit('无法更新社区统计。请检查网络和 Wrangler 登录状态，原报表未改动。')

def render(rows,folder):
    now = datetime.datetime.now().strftime('%Y-%m-%d %H:%M')
    data = []
    rows.sort(key=lambda r:(list(modes).index(r['mode']),bool(r['subject']),-r['samples']))
    for r in rows:
        mode = r['mode']
        label = classes.get(r['subject'],r['subject']) or '全部'
        if label.startswith(('=','+','-','@')):
            label = "'"+label
        rate = '样本不足' if r['hits'] is None or not r['samples'] else f"{r['hits']/r['samples']:.1%}"
        metric = {'solo':'前四率','duo':'前二率'}.get(mode,'胜率')
        data.append([modes[mode],label,r['devices'],r['samples'],metric,rate,
                     datetime.datetime.fromtimestamp(r['stamp']).strftime('%m-%d %H:%M')])
    folder.mkdir(parents=True,exist_ok=True)
    with (folder/'社区统计.csv').open('w',encoding='utf-8-sig',newline='') as f:
        csv.writer(f).writerows([headers]+data)
    def line(row,tag):
        return '<tr>'+''.join(f'<{tag}>{html.escape(str(v))}</{tag}>' for v in row)+'</tr>'
    totals = sum(r['samples'] for r in rows if not r['subject'])
    table = ''.join(line(r,'td') for r in data) or '<tr><td colspan="7">还没有有效对局。玩家可在「账号 → 管理贡献与数据源」中自愿开启贡献。</td></tr>'
    page = f'''<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>Firestone 社区统计</title>
<style>body{{background:#21141e;color:#f3dcc3;font:15px/1.7 system-ui;margin:6% auto;width:90%;max-width:1080px}}
h1,b,th,a{{color:#ffb948}}a{{float:right}}table{{width:100%;border-spacing:0;background:#351c2e;border-radius:12px}}
td,th{{padding:13px;text-align:left;border-bottom:1px solid #53394e}}tr:hover{{background:#49223d}}
p{{color:#d9c3ab}}strong{{font-size:28px}}</style>
<a href="社区统计.csv" download>导出 CSV ↓</a><a href="扩展统计.html" style="margin-right:24px">查看扩展统计 →</a><b>FIRESTONE　/　开发者</b>
<h1>社区战绩概览</h1><strong>{totals:,} 场</strong>　有效贡献中的对局样本　·　更新于 {now}
<p>按模式汇总最近 30 天提交的各设备最新历史快照，含更早的对局。设备数按贡献标识去重，不能当作玩家人数。每个模式的「全部」已包含下方明细。</p>
<table>{line(headers,'th')}{table}</table>
<p>至少 3 个贡献标识才展示对应比例和明细。数据由客户端提交，未经官方逐局验证。双打以队伍名次计算。<br>仅查询自愿贡献的社区汇总。双击「刷新社区统计.command」更新。</p></html>'''
    (folder/'社区统计.html').write_text(page,encoding='utf-8')

metrics = dict(game='总体',versus='对阵职业',order='先后手',minutes='时长（分钟）',turns='结束回合',
               list='套牌指纹',included='携带',drawn='抽到',played='打出',keep='留牌率',kept='留牌后',
               swapped='换牌后',hero='英雄',heroPick='选将率',firstPlace='第一率',round='进入回合',
               tavern='回合_酒馆等级',seen='己方使用',final='最终阵容',pick='选择率')
ranks = dict(unknown='未知',bronze='青铜',silver='白银',gold='黄金',platinum='白金',
             diamond='钻石',legend='传说',unranked='未评级')
def label(rank):
    if rank.startswith('mmr'):
        v = int(rank[3:])*1000
        return f'{v}–{v+999}' if v<20000 else '20000+'
    return ranks.get(rank,rank)

def dashboard(folder,title,columns,rows,description,extra=''):
    folder.mkdir(parents=True,exist_ok=True)
    with (folder/(title+'.csv')).open('w',encoding='utf-8-sig',newline='') as f:
        writer = csv.writer(f)
        writer.writerow(columns)
        for row in rows:
            writer.writerow(["'"+str(x) if str(x).startswith(('-','+','=','@')) else x for x in row])
    def cells(row,tag):
        return '<tr>'+''.join(f'<{tag}>{html.escape(str(v))}</{tag}>' for v in row)+'</tr>'
    options = ''.join('<select><option value="">'+col+' · 全部</option>'+''.join(
        '<option>'+html.escape(str(x))+'</option>' for x in sorted({r[i] for r in rows}))+'</select>'
        for i,col in enumerate(columns[:5]))
    stamp = datetime.datetime.now().strftime('%Y-%m-%d %H:%M')
    page = f'''<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>{title}</title>
<style>body{{background:#21141e;color:#f3dcc3;font:14px/1.65 system-ui;margin:4% auto;width:94%}}
a,b,th,output{{color:#ffb948}}nav{{display:flex;gap:24px}}table{{width:100%;border-collapse:collapse;background:#361d2e}}
td,th{{padding:10px;text-align:left;border-bottom:1px solid #54394c;max-width:300px;overflow-wrap:anywhere}}
th{{background:#48223a;position:sticky;top:0}}tr:hover{{background:#49223d}}
select,input{{padding:9px;margin:0 7px 12px 0;border:1px solid #79516b;background:#381f33;color:#f3dcc3;border-radius:6px;max-width:200px}}
p{{color:#d9c3ab}}section{{overflow:auto;max-height:65vh}}</style>
<nav><b>FIRESTONE　/　开发者</b><a href="社区统计.html">社区概览</a><a href="扩展统计.html">扩展统计</a>
<a href="{title}.csv" download>下载完整 CSV</a>{extra}</nav>
<h1>{title}</h1><p>{description}　·　{stamp}</p>
{options}<input type="search" placeholder="搜索卡牌、套牌或关键词"> <output></output>
<section><table><thead>{cells(columns,"th")}</thead><tbody>{''.join(cells(row,'td') for row in rows)}</tbody></table></section>
<p id="empty">暂无符合条件的样本。</p>
<script>
const filters=[...document.querySelectorAll('select')], search=document.querySelector('input');
function update(){{
 let n=0;
 for(const tr of document.querySelectorAll('tbody tr')){{
   tr.hidden=!filters.every((s,i)=>!s.value||s.value===tr.cells[i].textContent)||!tr.textContent.toLowerCase().includes(search.value.toLowerCase());
   if(!tr.hidden)n++;
 }}
 document.querySelector('output').textContent=n+' 条';
 document.querySelector('#empty').hidden=n>0;
}}
document.addEventListener('input',update);update();
</script></html>'''
    (folder/(title+'.html')).write_text(page,encoding='utf-8')

def advanced(folder,records):
    rows=[]
    for r in records:
        mode,build,rank,hero,metric,value=r['dimension'].split('/')
        rate = '前四率' if mode=='solo' else '前二率' if mode=='duo' else '胜率'
        if metric in ('pick','keep','heroPick','firstPlace'):
            rate = metrics[metric]
        subject = dict(first='先手',second='后手',all='全部',unknown='未知',**classes)
        rows.append([modes[mode],subject.get(build,build),label(rank),subject.get(hero,hero),metrics[metric],
                     subject.get(value,value),r['devices'],r['samples'],rate,f"{r['hits']/r['samples']:.1%}"])
    dashboard(folder,'扩展统计',['模式','版本','分段','职业','统计项','对象','设备','样本','指标','比例'],rows,
              '每项至少 3 个贡献标识，按样本量取前 10000 项。套牌指纹按完整卡表分组。卡牌和英雄显示游戏 ID。各项分母独立，不能相加。')

def training(folder):
    import re
    template = (base/'community/training.sql').read_text()
    cursor = ''
    rows=[]
    folder.mkdir(parents=True,exist_ok=True)
    temp=folder/'.training.partial'
    try:
        with temp.open('w',encoding='utf-8') as f:
            while True:
                batch=fetch(template.replace('CURSOR',cursor))
                for entry in batch:
                    owner,key=entry['contributor'],entry['sample']
                    if not re.fullmatch('[0-9a-f]{84}',owner+key) or owner+key<=cursor:
                        raise ValueError('invalid cursor')
                    cursor=owner+key
                    g=json.loads(entry['payload'])
                    f.write(json.dumps(dict(contributor=owner,sample=key,**g),ensure_ascii=False)+'\n')
                    answer={'win':'胜','loss':'负','placed':str(g.get('placement',''))+' 名'}[g['outcome']]
                    rows.append([modes[g['mode']],g['build'],label(g['rank']),classes.get(g['hero'],g['hero']),answer,
                                 owner,key,len(g['events']),g.get('turns','—'),g.get('seconds','—')])
                if len(batch)<100:
                    break
        temp.replace(folder/'训练样本.jsonl')
    finally:
        temp.unlink(missing_ok=True)
    dashboard(folder,'逐局样本',['模式','版本','分段','职业或英雄','结果','贡献编号','样本编号','事件','回合','秒'],rows,
              '仅含单独同意 AI 训练的设备。每条样本的观测事件见 JSONL。不要公开此文件。训练前重新导出并清理已撤回的旧副本。',
              '<a href="训练样本.jsonl" download>训练样本 JSONL</a>')

if __name__ == '__main__':
    os.umask(0o077)
    if sys.argv[1:] == ['--test']:
        selftest()
    elif len(sys.argv)==3 and sys.argv[1]=='--training':
        training(pathlib.Path(sys.argv[2]))
    elif len(sys.argv)==2:
        folder=pathlib.Path(sys.argv[1])
        advanced(folder,fetch((base/'community/analytics.sql').read_text()))
        render(fetch(),folder)
    else:
        sys.exit('请指定报表输出目录')
