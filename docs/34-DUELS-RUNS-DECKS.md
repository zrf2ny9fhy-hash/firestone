# Duels · My runs / My decks / Deck detail

References 124, 125, 126.

- DuelsPersonalBackend: 7 runs in 4 date groups (Oct 29 2069 2-2 Warrior with 4 matches GeneralHavoc/Baba30130/Nolas/Zews; Oct26 1608 3-1 Druid +1200 2-1 Mage; Oct20 1200 0-1 Rogue; Oct17 three Paladin runs), 20 decks (2.0/3.0/0.0/1.0 wins Warrior/Warlock/Druid/Mage/Paladin/Death Knight/Hunter/Shaman/Demon Hunter/Rogue), 18 screenshot deck cards.
- Runs view: 4 filters, date groups, hex rating, W-L coloring, hero portrait, View deck, View run toggle; default expanded run2069 with 4 match rows, Watch button.
- Decks view: 5 filters (All Heroes/All modes/All ranks/Past 30 days/Last played), 5-column deck card grid with hero art, Number of runs, Avg. wins per run; click opens detail.
- DuelsDeckDetailView: back title, All modes/All ranks/Past30, Starter/Final radio, Copy code, 18-card list with cost chips/stars and right-side run 2069 2-2 + 4 matches.
- Shell wires duels/runs and duels/decks; new env object; self-test PASS (7 runs, 4 groups, Paladin 3, run2069 4 matches, 20 decks, Warrior 2, 18 cards).
- `--duels-deck d01` screenshot hook.
- Screenshots 51-en-duels-my-runs.png, 52-en-duels-my-decks.png, 53-en-duels-deck-detail.png.
- Limitation: all 20 deck titles are from screenshot but all use the same 18-card mock list; Duels hero arts are generic 11 class portraits, not the unique Duelist hero art.
