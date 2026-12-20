# Arena · Card Stats slice

Reference `Arena_App_window/068_49d7ba99.png`.

- `ArenaCardStatsBackend`: 20 card rows from the screenshot (Drilly the Kid → Contraband Stash), fields cost, totalDrawn, drawnWR, pickDelta, totalOffered, pickRate, pickRate6Plus, playerClass, cardClass, cardType. Filters: time, class, card class, card type, search; 8 sortable columns with deterministic equal-value tie-break by name; totals line with Total cards drafted 940,833.
- Default sort is drawnWR descending matching reference order (68.2% Drilly first; Doctor before Pop'gar at 63.1; Frostwyrm before Sludge at 61.7).
- `ArenaCardStatsView`: 4 FSFilterMenus + Search card text field, last updated line, 7 sortable column headers via FSSortHeader, colored cost chips, stat row table.
- Shell wires `arena/card-stats`; env object; self-test added (20 rows, default first Drilly, Rheastrasza search=1, pickRate6Plus sort) → PASS.
- Screenshot `36-en-arena-card-stats.png`.
- Remaining Arena: High-win runs.
