# Battlegrounds · Quests & Rewards vertical slice

Reference: `Battlegrounds_App_window/037_d61e1a34.png` (Quests) and `038_e6fd252d.png` (Rewards).

- New `BattlegroundsQuestsBackend.swift`
  - 10 mock quests: name/games/avgTurns/tier (Tier A one row, Tier B 9)
  - 8 mock rewards: name/games/avgPlacement/tier (Tier S/A/B)
  - mode `Quests` / `Rewards`, query filter, rank/time filters per mode, Group by Tier
  - `--bg-rewards` launch hook
  - reward header text: Last updated Less than an hour ago - Total games 77,995
- New `BattlegroundsQuestsViews.swift`
  - dynamic top menus, search placeholder Search quest... / Search reward...
  - Quests table: Quest | Avg. Turns to Complete, tier sections
  - Rewards table: Quest reward | Avg. Placement, Tier S/A/B sections
  - empty states for search
- Shell wires `battlegrounds/meta-quests`; env object added; self-test covers 10 quests / 8 rewards / tier grouping / Murder search=2 / Tier S first → PASS.
- Screens: `24-en-bg-quests.png`, `25-en-bg-rewards.png`.
- Note: tab id remains `meta-quests` for routing; label stays Quests.

Next BG todo: Your stats, Trinkets, Rating, Records Broken, Perfect Games, Leaderboards, Simulator.
