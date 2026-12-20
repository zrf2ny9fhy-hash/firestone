# Battlegrounds · Cards impact table slice

Reference `Battlegrounds_App_window/039_91d3cf51.png`.

- New `BattlegroundsCardsBackend`: 17 mock card rows (name/games/impact/tier); filters All regions / Patch / Minions-Spells-Tavern Spells / Turn 1..6 / All ranks, query search, Impact sort toggle; tiers Tier A (1), Tier B (9), Tier C (7).
- New `BattlegroundsCardsViews`: two-row filter header, Search card box, Last updated/Total games 4,513,588, How does this work note, Card | Impact column header with sort caret, tier sections, colored card avatar, name/games/impact.
- Added missing `meta-cards` PageTab to the Battlegrounds tab list (after Trinkets). Tab now: Heroes, Your stats, Quests, Trinkets, Cards, Rating, Records Broken, Perfect Games, Leaderboards, Simulator.
- Self-test: 17 cards, tier grouping, Molten search=1, sort order → PASS.
- Screenshot `28-en-bg-cards.png`. Commit after this doc.
