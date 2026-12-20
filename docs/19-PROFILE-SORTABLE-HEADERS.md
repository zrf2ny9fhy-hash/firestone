# Profile Match stats · original sortable headers

User feedback: header must match original screenshot 109 (Name ⇅ / Winrate ⇅ / Total matches ⇅ / Wins ⇅ / Losses ⇅).

- Re-cut screenshot 109 via REA evidence ev_32e86396b4767575700769dea46cf6a4b53776df93f52c1fe8ef14f6690f4b29 (sha256 78bdec85…).
- `FSSortHeader` now always shows symmetric up/down carets (same brightness, size 5, spacing 1) and supports custom fontSize; no longer makes one caret dim. Used by Arena Stats and Cards Impact.
- Profile Match stats table headers now all use FSSortHeader with Open Sans 15: Name / Winrate / Total matches / Wins / Losses.
- Sorting is real: default keeps the screenshot ordering; click a header sorts ascending by that column, second click descending. Verified via `--profile-sort winrate` (screenshot 33: Rogue 43.0% → Shaman 45.0% → Warrior 45.5% → … → Warlock 60.6%).
- Screens: `32-en-profile-sortable.png` (default) and `33-en-profile-winrate-sorted.png` (sorted).
- Craft hypothesis hyp_1 (revision 79) marked supported; REA evidence recorded in note.
