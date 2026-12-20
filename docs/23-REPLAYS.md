# Replays slice

Reference: Replays `090_27d643a4.png` (list) and `091_af0a2f59.png` (match details preview).

- `ReplaysBackend.swift`: 12 replay records: 6 Ranked (Nov 10, ranks 9/10), 5 Arena (Nov 09, 0-0/2-1 etc.), 1 Battlegrounds (2842, 3rd, 22:51 min); outcomes, regions, hero classes, opponent, duration, 7-point mock timeline; All regions + All game modes filters; Use class icons toggle; selectedReplay state.
- `ReplaysViews.swift`:
  - List: 2 FSFilterMenus, Use class icons switch, date groups, win/loss left color strip, hex rank/arena score, colored class icons (circle or text tile according to toggle), VS opponent, duration, Watch + play button; Watch selects record and switches to match-details tab.
  - Match details: back date button, win bar with classes/Sinah/duration/Watch, mock REPLAY PREVIEW card (turn, event, n / 7), View online toast, transport controls, 1x/2x/4x/8x speed selector, clickable timeline; Play auto-advances with timer.
- Self-test: 12 records, 2 date groups, Arena filter 5, Americas filter 2, selection Zochi, timeline ≥5 -> PASS.
- Screenshots 39-en-replays-list.png, 40-en-replay-match-detail.png.
- Not authored: original full Hearthstone board screenshot in 091; this is a mock playback preview. BG 092 recap not done.
