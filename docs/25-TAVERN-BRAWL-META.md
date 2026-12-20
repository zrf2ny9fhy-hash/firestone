# Tavern Brawl · Meta slice

Reference `Tavern_Brawl_App_window/079_693feb9f.png`.

- `TavernBrawlBackend.swift`: `Tavern Brawl, started on November 8`; 11 class cards with exact screenshot winrates/games: 58.6/8517, 56.9/1411, 55.1/1688, 51.0/959, 50.5/3222, 49.4/4070, 49.4/1317, 48.1/1835, 47.7/4521, 45.0/2192, 41.9/1268; total 31000 games (self-test).
- `TavernBrawlViews.swift`: 5-column grid, round class icon placeholder with SF symbol, winrate and games, `.help("Click to copy a high-winrate deck to your clipboard")`; click writes mock deck code to NSPasteboard and shows toast.
- Shell `tavern-brawl/meta`, env object, self-test (11 entries, top 58.6, games 31000, deck codes) PASS.
- Screenshot 43-en-tavern-brawl-meta.png.
- Limitation: original class portrait art replaced by SF symbols; copy produces a mock deck code (UI prototype).
