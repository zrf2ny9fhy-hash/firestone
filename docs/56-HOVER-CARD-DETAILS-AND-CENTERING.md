# Round 31: deck detail hover highlight / near-row card detail, centered against hovered card

User: “仔细看凸显效果没有做好，也不能查看卡牌详情” then showed deckbuilder screenshot requiring detail near deck list and exactly split above/below the hovered row.
- `FirestoneDeckCardRow` now has an `onHoverChange` callback; on hover it draws an accent outline + accent glow + `scaleEffect(1.1)` (Firestone CSS transform). The fixed border `highlighted` (deckbuilder selected) is kept.
- `DeckDetailView`: ForEach card rows pass hover closures; tracking `hoveredCard: RefCard?`; hover shows a 260pt 512x HearthstoneCardRender preview to the left of the deck list (offset -292) with name; click sets `detailCard` and opens MetaCardDetailSheet. Added `.sheet(item:)`.
- Deckbuilder `leftHoverPreviewTop`: previously clamped `max(0, min(center - h/2, 300))`, which pushed early rows off-center (Runeforging). Replaced with exact `center = 40 + index*38 + 18; top = center - (300*776/512+22)/2` with no clamp. This centers the detail image vertically on the hovered card row. DeckDetail preview similarly `center - (260*776/512)/2` (top of image).
- `--hover-deck-card <name>` screenshot hook both views; pinnedHoverName state prevents onHover(false) emitted on launch from clearing the forced hover. (CUA mouseMove returns HOVER_UNAVAILABLE with systemInput false.)
- Verified: screenshot 95 (DeckDetail Cold Case preview, accent border, cost chip rarity colors), screenshot 96 (Deckbuilder Runeforging hover; preview centered on the hovered row). OCR centered boxes match row center within small tolerance.
