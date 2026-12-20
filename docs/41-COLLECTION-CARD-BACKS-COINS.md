# Collection · Card Backs + Coins (104 / 106)

- CollectionExtrasBackend: cardBackOwned 138 / total 258, cardBackFilter (All/Owned/Missing/Seasonal → Missing returns 120); 20 `The Coin` items each cost 0 description "Gain 1 Mana Crystal this turn only."; coin progress 14/20.
- CollectionCardBacksView: All FSFilterMenu, right-top 138/258 + progress bar, 19-column card back wall; 138 deterministic gradient back tiles with crest circles; missing ones dim.
- CollectionCoinsView: All filter, 14/20 + progress bar, 6-column The Coin cards with cost 0 and exact description; click shows toast preview.
- Self-test 138/258, missing 120, coins 20, progress 14/20 → PASS. Shell routes collection/card-backs and collection/coins; new env CollectionExtrasBackend.
- Screenshots 62-en-collection-card-backs.png, 63-en-collection-coins.png.
- Limitation: card backs and coins use generated gradient art (not official card-back/coin art); filter options are mock state; coins share the same text.
