# REA / Craft 数据源：Standard/Wild/Arena 卡牌库 · BG Hero · Trinket · Minion

## 问题 / 证据
- 用户要求向 REA 与 Craft 取证建立这些库，并一一对应接入 App。
- Craft question 更新（brief revision 104）；Craft 打开 `reference-sets.js` (target t_55e3980784d6, SHA-256 55e398…) 并用 core_text_read 证明 `standardSets`/`arenaSets` 的生成逻辑；Craft evidence `ev_dcd4b08bc125349fe33e95989570ab399e407ba4e426b181d9026c0080ec9f47`。Craft fnd_9 记录。
- REA inspect_artifact：`/tmp/refdata-dl/package` 209 files / 6 dirs / 644 entries；0 integrity contradictions；evidence `ev_7ccd455191b0f6fbb76f1e01e9b1ee350142b7137bf3f69432af29d8ddb350d7`（parent `ev_ac44…`）。
- Source：`@firestone-hs/reference-data@3.0.167` tarball SHA `b09aee4b9d1356e15439f2a3188f81c6129f4cf4314516e33d2f1444820f668d`; cards JSON `https://static.zerotoheroes.com/data/cards/cards_enUS.gz.json`, SHA `0f808aa74ded7ac14ab5676441107bfe5f517b4bdea642b65aeec70319a2f7ad`, 36804 entries.
- `reference-data/dist/services/all-cards.service.js` mirrors → static.zerotoheroes.com / static.firestoneapp.com.
- Filters:
  - cards: `collectible && type in {Minion,Spell,Weapon,Location} && set in wildSets`; isStandard / isArena from reference-sets standardSets / arenaSets. Standard includes 8 base + their mini-sets (14 sets), Arena has 13 sets.
  - heroes: `set=Battlegrounds && type=Hero && battlegroundsHero==true && !battlegroundsHeroSkin` → 125 playable heroes; hero power via `tags.HERO_POWER` dbfId.
  - trinkets: `type=Battleground_trinket`; slot from spellSchool (LESSER_TRINKET/GREATER_TRINKET); isBaconPool.
  - minions: set=Battlegrounds, type=Minion with techLevel; isBaconPool = current pool.
- Export resource: `Sources/FirestoneUIPrototype/Resources/ReferenceLibrary/reference_library.json` 2.5MB; generator `tools/build_reference_library.py`.
- Counts: cards 6008 · Standard 1420 · Arena 1075 · heroes 125 · trinkets 420 (current 241) · minions 1913 (current 453). Trinket 200 Lesser / 220 Greater. Minion tier distribution 22/38/129/65/153/33/13 for tiers 1..7.

## App 接入 (一一对应)
- **Arena → Card Library** (new tab `card-library`): Standard / Wild / Arena format selector (1420 / 6008 / 1075), All classes / All types / All costs / Mana sort / search; 6-column cards showing cost/name/type/attack/health; `Standard Card Library 1,420 of 1,420`; click → detail with formats pills, Type, Class, Set, Rarity, stats, school, tribe, mechanics, Card ID, text.
- **Battlegrounds → Hero Library** (new tab `hero-library`): 125 heroes; class filter + search; 4-col tiles with hero name, HP/armor, hero power name+text. `Filters: battlegroundsHero == true · hero power via tags.HERO_POWER`.
- **Battlegrounds → Trinkets** (replaces placeholder `meta-trinkets`): 241 of 420 current pool default; slot filter Lesser/Greater + pool Current/All + search; 4-col tiles with slot badge, cost, text, green dot for isBaconPool.
- **Battlegrounds → Minions** (new tab `minion-library`): 453 of 1913 current pool default; tier filter, tribe filter, current/all pool, search; 5-col tiles with tier badge, name, races, attack/health, text.
- App shell: `ReferenceLibraryBackend` loads JSON from bundle recursively; new `@StateObject referenceLibrary`; routes in ShellView; tabs added in Models. TopTabs horizontal scroll handles 12 BG tabs.
- Self-test PASS: counts 6008/1420/1075/125/420 (current 241)/1913 (current 453), Arena filter 1075, Flint Firearm Wild search 1, Greater 220, tier6 all 183.
- Screenshots 67-en-arena-card-library.png, 68-en-bg-hero-library.png, 69-en-bg-trinket-library.png, 70-en-bg-minion-library.png.
- Snapshot generated 2026-12-20 from reference-data 3.0.167; it is a fixed local snapshot, not proof of live current Hearthstone rotation. Card art not included (text + class tint only).
