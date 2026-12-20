# Meta Decks card detail/art missing — root cause and fix

User: “meta decks依然看不到卡牌详情，甚至图都不全”.
Root cause: meta_decks_live.json (40 current decks) has 141 unique card names that are newer than reference_library.json (reference-data 3.0.167, 6008 cards). `refLib.card(named:)` returned nil →
- `FirestoneDeckCardRow(artID: ref?.id ...)` got nil art (flat background; looked like “图不全”)
- `Button { detailCard = ref }` set detailCard to nil → `.sheet(item:)` never presented (“看不到卡牌详情”)

Fix:
- Built `Resources/MetaDecks/meta_card_supplement.json` (141 RefCard-shaped entries) from raw `cards_enUS` (real card ID, type, cost, attack/health, text, rarity, classes, spell school, races/mechanics, set) for every meta name missing in reference library.
- ReferenceLibraryBackend loadIfNeeded reads supplement; `card(named:)` falls back to `supplementByName` (case-insensitive). `cards` stays 6008 / Standard 1420 / Arena 1075 so library filters/counters unchanged.
- supplement isStandard computed by whether card appears in a Standard-format live meta deck; isWild true; isArena false.
- selftest: supplement count 141; Low Security Wing→JAIL_987; Static Shock→TIME_218; Tiny Pal→JAIL_458t4.
- Added `--meta-card-detail <name>` screenshot hook to verify sheet for previously-missing card.

Verified: screenshot100 (sta-01 full artwork for missing rows), screenshot101 (Low Security Wing MetaCardDetailSheet: art, Location · Epic, text, Card ID JAIL_987).
