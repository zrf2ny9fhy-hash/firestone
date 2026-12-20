# Achievements slice

Reference: Achievements 095 (Categories grid), 093 (Neutral Keywords list).

- `AchievementsBackend.swift`: 13 categories with exact screenshot counts (Hearthstone 2300/4140, Global 34/39, Ladder 19/60, Amazing Plays 24/50, Deckbuilding 10/95, Thijs 11/14, Battlegrounds 253/278, Galakrond 15/254, Tombs of Ter... 181/298, Dalaran Heist 103/358, Rumble Run 89/306, Monster Hunt 118/211, Dungeon Run 103/214); 6 Neutral Keywords achievements with descriptions, filled/total crown tiers, state; filter All/In progress/Completed; pinnedIDs; selected category; list progress 42/65 and breadcrumb.
- `AchievementsViews.swift`: `AchievementsCategoriesView` 5-column category cards with symbol, exact count/progress bar, clicking opens the list tab. `AchievementsListView` breadcrumb, FSFilterMenu, 42/65 bar, rows with icon placeholder, title, description, 5 crowns, pin toggle.
- Fixed a detail: SwiftUI localized Int interpolation showed `2,300/4,140`; now uses Text(verbatim:) -> `2300/4140` matching original.
- Wired `achievements/categories` and `achievements/list`; new env object; self-test 13 categories, 2300 count, 6 rows, Completed filter 1, pin toggle, category select -> PASS.
- Screenshots 41-en-achievements-categories.png, 42-en-achievements-list.png.
- Limitation: achievement icon art uses SF Symbols instead of original card art; only Neutral Keywords list content authored (other categories still show the same list path when clicked).
