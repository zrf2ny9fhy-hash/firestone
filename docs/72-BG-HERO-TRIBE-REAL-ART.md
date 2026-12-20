# Battlegrounds hero/tribe real art (Heroes, Your stats, Hero Library, Perfect Games)

User: “战棋模式图像也对齐” with Firestone Heroes / Your stats screenshots (“类似这样”/“和这样”).

Evidence:
- Firestone `bgs-hero-portrait.component.ts` heroIcon = `https://static.zerotoheroes.com/hearthstone/cardart/256x/${heroCardId}.jpg`; frame = `.../asset/firestone/images/bgs_hero_frame.png`, health badge on portrait.
- `@firestone-hs/reference-data` `bgs-utils.js` getTribeIcon = `cardart/256x/${getReferenceTribeCardId(tribe)}.jpg`; mapping resolved from package 3.0.227 CardIds.
Downloaded to Resources (136 files, 2.2MB):
- BGHeroPortraits/{heroId}.jpg for all 125 reference_library.heroes + _hero_frame.png
- BGTribeIcons/{tribe}.jpg for Beasts/Mechs/Demons/Dragons/Murlocs/Pirates/Elementals/Naga/Quilboar/Undead.

New BGHeroArtStore.swift: loads images; BGHeroPortraitView (Firestone polygon arch clip + hero frame + health number); BGTribeBadge (circle real art, singular→plural handle).
Wired:
- BattlegroundsHeroesView: heroRow real portrait 58×66 + health (Patchwerk 60 etc), best tribes 44pt real tribe icons; loads refLib in task.
- BattlegroundsYourStatsView: hero portrait 42×48 + health; loads refLib.
- ReferenceHeroLibraryView: 125 heroes use BGHeroArtStore.heroImage(hero.id) (fallback class art/shield removed).
- BattlegroundsPerfectGamesView: hero portrait + lineup BGTribeBadge; loads refLib.
Fixes: important refLib.loadIfNeeded() added to Heroes/YourStats/PerfectGames tasks — direct launch had refLib empty -> all hero lookups nil before.
Selftest: hero art BG22_HERO_007 & tribe art Beasts non-nil.
Screenshots 113,114,115,117.
