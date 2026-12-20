# Opponent card entry-turn markers — UI + capture plan

## Shipped UI (134)
- Opponent **hand** cards: a 25pt circle badge at each card's **top-left corner**; board minions: same badge at the **top-centre border**.
- Badge = Firestone `opponent-card-turn-number` style: fill `#07081F`, 2px border `#9FB6D7`, digit `#9FB6D7` (bold, monospaced). The number is the **Round** in which the card entered the opponent's hand (`enteredRound = max(1,(enteredTurn+1)/2)`; one round = first player personal turn + second player personal turn).
- Data: `battle.opponentEntryTurns.hand` / `.board` → `TrackerOpponentEntryMarkerSeed{id, enteredTurn, x, y, label}`. Each entry is kept separately: 3 hand entries with enteredTurn 1,4,4 show `1,2,2`; 3 board entries 1,3,4 show `1,2,2`. Multiple cards drawn in the same turn are distinct entries (same number, no merge). Tooltip: `entered hand on personal turn 4 → Round 2`.
- Anchors are normalized to the 1315×700 replay-board image (`x`,`y` 0…1) and mapped through the **same scaledToFill math** as the battle background: `scale = max(w/1315,h/700); ox=(w-1315*scale)/2; oy=(h-700*scale)/2; point=(x*1315*scale+ox, y*700*scale+oy)`. So resizing the window keeps them attached. New file: `OpponentEntryTurnView.swift`. `battleBody` puts the marker layer at zIndex 13.
- Fixture hand anchors: (0.4236,0.0290), (0.4470,0.0290), (0.4705,0.0290) — left/top corners of the top hand row in the board image. Board anchors: (0.4335,0.326), (0.5034,0.326), (0.5856,0.326) — top-centre of the 3 opponent minions.
- While `opponentEntryTurns != nil`, the top-centre `Standard · Legend · Change deck · Starting hand` capsule is hidden (it collides with hand-card top-left badges; the caption is debug/navigation chrome only).
- New battle field: `opponentEntryTurns: {hand:[…], board:[…]}` (optional → old fixtures still decode).

## Firestone source grounding (Craft evidence)
- `opponent-card-turn-number.component.ts` (ev_643358ed816976bd31ccc929e7756fed176bb2a47ca523a8d38e68680cc89823): `metaInfo.turnAtWhichCardEnteredCurrentZone`; `'mulligan' → 'M'`.
- `game-state-meta-info.service.ts` (ev_8b3f7465a623bafec7f8a1a3518d6c0219fac1f30c68777534fd8ab5de2ea590): `turnAtWhichCardEnteredCurrentZone` / `turnAtWhichCardEnteredHand` are filled only when undefined (`?? currentTurn`) → the **first** entry turn is retained; cards drawn in the same turn each keep the same value individually.
- Firestone `minion-on-board-overlay.component.ts` actually displays `playOrder` at top-centre. Per user requirement our board badges use **entered-hand round**, not play order. Keep `enteredTurn` for both hand/board; future `playOrder` can be a separate field.
- REA's `inspect_artifact` rejected this PNG as unsupported binary format and `inspect_file_strings` only lists compressed bytes; anchor measurement was done with PIL grid crops + the final screenshot (1315×700 source; displayed via scaledToFill, see formula above).

## Capture method
### Prototype verification (works now)
```bash
winid=$(swift /tmp/list_fs_windows.swift | awk '/Firestone Firestone \(/ {print $1; exit}')
screencapture -x -o -l "$winid" /tmp/134-en-tracker-battle.png   # 2560×1720 captured content
```
Then view the screenshot (or crop / OCR) to check numbers: hand 1,2,2 at the top-left corners; board 1,2,2 at the tops of the three opponent minions. The same normalized anchors work at any window size because they are transformed with the background's own scale/crop math.

### Real-game capture (next)
1. Capture only the Hearthstone window: macOS ScreenCaptureKit `SCContentFilter(desktopIndependentWindow:)` + `SCScreenshotManager.captureImage` (or `CGWindowListCreateImage`). Prefer 2×/native backing; crop the board rect and rescale the 1315×700 anchor space to it.
2. Get entry turns from **Power.log** (not pixels): enable `[Power] LogLevel=1`; parse entity IDs, `TAG_CHANGE`→HAND and `BLOCK_START` `DRAW`. On each opponent draw create one record `{entityId, enteredTurn=currentTurnNumeric}` — append each event separately, never dedupe by card ID, so multi-draw in one turn survives. On move HAND→BOARD carry the same `enteredTurn`; the badge's round is `(enteredTurn+1)/2` (first/second player personal turns alternate).
3. Locate hand cards: re-use Firestone's `opponent-card-infos.buildHandAdjustment()` count→(left,top) offsets scaled by viewport (1..10 hand sizes), or detect card corners with Vision rectangles. Current fixture uses the measured static anchors above. Board minions: use slot anchors / detected minion tops (x-centre). Store normalized anchors in JSON so renderer and capturer share the same convention.
4. After capture: draw, sleep one frame, screenshot via the verification path; check badge centre against anchor (tolerance ≤3 px). If window size/aspect changes, recompute with the scaledToFill formula rather than hard-coding screenshot pixels.
5. Known limits: card back does not reveal entity; log+tracker history is needed for per-card entry turn. Web/other resolution: calibrate from a fresh screenshot; the normalized anchor stays in 1315×700 board space.
