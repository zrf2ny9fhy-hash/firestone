# Round 28: official Hearthstone rune icons + aligned filter dropdown borders

## Official rune icons
User asked: “这个符文请照搬炉石传说游戏内的图案”.
Firestone source `libs/legacy/feature-shell/src/lib/js/components/decktracker/overlay/dk-runes.component.ts` lines 117/128 uses:
`https://static.zerotoheroes.com/hearthstone/asset/firestone/images/runes/{rune.toLowerCase()}.png`
with enum keys FROSTRUNE/BLOODRUNE/UNHOLYRUNE plus `emptyrune.png` for unfilled slots.
Downloaded 4x 128x128 RGBA PNG into `Resources/RuneIcons/{frostrune,bloodrune,unholyrune,emptyrune}.png` (HTTP 200).
They show the in-game rune faces: Frost = blue circular four-petal sigil; Blood = red diamond drop; Unholy = green square skull; empty = hex.
Added `RuneIconStore` (MetaArtStores.swift) to load them from Bundle.main/module. `runeButton` now renders the PNG (30pt, interpolated) and no longer draws a gradient circle + SF Symbol + custom ring. Fallback only if image missing. 82/84 screenshots recaptured.

## Dropdown border overflow
User: “我不喜欢下面边框超出来，凡是这样的全都改对齐”.
Cause: FSFilterMenu trigger uses `.frame(width: width)` but menu overlay used `.frame(width: max(width,155))` → for class width 135, menu border stuck out 20pt.
Fix: menu overlay now `.frame(width: width, alignment: .leading)` exactly like trigger. Option Text gets `.lineLimit(1).minimumScaleFactor(0.72)` to stay readable in narrow widths.
CUA AX bounds confirm: trigger Death Knight = [481,157.5,136,31]; open menu Mage option = [481.5,307,135,30] — same width, no 155 spill. All FSFilterMenu-based dropdowns (Wild, All tribes, All costs, page filters) inherit the fix.
Screenshots 84 (menu aligned) and 82 (clean, official rune icons). Build + selftest PASS.

## Follow-up 2026-12-20: red minus icon removed
User: “这个红色圆圈带一横的删除符号可以不用了”. Since selected rows already remove on whole-row click (Round 27), the decorative `minus.circle` image has been deleted from `selectedRow`; the row now shows only cost, name and ×count (right-aligned). Click-anywhere removal + hover preview remain unchanged. Screenshot 88 / refreshed 82.
