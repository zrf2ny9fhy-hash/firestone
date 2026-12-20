# Round 32: 3D hover emphasis + hover preview gap

User feedback: “卡牌详情可以再多近一点，留一点空就行” then “这个超出效果没有做好” and “做出一种类似三维凸显的效果”.
- Tightened gaps: deckbuilder preview `.padding(.leading, 90)` → 4 (HStack gap 18 -> total gap 22px), DeckDetail preview offset -292 → -280 (gap 20px); vertical centering unchanged from Round 31.
- Removed plain `.scaleEffect(1.1)` overflow. Replaced hover emphasis with a layered 3D-raise look:
  - top white highlight → clear → bottom black shading gradient overlay (0.20/0.22)
  - metallic gradient stroke (white 0.65 → FS.accent → black 0.55) 2px when highlighted/hovering
  - black drop shadow radius 6 y4 + accent glow radius 6
  - slight 1.04 scale + 1px upward lift + 0.12s ease animation; zIndex 9
  - still in-place enough not to overlap neighbour area drastically; whole row keeps original layout/window width.
- Applies to FirestoneDeckCardRow used by all deck details and deckbuilder selected rows.
- Screenshots 95 (DeckDetail hover after 3D), 96 (Deckbuilder hover after 3D), 97/98.
