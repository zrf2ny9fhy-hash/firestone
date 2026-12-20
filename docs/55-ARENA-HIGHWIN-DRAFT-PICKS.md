# Round 31: Arena high-win run detail — 3-column Draft picks matrix

Reference 070 (`Arena_App_window/070_7dbb6c91.png`): the old detail page lacked draft picks.
- Added `ArenaDraftPickChoice`, `ArenaDraftPickRow`, `ArenaDraftPickData.rows` (23 rows × 3 picks, chosen index). Data transcribed from reference 070: row1 10 The Galactic Projection Orb (chosen) / 4 Orion, Mansion Manager / 2 Astromancer Solarian; row2 5 Burrow Buster etc; row23 3 Arcspitter / 1 Peasant / 4 Burrowing Scorpid. All names resolved in raw cards except Arcspitter fallback.
- Restructured `ArenaHighWinsView.deckDetail`: FSPageScroll; left fixed 300px column with Copy code button + grouped 30-card deck list (FirestoneDeckCardRow, duplicates grouped so count 2 shows); right `Run overview` (score, hero portrait, View run/chevron) + `Draft picks` 23-row table.
- Draft pick cells: index; rank rarity color cost chip; chosen row bright (accent border + tint), other candidates dim (opacity 0.55 text / 0.32 cost); legendary names get Firestone star. Row height 25.
- selftest: 23 rows, each 3 picks, chosen in range, sample chosen indices.
- Screenshot 94. `--arena-high-win 2` hook launches run detail.
