# Round 27 deckbuilder fixes: 11-class menu, tribe filter, left-row click/hover

## 1. Class dropdown showed only Death Knight
Root cause: not missing options. `heroClassOptions` has 11 names; `FSFilterMenu` rendered its overlay in a 30pt-high proposal. `.frame(maxHeight:360)` did not expand it, so the `ScrollView` was 30pt tall and only the first option (current Death Knight) was visible.
Fix: `FSFilterMenu` dropdown now gets explicit row-height `min(max(1, options.count) * 30, 360)`. Header and toolbar also get `.zIndex(1000)` so the expanded menu is above grid content.
Verified with CUA accessibility tree (window 11060/11097): after invoking Death Knight button, the tree lists Demon Hunter, Druid, Hunter, Mage, Paladin, Priest, Rogue, Shaman, Warlock, Warrior (plus current Death Knight). Invoking Mage: `Card pool 2,107 of 6,008`, `Ongoing (0 / 30)`, no DK runes. screenshot 84-en-deckbuilder-class-menu.png; clean Mage 83 (recaptured via CUA). Switching back restores DK 13/30 (selftest).

## 2. Filter semantics per user
- Dropdown 1: format — Standard / Wild (already correct).
- Dropdown 2: now **tribe/race**, replacing previous card type filter. `tribeFilter` default `All tribes`; `tribeOptions` is derived from reference `RefCard.races` via refTribeLabel: All tribes, Beast, Demon, Dragon, Elemental, Mech, Murloc, Naga, Pirate, Quilboar, Undead, plus "All" (ALL-race cards such as Amalgam).
- Dropdown 3: mana cost — All costs / 0…7+ (unchanged).
CUA verification: opened tribe menu, options listed; selected Beast with Mage+Wild → `Card pool 208 of 6,008` (matches independent json count). selftest asserts any Beast filtered card has Beast and returns all to All tribes.
Source: no external data; races are already in reference library from raw cards_enUS.

## 3. Left selected-list interaction (like in-game)
- Clicking **anywhere** on a selected row removes one copy. Implemented with `.contentShape(Rectangle()).onTapGesture { backend.remove(card) }` on selectedRow. The red minus circle is now a plain Image (no Button), so a click cannot double-remove.
- Hovering a selected left row sets `leftHoverCard` and shows a 300pt 512x full-card preview near the grid (`.onHover` on selectedRow). Screenshot 82 recaptured while Cold Feet is hovered: big Cold Feet card visible; Ongoing (13 / 30).
- Right card catalog hover details removed (deleted `hoveredCard` state, `.onHover` on builderCardTile and its `.help(label)`); right click still offers View card details via context menu. Typing search etc unchanged.
CUA verified click: before `Ongoing (13 / 30)`; window-directed `click` on left Horn of Winter AXStaticText → `Ongoing (12 / 30)` and Horn row missing. (CUA mouseMove itself returns HOVER_UNAVAILABLE without systemInput; the pointer-hover screenshot was captured by CUA screenshot while the actual cursor was over Cold Feet.)

## 4. Other
- Removed `ModulePlaceholderView` struct & fallback from ShellView (now grep 0); SettingsMockView kept; docs45 corrected.
- build+self-test PASS.
