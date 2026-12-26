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
modes = dict(Standard='标准', Wild='狂野', Twist='幻变', Arena='普通竞技场',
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

def fetch():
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
<a href="社区统计.csv" download>导出 CSV ↓</a><b>FIRESTONE　/　开发者</b>
<h1>社区战绩概览</h1><strong>{totals:,} 场</strong>　有效贡献中的对局样本　·　更新于 {now}
<p>按模式汇总最近 30 天提交的各设备最新历史快照，含更早的对局。设备数按贡献标识去重，不能当作玩家人数。每个模式的「全部」已包含下方明细。</p>
<table>{line(headers,'th')}{table}</table>
<p>至少 3 个贡献标识才展示对应比例和明细。数据由客户端提交，未经官方逐局验证。双打以队伍名次计算。<br>仅查询自愿贡献的社区汇总。双击「刷新社区统计.command」更新。</p></html>'''
    (folder/'社区统计.html').write_text(page,encoding='utf-8')

if __name__ == '__main__':
    os.umask(0o077)
    if sys.argv[1:] == ['--test']:
        selftest()
    elif len(sys.argv)==2:
        render(fetch(),pathlib.Path(sys.argv[1]))
    else:
        sys.exit('请指定报表输出目录')
