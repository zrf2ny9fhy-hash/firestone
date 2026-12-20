# 76 Constructed deck tracker — Choose Your Deck, Starting Hand, Battle overlay, SQLite stats

User requests: build the Constructed (Standard/Wild) in-game deck tracker like Firestone. 选哪个套牌 → tracker 显示哪个套牌（deck name + cumulative winrate + wins/losses + vs opponent class + wins/losses）; 留牌阶段左侧 Deck mulligan overview + 4 张起始手牌上面的 Kept% / Impact; 对局双栏记牌器 + Bottom of deck + Other(gifts) + 全局效果 + Timer / Counters / 法术学派 / 场攻; hover 详情 + 衍生/关联牌; 所有插件可上下左右移动; 进入对战前要识别并保存段位和模式用于本地胜率; 上传本地数据端口（先接本地数据）。

## Interaction contract (applies to every tracker plugin)
- **Hover** a card row → show the detail panel immediately. Derived / related cards are shown next to the detail card. **Moving the mouse away hides the detail again.** No click needed.
- **Click** a row → pins the detail (it stays visible after the mouse leaves). **Click outside the detail / outside the pinned area → hide.** Clicking the pinned row again also releases it (normal row click path).
- The hovered row itself is emphasized: `FirestoneDeckCardRow` gets the golden outline and `scaleEffect(1.10)` (same effect as MyDecks). The column is NOT clipped, so the emphasized row is allowed to overflow past the 256pt tracker border. A related-name row only receives the yellow linked-highlight (no scale).
- Detail placement: **centre of the detail card = centre of the actual hovered row** (`TrackerActiveRowMidYKey` + `GeometryReader`, measured in the `trackerBattle` coordinate space). The detail is a top-trailing overlay so it does not affect layout. It is right-aligned just left of the right tracker (`.padding(.trailing, 272)`).
- **Duplicate card-name bug fix**: focus/pin is keyed by a per-occurrence `rowKey = "<zone.id>|<card.id>"` (e.g. `deck|Cold Case#4#2#` vs `hand|Cold Case#4#1#`). Before this, both `Cold Case` rows were focused and the PreferenceKey reduce ended at the lower (In hand) occurrence, so the detail pointed at the wrong Cold Case. Hover/pin callbacks now pass `(rowKey, name)`; only the real row produces a preference. Screenshot 137 shows Cold Case aligned to the In deck row.
- Derived / related card styling: the main detail card is bare (no border/frame/backing box). The related card is **slightly smaller** (158 vs 264 width) and sits **4pt** next to the detail card, with only a **small soft gradient shadow** (no stroke/frame around it): `.shadow(black 0.55, radius 3) + .shadow(black 0.28, radius 6)`. There is no text label such as “derived card”.
- This hover/pin contract is the baseline for all Constructed tracker plugins developed from here on (left/right deck tracker, Counters, Timer, Spell-school circle, Board-attack circle and any later plugin added to this overlay).

## Data port
- `ConstructedTrackerDataPort` (protocol) with the local implementation `ConstructedTrackerLocalFilePort`; default file `Resources/TrackerLocalData.json`; override with CLI `--tracker-data <absolute path>`. Codable models are in `ConstructedTrackerData.swift` (`TrackerLocalData`, `TrackerSideSeed`, `TrackerZoneSeed`, `TrackerCardSeed`, `TrackerMulliganSeed`, `TrackerTimerSeed`, `TrackerCountersSeed`).
- The fixture covers: 17 mulligan rows + 4 starting-hand cards (Kept%/Impact), player & opponent hand/deck counts, `In deck` (22), new **`Bottom of deck`** section (2, no total label), `In hand` (7), `Other` (5, shaded, skull markers), `Other (gifts)` (8, shaded, gift markers); opponent `In deck`/`In hand` unknown rows plus shaded `Other` skull rows; `globalEffects: ["Mulch Madness","Recycling"]`, timer, counters, spellSchools (4), boardAttack (1).
- Cards are looked up in the live `ReferenceLibraryBackend` (auto-updated pool) to obtain art id / rarity. Unknown cards keep the `?` chip / `Unknown card` row.
- CLI: `--tracker-deck d01` (default state then mulligan), `--tracker-phase select|mulligan|battle`, `--tracker-hover "<name>"`, `--tracker-hover-key "<zone|id>"` (disambiguates duplicate names), `--tracker-result win|loss`.

## Screens / phases (`ConstructedTrackerView.swift`)
- **Choose Your Deck (132)**: 6 MyDecks tiles (hero art + name + class crest + format/rank/winrate/games). Top capsule: `Recognized mode: Standard` + `My rank: Legend` (from the recognized deck; updates per selected deck). Choosing a deck switches to Mulligan.
- **Mulligan / Starting Hand (133)**: gold banner; left panel `Deck mulligan overview`, filter line `Competitive · vs All classes · Standard`, `6,352 games`; sortable headers Kept%/Card/Impact; 17 rows with mana chip, name, legendary star, kept (green→red) and impact colors; right 4 starting-hand cards each with Kept% / Impact above, green kept border, click toggles keep. Header also shows `Standard · Legend` and the SQLite record `Local DB · Standard · Legend · 57.1% winrate · 8 / 6`.
- **Battle (134)**: two 256pt columns over the replay board image. Per column: Firestone chrome row (logo/text/bug/gear/minus/x), identity row (name, copy, hand count, deck count), player-only rows `Deck's winrate 57.1% 8/6`, `vs Druid 56.2% 13/9`, `Local DB · Standard · Legend 57.1% · 8/6`, `Global effects (2)`. Zones: `In deck (22)` → `Bottom of deck` → `In hand (7)` → `Other (5)` → `Other (gifts) (8)`; `Other*` are 0.56 opacity; skull / gift markers overlays; collapsible headers (#07081F, #9FB6D7). Cards use the shared FirestoneDeckCardRow (rank-colored mana chip, art banner, name, count/legendary badge).
- **Bottom widget strip (134)**: Counters (Player green / Opponent red + circle glyph counts), Timer (Turn 4, 03:21, names, turn times, orange progress, totals), and **only one persistent circle widget: board attack**. Per reference 05, the board-attack widget is a dark purple big circle holding the count (`1`) with a small light badge on top holding a diagonal **dagger** glyph (`DaggerGlyph`: blade + crossguard + pommel; the old crossed-swords/book variant was removed). The spell-school list (`Frost, Arcane, Fire, Shadow`) is still kept in the local data port but is **not a permanently docked widget**, because of this type of plugin normally only board attack stays resident. It no longer has a `schoolsDrag` state.
- Each tracker column and each widget is draggable **in both axes** via `TrackerFreeDrag` (`DragGesture(minimumDistance:4).simultaneousGesture`; CGSize offsets; clamps x ±700, y ±560). Works on left column, right column, Counters, Timer and board-attack independently. Tested by real CGEvents: dragging Timer right by 90pt moves only Timer.
- Top centre caption shows recognition (`Standard · Legend · ‹ Change deck · Starting hand`); debug top overlay buttons switch phase.

## SQLite stats (recognition saved locally)
- `TrackerLocalDatabase.swift` uses SQLite3 directly (`import SQLite3`). File: `~/Library/Application Support/FirestoneUIPrototype/tracker_stats.sqlite`.
- Tables: `deck_mode_stats(deck_id, deck_name, hero_class, mode, rank, wins, losses, last_recognized_at, PRIMARY KEY(deck_id,mode,rank))`; `recognition_log(id, deck_id, deck_name, mode, rank, recognized_at)`.
- On `chooseDeck` and on CLI boot `boot(decks:)` calls `TrackerStatDatabase.shared.recognize(selectedDeck)`: upsert the deck/mode/rank record (first recognition seeds wins/losses from the deck’s MyDecks totals, later recognitions update timestamp) and append a recognition log row. Queries: exact `record(deckID:mode:rank:)`; `modeRecord(deckID:mode:)` aggregates over ranks; `records(for:)` returns all known buckets; `recordResult(deck, won:)` increments wins/losses (CLI `--tracker-result win|loss`). Verified by `sqlite3`: `d01|Rainbow Mage|Standard|Legend|8|6`.
- Recognized mode/rank fields come from the selected DeckSummary (`format`, `rank`). Screens display them before entering battle: Choose (Recognized mode / My rank), Mulligan header + Local DB row, Battle header + Local DB line.

## Packaging / macOS Documents permission (only run app from /Applications)
- Cause: earlier `.app` was in `~/Documents/.../dist` (macOS TCC treats its bundle reads as Documents access), AND SwiftPM’s generated `Bundle.module` accessor falls back to an **absolute .build path inside Documents** when the resource bundle is not at the .app root.
- Fix, mirroring `/Applications/stonedeck.app`: resource bundle stays only at `Firestone.app/Contents/Resources/FirestoneUIPrototype_FirestoneUIPrototype.bundle`; all 17 `Bundle.module` references were replaced by `FSResources.roots` (Bundle.main.resourceURL + nested SPM bundle for swift run, no Bundle.module). `build-app.sh` no longer copies the bundle to .app root (that made the code signature “unsealed contents present in the bundle root”).
- `install-app.sh`: build → rm old → `ditto dist/Firestone.app /Applications/Firestone.app` → `codesign --verify --deep --strict`. Current app is at `/Applications/Firestone.app` (bundle id `com.firestone.ui-prototype`).
- Verified: after `tccutil reset SystemPolicyDocumentsFolder com.firestone.ui-prototype` and launch from /Applications, `lsof -p <pid> | grep /Documents/` = 0 hits, codesign verifies OK. No permission prompt from the installed app.
- Other fixes found while fitting the 1204pt page: the battle background was an unconstrained `scaledToFill()` image inside a ZStack; it computed layout width 1422 and shifted the centered 1204 ScrollView +109pt (hiding the nav rail / clipping right column). `battleBackground` now uses a GeometryReader with explicit `frame(width:height:)`; Page area is captured by GeometryReader (1204×757 at the 1280×860 window).

## Rebuild & verify
```
cd FirestoneUIPrototype
./install-app.sh
open /Applications/Firestone.app --args --section constructed --tab tracker \
  --tracker-deck d01 --tracker-phase battle --tracker-hover 'Cosmic Keyboard'
swift run FirestoneUIPrototype --backend-self-test
```
- `BACKEND SELF TEST: PASS` (after tracker/SQLite/FSResources changes; prior 6008/1420/1075 reference counts still used deterministically in selftest).
- SQLite verified (file exists, 2 tables, d01|Rainbow Mage|Standard|Legend|8|6).
- Real mouse tests: onHover after activation showed detail; `--tracker-hover-key hand|Cold Case#4#1#` → midY 835; `deck|Cold Case#4#2#` → midY 581 & active=Cold Case (detail aligned to the correct occurrence). Fixed this after user’s report that detail was moving to the duplicate below.
- Screens: `docs/screenshots/132-en-tracker-choose-deck.png`, `133-en-tracker-mulligan.png`, `134-en-tracker-battle.png`, `135-en-tracker-battle-hover.png`, `137-en-tracker-hover-coldcase.png`.

## Files
- New: `ConstructedTrackerData.swift`, `ConstructedTrackerView.swift`, `TrackerLocalDatabase.swift`, `FSResources.swift`, `Resources/TrackerLocalData.json`, `install-app.sh`.
- Modified: `Models.swift` (Tracker PageTab), `ShellView.swift` (Tracker route), all files previously using Bundle.module (FSResources), `FirestoneDeckCardRow.swift` (hover scale 1.10, forceHover).
