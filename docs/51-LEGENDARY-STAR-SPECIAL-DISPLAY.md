# Round 29: legendary cards show a five-point star instead of numeric count

User: “橙卡要做出五角星特殊显示而不用数字，和firestone一样”.
Firestone evidence: `constructed-meta-deck-summary.component.ts` and `constructed-meta-archetype.component.ts` show SVG `legendary_star` when `card.quantity === 1 && card.isLegendary`, while numeric quantity is only shown for quantity >=2.
Implemented:
- Deckbuilder selected row: rarity == Legendary → gold `star.fill` (SF Symbol 5-point) in place of `×1`.
- Card grid selected badge: Legendary → star badge instead of ×1. Non-legendary ×1/×2 unchanged.
- Meta deck detail card columns: legendary rows show only star; removed the previous `★ ×1` combination. Other cards still ×N.
- Verified screenshot 91 (Mug Shaman detail Added cards Tiny Pal = single star; other rows ×1/×2); deckbuilder paths compile + selftest.
- `star.fill` is used as the five-point star (same Firestone semantic, five-point gold star).
