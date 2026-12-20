# Battlegrounds · Rating (MMR graph) vertical slice

Reference `Battlegrounds_App_window/041_dde70ac4.png`.

- `BattlegroundsRatingBackend`: 92-point MMR series bounded 0..5000, peak 4750, current 2650, `Show each match`/`Show daily`, `Past 7 days` (suffix 28) / `Past 30 days` / `All time` filters.
- `BattlegroundsRatingViews`: 2 filter menus + Peak/Current labels + MMR / Matches caption + Canvas chart (10 horizontal Y grid labels 0..5000, x match numbers, gradient area + purple line).
- Wired `battlegrounds/personal-rating`. Self-test added: 92 points, peak>=4500, 7-day=28 → PASS.
- Screenshot `27-en-bg-rating.png`.
- Remaining BG tabs: Trinkets, Records Broken, Perfect Games, Leaderboards, Simulator.
