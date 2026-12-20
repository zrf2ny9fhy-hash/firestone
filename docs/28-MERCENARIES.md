# Mercenaries slice

Reference `Mercenaries_App_Window/080_aee325fd.png` (Progression), `081_6099d563.png` (My PvP Teams).

- `MercenariesBackend.swift`: 9 mercenaries from screenshot (Alexstrasza, Anduin Wrynn, Antonidas, Aranna Starseeker, Archimonde, Arfus, Baine Bloodhoof, Balinda Stonehearth, Baron Geddon) with lvl, role, XP/max, coins left/needed/farm, tasks (16/18 … Maxed!), 3 ability levels and 3 equipment levels, owned flag. Filters All upgrades / Missing upgrades / Fully upgraded, ownership filter, search, Name sort. One Nature PvP team with 5 members, 1 games, 0% win rate, Used Oct 26 2023, All regions filter.
- `MercenariesViews.swift`: Progression table (FSSortHeader Name, numeric columns, coin icons, ability circles, equipment badges) and My PvP Teams grid with team card + 5 member circles.
- Shell wires mercenaries/personal-hero-stats + my-teams; env object; self-test rows 9, name sort, search Anduin, missing only 1, fully upgraded 1, team 1, region filter → PASS.
- Screenshots 45-en-mercenaries-progression.png, 46-en-mercenaries-teams.png.
- Limitation: hero art/role icons replaced with SF Symbols/initials; abilities/equipment are stylized circles/badges.
