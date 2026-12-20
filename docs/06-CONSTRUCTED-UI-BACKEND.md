# Constructed · UI/UX + local mock backend (first vertical slice)

## Sources

- UI reference: `Constructed_App_window/020_f21e0e8b.png` (My Decks grid) and `021_9b822dab.jpg` (Rainbow Mage deck detail).
- REA source evidence: `libs/constructed/common/src/lib/models/deck-summary.ts` defines `DeckSummary` fields: `deckstring`, `deckName`, `deckArchetype`, `class`, `skin`, `totalGames`, `totalWins`, `winRatePercentage`, `lastUsedTimestamp`, `matchupStats`, `hidden`, `format`, `replays`, `allVersions`, `allCardsInDeck`; `MatchupStat` adds opponentClass / totalGames / totalWins / first / coin fields. Our local Swift models mirror the UI-relevant subset (ids/names/class/format/rank/totalGames/totalWins/daysAgo/usedLabel/cards/replays).
- Note: all values are UI-only mock; no HDTracker log, no live Hearthstone data.

## Backend (`ConstructedBackend.swift`)

- `DeckSummary`: 16 mock decks with per-class name, format, rank, games, wins, used date, replay rows, card list. `winRate` computed from wins/games.
- `DeckCard`: cost/count/rarity/isLegendary. Rainbow Mage has the 30-card list transcribed from 021 (18 rows × counts).
- `DeckReplay`: opponent/result/turn/date.
- `ConstructedBackend` (`@MainActor ObservableObject`): `decks`, `isLoading`, `loadError`, `query`, `formatFilter`, `timeFilter`, `rankFilter`, `filteredDecks`, `clearFilters()`, `loadIfNeeded()`, `reload()`.
- `reload()` simulates a 280ms async backend call; UI has loading, load error retry, empty, and populated states.
- Filter options: All formats/Standard/Wild/Twist; All time/Past 30 days/Past 7 days; All ranks/Diamond/Legend. Search covers deck name, archetype, heroClass.

## UI (`ConstructedViews.swift`)

- `ConstructedDecksView`: filter menus + search field + count + adaptive LazyVGrid of deck cards.
- Cards show name, class-colored symbol, games, winrate, Used date. Hover/click with plain button; click → detail.
- `DeckDetailView`: back arrow, title/class, All time/All ranks chips, 3 stat boxes (time played/turns to win/turns to lose), opponent-class donut + legend, class matchup table with total matches/win%/wins/losses, overall winrate/games card, scrollable 30-card deck list, and replay rows when present (Rainbow Mage).
- Non-Rainbow mock decks intentionally show an empty deck-list state until their cards are authored.

## UX verification

- Backend self-test (CLI): `swift run FirestoneUIPrototype --backend-self-test` →
  `reload=16 decks; search(Rainbow)=2; time+format filter applied; empty query=0; clearFilters restored 16` / `BACKEND SELF TEST: PASS`.
- Real UI click: window at screen (115,49), absolute click (292,257) after bringing FirestoneUIPrototype frontmost opened Rainbow Mage Deck Detail.
- CLI screenshot hooks: `--section constructed --tab decks`, `--deck-id d01`, `--deck-query <text>`, `--empty-decks`.
- Screenshots: `06-constructed-my-decks.png`, `07-constructed-deck-detail.png`, `08-constructed-empty.png`.

## Remaining

- Other Constructed tabs (Meta Decks / Meta Archetypes / Stats / Ranking / Deckbuilder), then other 21 modules: still use generic mock shell.
- Backend conventions to reuse: @MainActor ObservableObject with loading/error/empty filtering and a self-test mode.
- No public GitHub push (original assets unlicensed).

## Meta Decks slice (screenshots 023/024)

- Added `ConstructedMetaBackend` + `ConstructedMetaViews`.
- 6 mock meta deck rows: Enrage Warrior (three variants), Rainbow Mage, Mech Rogue, Odyn Warrior.
- Filters: Standard/Wild/Twist, Last patch/7d/30d, rank, class, archetype, minimum games 200/1000/2000/3000, dust, Conservative winrate toggle sorts ascending.
- Table columns: Class, Archetype, Cost, Winrate, Games, Cards; clicking a row opens MetaDeckDetailView.
- Meta detail (Enrage Warrior): type/format/games/winrate card, Copy to Hearthstone and View online buttons (mock), Cards / Card Stats (locked) / Matchups (locked), three card columns: 15-row core list, 1 removed, 4 added. Only m01 has authored full detail; others show a no-card-list empty state.
- Fixed a real layout bug found by screenshot: Games and Cards columns collided (“GamesCards”); added 18px spacer and rebalanced column widths.
- Screenshot hooks: `--meta-id m01`. Screens: `10-constructed-meta-decks.png`, `11-constructed-meta-detail.png`.
- Backend self-test now also covers: meta reload=6, Warrior=4, Rainbow Mage=1, 3000 games=2, conservative sort ascending.

## Stats slice

See `07-STATS-AND-ZH-LOCALIZATION.md`: Constructed Stats backend + Overview/Matchups views; Chinese UI localization applied to all implemented screens.
