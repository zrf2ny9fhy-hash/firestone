# My Decks: show whole deck without inner scroll; unify hover/click to face-only pin

User: “metadecks改成照搬mydecks里的记牌模式，mydecks也得改成不用下拉就能显示全整个卡组，先改mydecks里的记牌器” then posted My Decks detail Reverberations MetaCardDetailSheet: “my decks还有这种显示，按照之前我说的改”.

1) My Decks DeckDetailView deckListPanel:
- Removed inner `ScrollView` + `FirestoneScrollLane` + fixed 480 height.
- 18 unique rows (30 cards) now natural height: 18*26 + 17*1 + 8 = 493pt → full deck visible without any inner scroll (screenshot 107). Page itself fits at 1280x860.
- Kept 10px horizontal + 4px vertical padding (hover bleed), hover preview alignment.
2) My Decks interaction unified with Meta detail:
- Removed `detailCard`, `.sheet(item:) MetaCardDetailSheet`, and its onTapGesture assignment.
- Added `pinnedCard` + hover state machine: hover enter show 260pt card face, leave hide; click toggles pinned; when pinned, full-page 0.001 transparent overlay catches outside tap and clears both states.
- Preview is shared `pinnedCard ?? hoveredCard`; no name Text; centered via existing deckPreviewTop (image-only height).
- highlighted: pinnedCard?.id == ref?.id gives pinned row the 3D border.
- `--hover-deck-card` screenshot hook now sets pinnedCard (not old pinnedHoverName).
3) Meta detail card list now mirrors My Decks deck tracker (after 203e388 284→): width 246, row height 26, row spacing 1, horizontal 10 / vertical 4 padding, columns space-around with spacing 123. Screenshot 108.
4) Fixed screenshot hook race: after `await refLib.loadIfNeeded()` parent may already be loading so call returns immediately while `refLib.data` still nil → add `while !refLib.isLoaded { sleep 50ms }` before reading hook name in DeckDetailView and MetaDeckDetailView. (This is why screenshot 108/109 once showed no pinned preview / wrong pointer-hovered card.)
- selftest PASS. screenshot 109 = MyDecks pinned Reverberations card face.
