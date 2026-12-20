# Collection · Cards (101 / 102 / 103)

- CollectionCardsBackend: 44 sets built from the 101 OCR count grid (two count lines per set, complete flags, Mini-Set flags), 10 Titans cards from 102 and Flint Firearm from 103. top filter All and set name search; set detail filters Any rarity / All classes / All (card type) / Search card; card detail with class/type/set/rarity/flavor/sounds.
- Three-level UI: 9-column set index tile with SF symbol + title + count pair + complete check; 5-column Titans card grid with cost, description, attack/health, owned xN; Flint Firearm detail card (3/3) and right field column plus clickable Play/Attack/Death sound rows (toast).
- Shell routes collection/cards. New env. Launch helpers `--collection-set titans`, `--collection-card flint` (clear saved state before using variants).
- Self-test: 44 sets, Badlands counts, mini flags, set search Titans, Titans=10 cards, Flint detail, complete flags → PASS.
- Screenshots 59-en-collection-cards.png, 60-en-collection-titans.png, 61-en-collection-flint.png.
- Limitation: set logos are SF symbols, card art is gradient tiles (no art crops); only Titans and Badlands card lists are authored; other sets show an explicit no-card-list state.
