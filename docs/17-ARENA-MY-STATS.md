# Arena · My Stats vertical slice

Reference `Arena_App_window/071_8912950a.png`.

- New `ArenaStatsBackend.swift`: leaderboard average 6.924; 11 class rows copied from screenshot (Death Knight…Warrior) with runs, wins per run, games played, winrate, winrate first/coin, time played; Total row (282 runs / 2819 games / 72.97% etc); sortable columns; time filter and Show as % state.
- New `ArenaStatsViews.swift`: FSFilterMenu All time, Show as % switch, Leaderboard average card, sortable header row using FSSortHeader, 11 color-avatar rows + Total, monospaced numbers, Open Sans typography.
- Shell wires `arena/arena-stats`; env object added; self-test added: 11 rows, total games 2819, winrate sort first=Death Knight, class sort first=Death Knight → PASS.
- Screenshot `31-en-arena-stats.png`.
- Arena remaining: Class Tier List, Card Stats, High-win runs.
