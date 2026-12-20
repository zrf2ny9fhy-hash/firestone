# Round 32: Replays detail — 091 Hearthstone board viewer and 092 Battlegrounds recap

- Cropped original gallery 091 board region (after removing header) to `Resources/ReplayAssets/replay_board_091.png` (1315x700) and 092 recap content to `Resources/ReplayAssets/replay_bg_recap_092.png` (1171x1385) via `ReplayCaptureStore`.
- `ReplayMatchDetailsView`: normal replays now show the full board image (instead of “REPLAY PREVIEW” text box) with current timeline event caption, existing View online / playback controls / timeline list. `record.isBattlegrounds` hides the generic replayHeader and shows the 092 recap image in a scrollable page.
- Added `--replay-id r1|r12` hook; `ReplaysBackend.loadIfNeeded` reads it. ReplayMatchDetailsView .task also loads backend for direct deep link.
- Added `.id(record.id)` to the FSPageScroll so switching replay (e.g. r1 initial → r12 load) resets scroll to top (fixed mid-page screenshot).
- selftest: r12 is battlegrounds 3rd place; both capture assets present; reset to r1.
- Screenshots 97 (091 board), 98 (092 BG recap top).
