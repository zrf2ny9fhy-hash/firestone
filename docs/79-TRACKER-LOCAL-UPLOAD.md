# Tracker local-client upload: win rate + deck details

## Payload (POST JSON)
`TrackerUploadPayload` (schema 1):
- `sentAt` (ISO8601)
- `deck { id, name, heroClass, format, rank, cards:[{id,name,cost,count,rarity}], cardTypes, cardCount }`
- `stats { wins, losses, games, winRate, lastResult }`

Endpoint precedence: `--tracker-upload-url <url>` → env `TRACKER_LOCAL_UPLOAD_URL` → `http://127.0.0.1:47810/tracker/upload`.

## When upload fires
- app boot / deck pick (`chooseDeck`) / pre-battle (`continueToBattle`) after `TrackerStatDatabase.recognize` (deck details + current winrate).
- `--tracker-result win|loss` → `TrackerStatDatabase.recordResult` (SQLite `deck_mode_stats` wins/losses updated) → upload with `lastResult`.
- `ConstructedTrackerBackend.reportResult(won:)` is available for an in-app result action.

## Local receiver (included, no dependencies)
`python3 tools/tracker_local_client.py --port 47810`
- GET /health → `{"ok":true,"service":"tracker-local-client",...}`
- POST /tracker/upload → append received record to `~/Library/Application Support/FirestoneUIPrototype/local_client_inbox.jsonl`; response `{"ok":true}`.

## Verified run (2026-12-20)
```
python3 tools/tracker_local_client.py --port 47810 &
open /Applications/Firestone.app --args --section constructed --tab tracker \
  --tracker-deck d01 --tracker-phase battle --tracker-result win \
  --tracker-upload-url http://127.0.0.1:47810/tracker/upload
```
- inbox: 1 line, payload `deck d01 Rainbow Mage Standard Legend cards 18 32`, `stats { losses:6, games:15, winRate:60, wins:9, lastResult:'win' }`; first card `Arcane Artificer 1 ×2 Common`.
- SQLite `deck_mode_stats` → `d01|Standard|Legend|9|6`.
- Tracker bottom-right status capsule shows `Local client upload ✓ 200 · 9W-6L · 60.0%` (stays "Local upload failed: …" if no receiver is listening).

## Files
- `TrackerLocalUpload.swift` — payload + URLSession POST + endpoint config.
- `ConstructedTrackerData.swift` — `uploadStatus`, `reportResult(won:)`, `sendUpload` from boot/chooseDeck/continueToBattle/--tracker-result.
- `ConstructedTrackerView.swift` — bottom-right upload status capsule.
- `tools/tracker_local_client.py` — local HTTP receiver → JSONL inbox.
