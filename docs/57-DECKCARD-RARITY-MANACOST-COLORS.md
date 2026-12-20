# Round 31: Firestone rarity mana-cost配色 (“法术武器等不同配色”)

User: “没有和原图一样对法术武器等用不同的配色”.
Firestone `deck-card.component.scss` `.color-mana-cost` rules:
- common → #bfc1c4
- rare → #357ee3
- epic → #6d3e92
- legendary → #ae7014
- default/fallback #303352 with #9fb6d7 text
With colorManaCost enabled, chip number is #07081f. (Different colors seen on spells/weapons are from card rarity, not an explicit type rule in deck-card CSS.)
Added `firestoneManaCostBackground(_:)` / `firestoneManaCostForeground(_:)` and `rarity: String?` param on FirestoneDeckCardRow. Passed at all call sites:
- Constructed DeckDetail `card.rarity`
- ConstructedMeta detail `ref?.rarity`
- Arena high-wins deck list `refLib.card(named:)?.rarity`
- Duels deck details/High-wins `refLib.card(named:)?.rarity`
- Deckbuilder selected rows `card.rarity`
Draft picks cost chips also colored by rarity (chosen full, others opacity .32). This corrects docs54's statement that mana cost is always #303352 (base style) — the active `color-mana-cost` variant overrides it.
Screenshot 94/95/96 after change.
