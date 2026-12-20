# Tavern Brawl Meta: actual class icons + corrected class mapping from reference 079

User: “meta页配上图标，和图中一样”.
Reference 079 (1456x1152) shows 11 circular class icons sorted by winrate. Our previous view used generic SF Symbols, and backend heroClass order had been guessed (58.6 was Death Knight).

Icon matching against Resources/ClassIcons and numbered crops of 079 gave exact order:
1 58.6/8517 Priest
2 56.9/1411 Paladin
3 55.1/1688 Warrior
4 51.0/959 Shaman
5 50.5/3222 Death Knight
6 49.4/4070 Druid
7 49.4/1317 Hunter
8 48.1/1835 Warlock
9 47.7/4521 Mage
10 45.0/2192 Rogue
11 41.9/1268 Demon Hunter

- Corrected MockTavernBrawlData entry ids/heroClass to this order (ids now correspond to class).
- TavernBrawlViews.card now shows `ClassCrestStore.image(entry.heroClass)` at 96×96 in the tile (SF symbol only fallback), matching reference circular class icon art.
- Added selftest: Tavern Brawl first entry heroClass == Priest.
- Screenshot 116.
