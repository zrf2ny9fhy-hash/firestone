# Round 30: Profile match stats — 4 clickable mode cards with mode-specific tables

Screenshots 109–112 show that the four top mode cards are selectable and change KPI + table:
- Ranked: 54.2% / 2457 - 2077; 11 class rows (existing MockData.classRows) with Wins/Losses columns.
- Arena: 62.8% / 658 - 389; 11 class rows, Death Knight '-' with 0 matches, DH 100.0% / 2 / 2 / 0.
- Battlegrounds: initially '-' / 0 - 0 / 0 Top 1; after selecting: 64.5% / 1114 - 838 / 407 Top 1, 13 hero rows (Arch-Villain Rafaam ... ), columns become **Top 1 / Top 4**.
- Duels: 43.8% / 231 - 296, 12 rows (Mozaki, Master Duelist ...), Wins/Losses.
Implementation: new `ProfileMatchStatsData.swift` (`ProfileMode`, `ProfileStatRow`, `ProfileModeStats`, `ProfileMatchStatsBackend`). `MatchStatsView` now uses clickable ModeCards through the backend; selecting mode resets sort; column headers come from active.primaryLabel/secondaryLabel; sort mapping wins/losses uses primary/secondary. BG lazy-loaded flag mimics screenshot 109 state before selection. CLI `--profile-mode` hook added. selftest: modes, counts, labels, BG lazy load, Duels rows.
