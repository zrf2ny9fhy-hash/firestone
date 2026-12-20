# Constructed Meta Decks — REA/Craft-sourced live snapshot

User said “别自己想问问 rea 和 craft”. Previous 4 archetypes detail were partly made up; removed. Fixed with official Firestone API.

- REA source evidence: `libs/constructed/common/src/lib/services/constructed-meta-decks-state-builder.service.ts`:
  - overview URL: `https://static.zerotoheroes.com/api/constructed/stats/decks/{format}/{rank}/{time}/overview-from-hourly.gz.json`
  - detail URL: `https://fs66gthw9.execute-api.us-west-2.amazonaws.com/prod/constructed-meta-deck?format={format}&rank={rank}&timePeriod={timePeriod}&deckId={deckId}` (deckId = encodeURIComponent(decklist.replace('/', '-')))
  - formats standard/wild/twist; ranks legend/top-2000-legend/...; times last-patch/past-7/past-20/...
- Craft evidence: `ev_8c231b1f7c07e84211cda8f4110ea35196d073cdb9f850e72740a3d468334d52` (core_text_read lines 21–45) → fnd_10.
- Live data fetched 2026-12-20: standard/legend/last-patch 4746 decks, 1981855 dataPoints; wild/legend/last-patch 2795 decks, 621334 dataPoints. Old TITANS archetypes (Enrage Warrior/Rainbow Mage/Mech Rogue/Odyn Warrior) no longer exist in live API → not fabricated.
- Snapshot: `Resources/MetaDecks/meta_decks_live.json` — top 20 unique decklists per format with >=200 games (standard + wild), total 40 rows; 30 or 40 cards each (XL decks handled).
- Each row = official playerClass, winrate, totalGames, archetype slug prettified, dust cost computed from rarity, detail coreCards/removedCards/addedCards from official `archetypeCoreCards` + `cardVariations`. Card names from reference-data + raw cards_enUS; zero missing ids.
- UI: list has class crest from official `static.zerotoheroes.com/.../deck/classes/{class}.png` (11 downloaded), archetype, cost, winrate, games, card art thumbnails. Detail shows class crest, header, 3 card columns with real art (32px), counts, click opens `MetaCardDetailSheet` with 230px art + type/rarity/set/spell school/mechanics/card ID. Filters: Standard/Wild etc now filter by detail.format; hero class/archetype options dynamic; minGames/dust work; source line shows last update and dataPoints.
- Self-test: 40 rows, 20 per format, Standard Death Knight → Harold Blood DK, all deck card totals 30/40, every row has card list.
- Screenshots: 79-en-meta-decks-live.png (list), 80-en-meta-detail-live.png (Mug Shaman detail; card sheet observed in interactive run).
- Limitation: rank/time/patch dropdowns don't trigger another API fetch (snapshot is legend+last-patch). Old screenshot [024] has TITANS-era Enrage Warrior, but current live API is used instead of inventing.
