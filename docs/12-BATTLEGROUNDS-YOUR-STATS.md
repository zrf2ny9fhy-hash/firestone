# Battlegrounds · Your stats vertical slice

Reference: `Battlegrounds_App_window/040_7e2778cb.png`.

- New `BattlegroundsYourStatsBackend.swift`: totals Highest MMR 6006 / Matches 1867 / Time played 457h 49m, trend sparkline values, 10 mock personal hero rows with avgPlacement / games / netMmr / 8-bin distribution. Filters All regions / Heroes / Battlegrounds / All time (UI state).
- New `BattlegroundsYourStatsViews.swift`: 4 filter menus, 3 stat cards, Canvas sparkline, personal hero table (Hero | Placement | Games played | Net MMR | Placement Distribution), colored avatars and bars.
- Shell wires `battlegrounds/your-stats`; env object added; self-test checks 10 rows, 6006/1867 totals, 8-bin distributions → PASS.
- Screenshot `26-en-bg-your-stats.png`.
- Remaining BG tabs: Trinkets, Rating, Records Broken, Perfect Games, Leaderboards, Simulator.
