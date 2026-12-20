# Deckbuilder showed duplicate cards — Wild reprints deduped

User showed two identical Abusive Sergeant cards in the deckbuilder grid.

Cause: reference_library 6008 Wild rows contain **362 duplicate names** across printings (e.g. Abusive Sergeant = CS2_188 Legacy + CORE_CS2_188 Core; Standard 1420 has none). `filteredCards` returned every printing and SwiftUI ForEach used `RefCard.id` (distinct) → same card shown twice (also could add 2 of each printing).

Fix: after filtering, sort by cost/name then `isStandard` → Core → id, then keep first per `name.lowercased()` (`seenNames.insert(...).inserted`). One entry per card name, prefers Standard/Core printing.

Counts now (deduped):
- Wild DK+Neutral FFB: 1797 → 1694
- Wild Mage+Neutral: 2107 → 1987
- Standard DK FFB 404 and Standard Mage 432 unchanged
- Empty-rune DK Wild 1885 → 1776
Selftest updated + added: searching Abusive Sergeant returns exactly 1 and it is the standard/Core entry.
`--deckbuilder-query` screenshot hook added.
Verified screenshot 112: `Card pool 1 of 6,008`, only one Abusive Sergeant. CPU returned to idle.
