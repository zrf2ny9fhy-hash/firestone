# Tracker deck retrieval → pre-battle rank recognition → local sync

## Wired flow
1. **Search my decks (`139`)**: Tracker's Choose Your Deck now has a search field (`--tracker-query <text>` for CLI). It matches deck name / hero class / archetype and **card names in the decklist**; it shows `N / 16 decks` and no longer limits to the first 6. `--tracker-query Rainbow` → 2 / 16 Rainbow Mage decks.
2. **Deck list available for every deck**: d01/d06 already had `rainbowCards`; the other 14 MyDecks rows now get deterministic 30-card lists from the reference library (`MockDeckData.lookupCards`, filtered by hero class + Standard/Wild, max 2 copies, 1 for legendary). `ConstructedBackend.reload()` fills cards for decks that had none. Tiles show `Deck list · N types / N cards`.
3. **Deck picked → retrieve its card list**: Mulligan shows the retrieved decklist button `View retrieved deck list · 32 cards` plus `Retrieved from MyDecks · 18 card types · synced before battle`. `--tracker-deck-list` opens the sheet after 0.4s (`.sheet` initial-true was dropped before window appeared, so it is set from a `.task`).
4. **Rank + mode recognition before battle**: `chooseDeck(_:)` calls `TrackerStatDatabase.recognize(deck)` before the Mulligan screen. `continueToBattle()` calls recognize again right before `phase = .battle` (explicit pre-battle sync). The mulligan header shows `Local DB · Standard · Legend · 57.1% winrate · 8 / 6`; the sheet repeats `Recognized and synced to local DB before battle`.
5. **Local data snapshot**: new SQLite table `recognized_deck_lists(deck_id PRIMARY KEY, deck_name, hero_class, mode, rank, card_types, card_count, cards_json, recognized_at)` in `~/Library/Application Support/FirestoneUIPrototype/tracker_stats.sqlite`. `recognize()` upserts the selected deck's full card snapshot (JSON of id/name/cost/count/rarity). Verified row: `d01|Rainbow Mage|Standard|Legend|18|32|1325|2026-12-20 13:09:17`.
   - This is separate from `deck_mode_stats` + `recognition_log` that were already written on recognition. Together they prove the decklist, class/format/rank and the time were synced.

## Files
- `ConstructedTrackerData.swift` — `continueToBattle()` re-recognize before battle.
- `TrackerLocalDatabase.swift` — `recognized_deck_lists` table, `storeDeckListSnapshot` (called at top of `recognize`).
- `ConstructedTrackerView.swift` — search field/filter; `TrackerDeckListSheet`; retrieved-decklist button and `--tracker-deck-list` task; `--tracker-query`.
- `ConstructedBackend.swift` — generated `MockDeckData.lookupCards` for d02–d16 and reload filling.
- Screens: `docs/screenshots/139-tracker-deck-search.png`, `docs/screenshots/140-tracker-decklist-sheet.png`.

## Verify
```bash
# search view: launch CLI with query
open /Applications/Firestone.app --args --section constructed --tab tracker --tracker-query Rainbow
# mulligan with decklist sheet (sheet window is a separate CG window after ~0.4s)
open /Applications/Firestone.app --args --section constructed --tab tracker \
  --tracker-deck d01 --tracker-phase mulligan --tracker-deck-list
sqlite3 "$HOME/Library/Application Support/FirestoneUIPrototype/tracker_stats.sqlite" \
  "select deck_id,deck_name,mode,rank,card_types,card_count,datetime(recognized_at,'unixepoch') from recognized_deck_lists;"
```
- Notes on capture: after pkill wait until the old process has actually exited; after `open ... --args` wait 4s then `osascript -e 'tell application "Firestone" to activate'` before taking the window capture. If a SwiftUI sheet is up, list windows again and capture the extra 620×600 Firestone window id (the main-window `screencapture -l` does not contain it).
- Check `swift run FirestoneUIPrototype --backend-self-test` → `BACKEND SELF TEST: PASS`.
