# 74 Match stats — Firestone reference rework

User supplied the four Match stats reference screenshots (Ranked / Arena / Battlegrounds / Duels) and asked: match it closely, watch font/icons/colors/background/frame/layout, four cards switch on click, default first (Ranked), and the four mode icons slightly larger + shifted down.

## Mode cards / header
- Official Firestone mode icons: `https://static.zerotoheroes.com/hearthstone/asset/firestone/images/mode/{constructed,arena,battlegrounds,duels}.webp?v=2`, downloaded to `Resources/ModeIcons` (+ PNG conversion). `ProfileMode.iconName` + `MatchStatsModeIconStore`.
- Mode card: radius 15, padding 20, minHeight 228; background = white 0.08 / 0.12 (selected); border selected = FS.accent; active tile = exact `--default-title-color` border like source.
- Per user final tweak: mode icon height 75 → 82, +4 top padding (slightly larger and lower).
- Values: Winrate/Matches, win count #61ff47, loss count #ff4747, hyphen #d9c3ab, BG `Top 1` #f0ff0d. Negative winrates #ff4747, positive #61ff47.
- All four modes use the **same** arena reference background #280e10 (was previously only Arena; user: “四张图背景颜色一致你也保持一致”).
- Default mode remains Ranked (first card); click switches mode and resets sort. `--profile-mode` CLI still supported.
- Source: Firestone `profile-match-stats-mode-overview.component.ts/.scss` and `profile-match-stats.component.ts` (mode icon URLs, rgba backgrounds, colors, radius).

## Table
- Name first, then round icon (matches source template: class-name then class-icon) — we previously had icon before name.
- Columns follow source proportions at screenshot scale: 410 / 150 / 225 / 150 / 150, centered headers/values; Name field left, icon column aligned; header height 40, row height 40 + 5 gap, uniform row background white 0.08; font 14.
- Ranked/Arena rows: ClassIcons via ClassCrestStore (Death Knight…Demon Hunter).
- Battlegrounds rows: circular hero art (no arch, no health badge) like reference; `roundHeroImage`. Added missing rows from reference: Master Nguyen 63.4/41/12/26, Edwin VanCleef 33.3/39/3/13 → 15 rows.
- Duels rows: **PVPDR_Hero_*** dedicated hero card art for all 12 heroes (previous SCH_*/Veteran card arts were wrong — most visibly the first three: Mozaki / Professor Slate / Star Student Stelina showed minion art). Downloaded PVPDR_Hero_Mozaki, Slate, Stelina, Fireheart, Omu, Vanndar, Willow, Turalyon, Elise, Reno, Scarlet (was already PVPDR), Rattlegore. `MatchStatsHeroArt` map by name.
- Removed the “UI-only prototype…” footnote.
- Header sort arrows + click sorting retained.

## Verification
- selftest: default Ranked/11 rows; BG starts un-loaded; arena switch; BG 64.5%/1114-838 after select; BG now 15 rows incl Nguyen/Edwin; Duels 12.
- Screenshots: 125-ranked, 126-arena, 127-bg, 128-duels (final2).
