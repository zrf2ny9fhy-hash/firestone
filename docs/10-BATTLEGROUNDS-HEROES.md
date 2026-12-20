# Battlegrounds · Heroes vertical slice

Reference: `Battlegrounds_App_window/032_5b5ab7bc.png` (hero tier list) and `034_fc120339.png` (hero detail). REA source fields seen in `bgs-hero-stats-info` component: heroName, dataPoints, averagePosition, pickrate, placementDistribution, tribes, netMmr.

- New `BattlegroundsHeroesBackend.swift`: 12 mock heroes, Tier A (7) / Tier B (5), games, avgPlacement, 8-bin distribution, bestTribes, top1/top4, netMmr.
  - Filters: Top 50% (6200+)/Top20%/Top1%, All/No/Anomalies active, 10 tribe choices, Last patch/29.2/29.0, All tiers/A/B, True rank toggle.
  - `filteredHeroes` + `tiers` grouping.
- New `BattlegroundsHeroesViews.swift`: hero table (Hero | Avg. Placement | Placement Distribution | Best tribes), section headers Tier A/B, colored hero initial avatar, 8-bar distribution, 3 colored tribe circles; click opens detail (`--bg-hero-id queen-azshara` screenshot hook).
- Hero detail: General stats (Games played, Avg. position, Top 1, Top 4, Avg. net MMR), chips All ranks/All anomalies/All tribes/Past 30 days, tabs Strategies / Combat winrate / Warband stats / Last warbands; chart regions are explicit UI-only placeholders for now.
- BG tab order changed so Heroes is the first/default tab (matching 032 screenshot selection).
- Self-test: 12 heroes, tier grouping keeps all, Tier A filter works, Beasts filter works → PASS.
- Screens: `22-en-bg-heroes.png`, `23-en-bg-hero-detail.png`.
- All UI English; no Chinese strings remain.
