# Duels · Buckets + rail order fix

Reference 132 (buckets), 139/124 left rail.

- DuelsBucketsBackend: 8 modeled buckets × 8 cards = 64 rows with costs, names, percentages. Buckets: Festival of Legends, Core Rager, Murderous Bucket, Forged in the Barrens, United in Stormwind, Titans, March of the Lich King, Scholomance Academy. Search filters by card/bucket; class icon row selects class (Mage default; other classes intentionally empty since these 8 reference bucket lists are Mage buckets).
- Buckets view: Search card + 11 class icon row; 4-column bucket card grid with title and 8 rows (cost, name, star, %).
- User feedback: "这是原app图标，你做颠倒了" — compared 139/124 rail crops: original order is Constructed → Battlegrounds → Duels (crossed weapons) → Arena (hex key) → Tavern Brawl. Fixed `AppSection.rail` to swap `.duels` and `.arena` (separator indices unchanged).
- Self-test: 8 buckets / 64 cards / Brain Freeze search 1 / Warrior filter empty → PASS.
- Screenshot 57-en-duels-buckets.png.
- Limitation: bucket card art replaced by solid tinted row backgrounds (no card art images); class filter only Mage has data; bottom third row buckets from 132 are not authored.
