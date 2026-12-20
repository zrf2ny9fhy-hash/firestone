# Round 30: Firestone deck-card row matched from source CSS (all deck detail lists)

User: “仔细看好好改，你懂什么叫照搬吗” with zoomed quantity screenshot; then “要做的一模一样”.
Source: `deck-list-static` renders each row as `deck-card` (`side='single'`), `deck-card.component.scss` + `card-tile-background.scss`:
- row height 26px; hover scale(1.1), z-index 9
- `.mana-cost` width 30, height 100%, background #303352, Sumana bold 16 #9fb6d7
- `.number-of-copies` / `.legendary-symbol`: 23x23, background #131010, 1px #9fb6d7 outer border + 1px #9fb6d7 inner border; number font 15 #9fb6d7; star is 13x12 path of `card_legendary.svg` fill #FFB948
- `.card-info` background #101530; blurred tile gradient fill + crisp tile at right (mask fade 15%→40%) + rgba(0,0,0,0.2) overlay
- `.card-name`: padding-left 10, Open Sans 13 #ffe3ba with dark 1px outline; quantity only if >=2; legendary star only if legendary
Implemented shared `FirestoneDeckCardRow` + `FirestoneLegendaryStar` path + `FirestoneDeckBadge` (double border) in FirestoneDeckCardRow.swift. Used by:
- Constructed DeckDetailView deck list (screenshot page)
- Arena high-wins run detail (duplicates grouped: Shooting Star/Wildfire/Shimmering Tempest count 2)
- Duels My decks detail (deckCards)
- Duels high-wins detail (cards)
- Constructed meta deck detail columns (replaced old 32px tile)
- Constructed deckbuilder selected rows (reuses same row with height 36; highlight while hovered)
Names resolving to real art via ReferenceLibraryBackend; aliases: Rokara, the Valorous→AV_202, Fiddlfire Imp→JAM_032, The Galactic Projection→TOY_378; Drone Deconstruction/Arcspitter have no raw card → row falls back to flat #101530 background with name.
Deckbuilder selected list now uses Firestone quantity convention: legendary star, no number for single copies, double bordered '2' for duplicates.
Selftest PASS, build-app+codesign. Screenshot 93.
