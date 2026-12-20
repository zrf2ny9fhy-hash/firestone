# Collection · Portraits + Packs (105 / 098 / 100)

- CollectionExtrasBackend extension: 3 portrait groups (Death Knight 18, Demon Hunter 33, Druid 20 = 71 items), 146/379 progress; packGroups = Main 30 / Special 21 / Other 1, counts 3855/136/180, All-time packs (4171), Only show main packs toggle; pityPack; `--collection-pity` launch hook.
- CollectionPortraitsView: All + Constructed filters, 146/379 progress, 14-column arch tiles with class names.
- CollectionPacksView: 10-column pack tiles, per-tile count, group headers, split Main/Special/Other. Click opens pity-timer popover. Popover text from 100: "You received 172 Forged in the Barrens packs since you started playing Hearthstone", Next guaranteed, purple In 7 packs, gold In 35 packs, Reset timers, Close.
- Fixed click target: `--collection-pity` now selects p10 Forged in the Barrens (not p11 Darkmoon Faire) and shows 172.
- Self-test: 71 portraits, 52 packs, main 30, mainOnly → 1 group; PASS. Screenshots 64/65/66.
- Limitation: portrait art = gradient arch tiles, pack art = gradient symbols, counts/names/summaries from screenshots are mock.
