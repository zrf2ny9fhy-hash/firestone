#!/usr/bin/env python3
"""Build the local FirestoneUIPrototype reference library snapshot.
Sources (from @firestone-hs/reference-data@3.0.167):
  - https://registry.npmjs.org/@firestone-hs/reference-data/-/reference-data-3.0.167.tgz
  - https://static.zerotoheroes.com/data/cards/cards_enUS.gz.json (URL in all-cards.service.js)
"""
import json, re, hashlib, sys
from pathlib import Path

SRC = Path('/tmp/refdata-dl')
OUT = Path(__file__).resolve().parents[1] / 'Sources/FirestoneUIPrototype/Resources/ReferenceLibrary/reference_library.json'
raw_path = SRC / 'cards_enUS.gz.json'
sets_js = (SRC / 'package/dist/models/reference-cards/reference-sets.js').read_text()
sets_block = re.search(r"exports\.sets = \[(.*?)\n\];", sets_js, re.S).group(1)
chunks = sets_block.split('id: ')[1:]
set_names, minis = {}, {}
for ch in chunks:
    sid = re.match(r"['\"]([^'\"]+)", ch).group(1)
    nm = re.search(r"name: (?:`([^`]*)`|'([^']*)')", ch)
    set_names[sid] = (nm.group(1) or nm.group(2)) if nm else sid
    mm = re.search(r"miniSetFor: ['\"]([^'\"]+)", ch)
    if mm: minis.setdefault(mm.group(1), []).append(sid)

def with_minis(base_ids):
    return [s for b in base_ids for s in ([b] + minis.get(b, []))]

std_bases = ['core','gift','whizbangs_workshop','perils_in_paradise','great_dark_beyond','into_the_emerald_dream','lost_city_of_ungoro','across_the_timeways']
arena_bases = ['across_the_timeways','lost_city_of_ungoro','into_the_emerald_dream','caverns_of_time','taverns_of_time','titans','the_sunken_city','gift']
standard_sets = with_minis(std_bases)
arena_sets = with_minis(arena_bases)
wild_sets = list(set_names)

D = json.loads(raw_path.read_text())
by_dbf = {c.get('dbfId'): c for c in D if c.get('dbfId') is not None}
allowed_types = {'Minion','Spell','Weapon','Location'}
basic_keys = ['id','name','set','type','cost','attack','health','text','rarity','classes','spellSchool','races','mechanics','minionType','durability']

def card_obj(c):
    o = {k: c.get(k) for k in basic_keys if c.get(k) is not None}
    o['setName'] = set_names.get(c.get('set','').lower(), c.get('set'))
    if c.get('additionalCosts'): o['runeCosts'] = c.get('additionalCosts')
    st = c.get('set','').lower()
    o['isStandard'] = st in standard_sets
    o['isWild'] = st in wild_sets
    o['isArena'] = st in arena_sets
    return o

wild_cards = []
seen = set()
for c in D:
    if not c.get('collectible') or c.get('type') not in allowed_types: continue
    st = c.get('set','').lower()
    if st not in wild_sets: continue
    if c['id'] in seen: continue
    seen.add(c['id']); wild_cards.append(card_obj(c))

heroes = []
for c in D:
    if c.get('set') != 'Battlegrounds' or c.get('type') != 'Hero' or c.get('battlegroundsHeroSkin'): continue
    if not c.get('battlegroundsHero'): continue
    hp = by_dbf.get(c.get('tags',{}).get('HERO_POWER'))
    heroes.append({
        'id': c['id'], 'name': c['name'], 'health': c.get('health',30), 'armor': c.get('armor',0),
        'classes': c.get('classes', ['NEUTRAL']), 'heroPower': ({
            'name': hp.get('name'), 'text': hp.get('text',''), 'cost': hp.get('cost')
        } if hp else None)
    })

trinkets = []
for c in D:
    if c.get('set') != 'Battlegrounds' or c.get('type') != 'Battleground_trinket': continue
    trinkets.append({
        'id': c['id'], 'name': c['name'], 'text': c.get('text',''), 'cost': c.get('cost'),
        'slot': 'Greater' if c.get('spellSchool') == 'GREATER_TRINKET' else 'Lesser',
        'isBaconPool': bool(c.get('isBaconPool')), 'mechanics': c.get('mechanics', [])
    })

minions = []
for c in D:
    if c.get('set') != 'Battlegrounds' or c.get('type') != 'Minion': continue
    if c.get('techLevel') is None and not c.get('isBaconPool'): continue
    minions.append({
        'id': c['id'], 'name': c['name'], 'text': c.get('text',''), 'tier': c.get('techLevel') or 1,
        'attack': c.get('attack',0), 'health': c.get('health',1), 'races': c.get('races', []),
        'isBaconPool': bool(c.get('isBaconPool')), 'mechanics': c.get('mechanics', [])
    })

out = {
    'meta': {
        'source': '@firestone-hs/reference-data@3.0.167',
        'referenceDataSha256': hashlib.sha256((SRC/'reference-data.tgz').read_bytes()).hexdigest() if (SRC/'reference-data.tgz').exists() else None,
        'cardsJsonSha256': hashlib.sha256(raw_path.read_bytes()).hexdigest(),
        'cardsUrl': 'https://static.zerotoheroes.com/data/cards/cards_enUS.gz.json',
        'generated': '2026-12-20',
        'definitions': {
            'card': 'collectible && type in Minion/Spell/Weapon/Location and set in reference-data wildSets; Standard/Arena via standardSets/arenaSets',
            'hero': 'set=Battlegrounds, type=Hero, battlegroundsHeroSkin falsy, battlegroundsHero truthy',
            'trinket': 'set=Battlegrounds, type=Battleground_trinket; slot from spellSchool LESSER_TRINKET/GREATER_TRINKET',
            'minion': 'set=Battlegrounds, type=Minion, with techLevel (isBaconPool marks current pool)'
        },
        'standardSets': standard_sets, 'arenaSets': arena_sets, 'wildSets': wild_sets,
        'counts': {'cards': len(wild_cards), 'standard': sum(1 for c in wild_cards if c['isStandard']),
                   'arena': sum(1 for c in wild_cards if c['isArena']), 'heroes': len(heroes),
                   'trinkets': len(trinkets), 'trinketsCurrent': sum(1 for t in trinkets if t['isBaconPool']),
                   'minions': len(minions), 'minionsCurrent': sum(1 for t in minions if t['isBaconPool'])}
    },
    'setNames': set_names,
    'cards': wild_cards, 'heroes': heroes, 'trinkets': trinkets, 'minions': minions
}
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(',',':')))
print('wrote', OUT, OUT.stat().st_size, 'bytes')
print(out['meta']['counts'])
