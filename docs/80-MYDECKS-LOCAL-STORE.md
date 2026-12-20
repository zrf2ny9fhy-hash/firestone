# My Decks local persistence (replace static mock data)

- `MyDecksStore` (MainActor, new `MyDecksStore.swift`) is the storage channel:
  - JSON file `~/Library/Application Support/FirestoneUIPrototype/my_decks.json`
  - `load()`, `save(_:)`, `upsert(_:)`, `delete(deckID:)`, `loadOrSeed()`
  - `DeckCard`, `DeckReplay`, `DeckSummary` are now Codable.
- `ConstructedBackend.reload()` now loads **from `MyDecksStore.shared.loadOrSeed()`** instead of `MockDeckData.decks`.
  - first run (missing/empty file) seeds from existing MyDecks catalogue once and writes the JSON; afterward UI reads stored data only.
  - `MyDecksStore.save` posts `.myDecksDidChange`; `ConstructedBackend` listens and `reload()`s so the My Decks page updates live.
- Deckbuilder Save is real: `ConstructedDeckbuilderBackend.save()` converts selected card pool counts into `DeckCard`s, builds/updates a `DeckSummary` (new `my-<uuid>` id, name/class/format/rank/cards, 0-0 stats on new), `MyDecksStore.upsert`, notification → MyDecks list shows it.
  - 30-card full save message: `Saved "Name" to My Decks · N types / 30 cards`; shorter drafts saved too.
- Verified: selftest PASS; `my_decks.json` exists (16 decks seeded once, e.g. d01 Rainbow Mage 18 types/32 cards). UI path unchanged: ConstructedBackend.decks → ConstructedDecksView/DeckDetailView.

## Note (same commit)
- Secret helper detail now measured with GeometryReader (`SecretDetailHeightKey`) and vertically centered exactly: `offset y = activeRowMidY − detailHeight/2` (no hard-coded 204). x=150.

## Dimension-filtered statistics (Format / Time / Rank)
- SQLite `match_results(id, deck_id, mode, rank, won, played_at)` stores every result timestamp (recordResult inserts).
- On first launch after upgrade, legacy deck_mode_stats aggregates are expanded into match_results using last_recognized_at (one-time migration).
- `TrackerStatDatabase.filteredTotals(deckID, mode?, days?, rank?)` returns wins/losses for current selection.
- `ConstructedBackend.statTotals(for:)` applies the three filters:
  - Format: uses ~ `mode`; `All formats` = no mode filter
  - Time: `Past 7 days`→days=7, `Past 30 days`→30, `All time`→nil
  - Rank: `All ranks`→nil, else rank filter.
- `DeckSummaryCard` and `DeckDetailView` now show this filtered totals; no matching games → `no games in this filter` / `— winrate`. No longer reads `deck.totalGames` / `deck.winRate`.
- Verified migration: 18 match rows = d01 9-6 + d06 3-0; queries for Standard / Legend / past7 each return 9W 15G.

## Filter classification now drives the stats list
- `filteredDecks`: when any of Format/Time/Rank is non-default, only decks with `statTotals(for:) != nil` in that statistics bucket remain (same bucketing as the visible stats).
- filters row now ends with `N decks · G games · X.X% winrate` summary computed from `ConstructedBackend.filteredTotals` (sum over filteredDecks' filteredTotals); if none → no recorded stats in this filter.
- Only MyDecks was wired to the DB classification in this pass; other pages with the same filter-header pattern still need the same `filteredTotals`/category-count treatment.

## Constructed Stats filters (Overview) now DB-backed
- ConstructedStatsBackend totalGames/winrate now call filteredOverallTotals(mode, days, rank, deckID) against match_results; default Past30 days + All ranks gives 18 games. time/rank/deck filters change the numbers.
- fields not recorded yet (Total time played, turns to win/lose, first/coin winrate) show placeholders instead of old mock constants.

## Constructed Stats context fields + full DB-backed metrics
- match_results gained columns: opponent_class, turns, duration_seconds, went_first (ALTER TABLE guarded via PRAGMA table_info).
- --tracker-result (boot) now passes context from tracker fixture: opponentClass, timer.turn, timer.turnTime parsed to seconds, timer.playerWentFirst (new optional field; fixture true).
- ConstructedStatsBackend now uses filteredMatchSummary(mode, days, rank, deckID):
  - totalGames / winrate, totalTime from SUM(duration_seconds), turnsToWin/Lose AVG(turns), winrateFirst/Coin from went_first.
  - playerBreakdown: filteredDeckGameCounts → deck heroClass.
  - opponentBreakdown: filteredOpponentClassCounts → opponent_class (legacy untagged rows → Unknown).
- Verified latest row: d01|Standard|Legend|1|Mage|4|201|1 → totals 19 games, totalSeconds 201, d01 10-6.
