# Meta detail hover distance / click pin bugs — duplicate names & ids

User: “有些卡牌详情的位置离得很远，有的卡牌点击无法悬停”.

Root cause: Meta detail has duplicate entries inside one deck.
- Mug Shaman: Static Shock / Mountain Map / Thunderquake / Fire Breath / Shadow Sculpt / Muradin's Last Stand each appear twice (core vs added/removed). Every deck has ~6 such dup names.
- `MetaCardEntry.id` is also duplicated for these rows (e.g. both Static Shock entries: `standard0-TIME_218`).
- We used lowercase card name as `cardFrames` geometry key: later occurrence overwrote earlier → hover left core Static Shock looked up added-column frame → preview far away.
- `ForEach(cards)` relied on duplicate `id` → ambiguous SwiftUI identity → some buttons could use wrong state / click pin unreliable.

Fix:
- `ForEach(Array(cards.enumerated()), id: \.offset)` in cardColumn.
- Unique row stateKey = "\(title)#\(index)#\(card.name)"; geometry dict uses stateKey.
- Added `hoveredKey` / `pinnedKey` alongside `hoveredCard` / `pinnedCard`; onHover uses key to compare; Button pin/unpin uses pinnedKey; `highlighted` compares pinnedKey == stateKey.
- Preview uses key = pinnedKey ?? hoveredKey; screenshot hook fallback by unique name suffix only for `--meta-hover-card`.
- After outside click clears all four states.

Verified with duplicate Static Shock: screenshot 104 — preview appears next to the first (core) Static Shock row, vertically centered, not at the added column. App relaunched normally (no hook), selftest PASS.
