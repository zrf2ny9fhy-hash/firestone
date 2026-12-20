# Duels · Deck builder (133)

- DuelsDeckbuilderBackend: 17 cards (15 visible screenshot cards + Dispose of Evidence and Battlefiend), max 15, initial selected IDs dc16/dc17 => `Ongoing (2 / 15)`; query search; showBuckets.
- DuelsDeckbuilderView: header Build your Deck + 3 hero icons + editable "Unnamed deck" + Show buckets toggle; left search, selected deck rows, Ongoing count; center 5-column card grid with cost, name, description, attack/health, selected accent border; click toggles add/remove with 15 cap; right bucket odds for Ashes of Outland, Core Rager, Murderous Bucket from screenshot.
- Self-test 17 cards, starts 2, Blur search 1, toggle add/remove cap checks PASS.
- Screenshot 58-en-duels-deck-builder.png.
- Limitation: card art is gradient card tiles (no official art crop), bucket odds only 3 buckets; text shortened for small card tiles.
