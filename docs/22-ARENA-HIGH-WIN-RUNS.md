# Arena · High-win runs slice

Reference `Arena_App_window/069_7148da4f.png` (list) and `070_7dbb6c91.png` (View deck).

- `ArenaHighWinsBackend`: 12 runs from Mar 17, 2024 with 11-3 / 12-2 / 12-1 scores and hero classes; All classes filter; 11+ wins / 12+ wins filter (12+ => 6 rows; Mage => 1 row); selectedRunID detail state; 30-card deck list; launch hook `--arena-high-win 2`.
- `ArenaHighWinsView` list: two FSFilterMenus, date group, 11-win orange sparkle / 12-win gold seal, class avatar, View deck + deck stack button. Detail: Back to high-win runs, Run overview, 12-2 score / class / View run, Copy code, 30-card two-column deck list.
- Shell wires `arena/arena-high-wins-runs` and new env object. Self-test adds 12 rows / 12+ filter 6 / Mage filter 1 / selected run / deck 30 → PASS.
- Screenshots 37 (list), 38 (detail run 2).
- Not yet authored: original 070 right-side three-column Draft picks matrix; our detail is a simplified deck-list detail.
- Arena tabs now all real: My Runs, My Stats, Class Tier List, Card Stats, High-win runs.
