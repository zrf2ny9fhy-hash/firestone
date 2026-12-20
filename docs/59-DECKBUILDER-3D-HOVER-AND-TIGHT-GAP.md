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

## Follow-up: left-up 3D lift
User: “左侧可以超出一点，感觉上去应该是卡牌向左上移动”.
Hover now uses `.scaleEffect(1.05, anchor: .bottomTrailing)` plus `.offset(x: -4, y: -2)` (replacing uniform center scale + y-only lift). Because the anchor is bottom-trailing, the row grows toward top-left and visibly moves left/up with slight left overflow, matching the raised feel. Glow, metallic stroke, highlight/shadow gradient remain.

## Correction: overall centered scale + lift
User: “我搞错了应该是整体抬升放大”.
Removed the bottom-trailing anchor and x offset. Hover now uses centered `.scaleEffect(1.06)` plus `.offset(y: -2)` — the whole row enlarges around its center and lifts upward, keeping the metallic stroke, highlight/shadow gradient, drop shadow and accent glow.
