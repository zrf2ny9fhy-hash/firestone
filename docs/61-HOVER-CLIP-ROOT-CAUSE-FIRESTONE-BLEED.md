# Why hover was clipped at the left border — and the Firestone bleed fix

Symptom: at centered `scaleEffect(1.06)` the left 5–9px of the hovered deckbuilder row is cut at the column edge.
Cause:
- SwiftUI `ScrollView` clips content to its bounds. The selected row's left edge was exactly x=0 of the scroll content.
- `FirestoneDeckCardRow` used `.scaleEffect(1.06)` after `.frame` with no room to expand; centered scaling moves the left edge to about -3px, which lands outside the ScrollView clip → cropped.
- Our `FirestoneDeckCardRow` `.clipped()` is applied BEFORE `.scaleEffect`, so it only clips to its original rect (not the cause). Outer ScrollView is the clipping layer.

Why Firestone can overflow:
- `deck-list-static.component.scss` sets host `left: 10px`, and `.deck-list` `width: calc(100% + 20px); min-width: calc(100% + 20px); left: -10px; position: relative;` → the scroll container itself bleeds 10px beyond the host on both sides, giving room for the hovered row.
- `deck-card.component.scss`: `.deck-card:hover { transform: scale(1.1); z-index: 9; }`.
So the original isn't unclipped; it gives its scroll content a 10px bleed (+ additional overhang room) and z-index stacking.

Fix replicated in SwiftUI:
- Deckbuilder selected-list inner VStack: `.padding(.horizontal, 10).padding(.vertical, 4)`; rows become 280 wide; scale 1.06 extends ~1.6px to left, still > 0 → no clip.
- `selectedListHeight` formula +8 (count*38+8, cap 624); hover preview rowCenter +4 to stay centered.
- DeckDetail deck list same 10px horizontal +4px vertical padding; `deckPreviewTop` center +4.
- Keeps centered 1.06 scale + y -2 lift (no x-offset).
Screenshot 96.
