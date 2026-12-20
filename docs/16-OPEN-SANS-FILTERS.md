# Open Sans + original-style filter menus

User request: all similar multi-category dropdowns should look like the reference, and the font should match the original.

## Fonts

- Downloaded official Open Sans static TTFs (Regular/Medium/SemiBold/Bold) from googlefonts/opensans into `Sources/FirestoneUIPrototype/Resources/Fonts` (with upstream OFL.txt).
- `FSFonts.registerAll()` registers them with CoreText at app start (before self-test). `FSFonts.isAvailable()` checked in self-test -> PASS.
- `FSFont.ui(size, weight)` maps regular/medium/semibold/bold to OpenSans-* and replaces all text `.font(.system(...))` calls across the app (223 text style calls). SF Symbols (Image(systemName:)) left system-sized.
- ShellView sets `.font(FSFont.ui(13))` as default for views without explicit fonts.
- 13 matches Firestone's shared filter-dropdown CSS (Open Sans 400 / 13px / 30px).

## Shared filter dropdown

Found original CSS `filter-dropdown.component.scss`: font Open Sans 13, height 30, optional width 155, background rgba(255,255,255,.08), 1px border `--color-3`; caret 30px using `--color-1`; no extra front arrow; options list 30px rows on `--color-7` with `--color-3` border/row separators.
From Battlegrounds theme: color-1 #dfb3d3, color-2 #ce73b4, color-3 #841063, color-4 #5f0b47, color-7 #1e0116.

- New `FSFilterMenu`: text left, right triangle caret at 30px, 30px height, white 8% fill, 1px #841063 border, 13pt Open Sans, #dfb3d3 text, custom dropdown list in #1e0116 with same font and 30px rows; selecting closes.
- Replaced all 11 repeated menu helpers across Constructed, Stats, Ranking, Meta, Battlegrounds (Heroes/Quests/Rating/Cards/Your stats/Perfect Games) and Arena Runs.
- New `FSSortHeader`: title + stacked up/down carets, current direction bright; Cards Impact now uses it.
- Screenshot `30-open-sans-cards.png` shows: no extra chevron; uniform original-like dropdowns; Open Sans UI; 10 BG tabs still fit.
- Build + all backend self-tests PASS; app rebuilt/signed.
