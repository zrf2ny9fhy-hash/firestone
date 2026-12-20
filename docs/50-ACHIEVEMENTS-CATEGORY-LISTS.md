# Round 29: Achievements category + subcategory-specific lists with dynamic progress/path

Before: every category click kept the same 6 rows and fixed `42/65` / fixed breadcrumb `Hearthstone › Gameplay › General › Neutral Keywords`.

Now:
- Added `AchievementSubcategory` and `AchievementListSection` to AchievementsBackend.
- `selectedSubcategoryID`; `subcategoryOptions`; `activeSection`; `listPath/listCompleted/listTotal` are computed from the active section.
- `filteredAchievements` filters only the current section by `All achievements / In progress / Completed`.
- `openCategory` picks first subcategory (if any); view renders pill tabs when >1.
- Tombs of Terrors (categories[8]) has two subcategories from gallery screenshots 096/097:
  - `Amazing Plays` → path `Tombs of Terror › Amazing Plays`, 2/20, rows: Unstoppable - K'zrath, Tekahn, Vesh, Xatma; Tinyfins Invasion. Completed filter yields 2 (Xatma, Tinyfins).
  - `Bosses` → path `Tombs of Terror › Bosses`, 99/146, rows Ammunae / Battrund / Craz; Completed 1.
- Hearthstone still uses existing 6 rows / 42/65 / the old path.
- Every other category now has its own 4 mock rows (First …, Veteran, Master, Completionist) and percent from category data, path `<Category> › Achievements`; no shared list.
- selftest: Deckbuilding 4 rows path/total; Tombs Amazing 2/20 → Bosses 99/146; Global list path; all existing checks pass.
- CUA verification: invoked category AXButton `Tombs of Ter..., 181/298` → tree shows Amazing Plays/Bosses buttons, 2/20, Unstoppable rows; invoked Bosses → 99/146, Ammunae/Battrund/Craz.
- Screenshots 89 (Amazing Plays), 90 (Bosses).
