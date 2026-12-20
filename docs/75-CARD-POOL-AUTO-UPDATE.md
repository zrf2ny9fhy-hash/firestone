# 75 Card pool auto-update (Settings), wired to each mode section

User: “把自动更新各卡池做进去” → “暂时先放在设置里面” → “要求各模式数据要能对接各模式板块” → “详细讨论和 rea 和 craft”.

## Craft / REA evidence
- Craft ev_cdce… (`cards-init.service.ts`): Firestone initializes cards with the local cache immediately, then does a non-blocking `loadCardsFromRemote`, and after success `saveCardsLocally` — cache-first + background refresh + local persistence.
- Craft ev_7f8d… (`all-cards.service.js`): AllCardsService mirrors = `https://static.zerotoheroes.com/data/cards` and `https://static.firestoneapp.com/data/cards`; loads `cards_enUS.gz.json` (+ optional `?v=`). 
- Craft ev_c987… (`reference-sets.js`): `standardBaseSets` / `arenaBaseSets`, expanded via `miniSetFor` entries from `exports.sets`; wildSets = all ids; **duelsSets = []** currently.
- REA ev_cc6d… (`inspect_file_strings`): bundled snapshot SHA256 e0b9914d…, 2,653,117 bytes, meta source `@firestone-hs/reference-data@3.0.167`, cardsUrl static.zero….
- REA ev_8bd2…: refdata227 package artifact inventory (385 nodes, integrity contradictions 0).
- npm latest at test time: 3.0.227 (registry.npmjs.org/@firestone-hs/reference-data/latest), sets JS direct: cdn.jsdelivr.net / unpkg path dist/models/reference-cards/reference-sets.js.

## Implementation (`ReferenceLibraryUpdater.swift`)
- `ReferencePoolBuilder`: Swift port of tools/build_reference_library.py.
  - parse reference-sets.js: set ids/names + miniSetFor; standardBaseSets/arenaBaseSets expansion; wildSets.
  - decode cards_enUS (36,804 raw cards) → cards (collectible, Minion/Spell/Weapon/Location, set in wild), heroes (BG Hero), trinkets (BG trinket, slot), minions (BG minion, techLevel / isBaconPool).
  - counts + source version + cards SHA256; encodes same RefLibrary shape.
- Update source: npm latest version → jsdelivr/unpkg reference-sets.js → static.zerotoheroes cards_enUS (Accept-Encoding identity); 16s real update.
- Cache: `~/Library/Application Support/FirestoneUIPrototype/reference_library.json` (2.7 MB after update); `ReferenceLibraryBackend.loadIfNeeded(preferCachedUpdate:true)` prefers cache then bundle. Selftests use `preferCachedUpdate:false` for deterministic bundled counts.
- Auto: `ReferenceLibraryAutoUpdater.shared` — enabled by default, 24h min interval; root app `.task` loads library then `start(library:)`; hourly loop while app runs; UserDefaults keys referenceAutoUpdate.enabled / lastChecked / lastUpdated. Manual `Check now`.
- Fail retains current snapshot; success calls `library.applyUpdatedLibrary`, increments `dataGeneration`.

## Settings UI (screenshot 129)
- Title “Card pools”, current source @3.0.227, description, Toggle “Automatically update card pools” (default ON), last check / last update timestamps.
- Connected mode pools lines: Constructed · Deckbuilder → Standard 1,326 · Wild 6,470 cards; Arena · Card Library → 1,181 cards; Battlegrounds · Hero Library / Trinkets / Minions → 125 heroes · 420 trinkets · 1,913 minions.
- Check now button + status (“Card pools up to date” after persisted check) + Auto-update ON.

## Mode wiring
- After update: ReferenceLibraryBackend @Published data makes Arena→Card Library, BG→Hero Library/Trinkets/Minions and hero lookups re-render from new pool.
- Constructed→Deckbuilder: `configure(with:)` now always sets cardPool (even if didConfigure already true), plus `.onChange(of: library.dataGeneration)` → `updateCardPool(with:)`; source label dynamic.
- Dynamic labels replace hardcoded 3.0.167 / 1,420 / 6,008 in Card Library + Deckbuilder; screenshot 130 shows “Standard Card Library 1,326 of 1,326” + @3.0.227; screenshot 131 shows “Card pool 1,781 of 6,470” + Standard 1,326 / Wild 6,470.
- Duels has no auto-update pool because Firestone reference-data `duelsSets = []` in current source (evidence ev_c987…); no invented pool.
- BG counts unchanged after the update (125/420/1913), but they come from the same updated snapshot.

## Verified
- Real CLI path `--reference-update-cli`: source 3.0.167→3.0.227, cards 6008→6470, Standard 1420→1326, Arena 1075→1181, heroes 125, trinkets 420, minions 1913; cache written; took 16.2s.
- Launch auto path: reset UserDefaults lastChecked to 0, open app 22s → lastChecked updated to new timestamp (auto update ran).
- selftest PASS with cache present; adds parser miniSetFor selftest; BG 15 rows and other previous checks pass.
- screenshots: 129-en-settings-card-pools.png, 130-en-arena-card-library-updated.png, 131-en-deckbuilder-updated.png.
