# Switch back to English + Constructed Deckbuilder

User asked “还是先做回英文版吧” after Chinese-first localization. We kept all features and reverted visible UI strings/filter values to English.

- Restored English base files from f88fa9d for Models/Constructed/ConstructedViews/Meta.
- Stats, Ranking and Deckbuilder were translated back to English manually (they were introduced after that snapshot).
- Restored app commands: Navigate / Back. Login toast English. Self-test filter values English and PASS.
- No Chinese literals remain in Swift UI files (checked via grep).
- Old Chinese screenshots/docs remain as history only (`12-…`–`19-…`); not current UI.
- Used `git status`: current localization reverse + deckbuilder uncommitted.

## Constructed Deckbuilder slice (screenshot 028)

- New `ConstructedDeckbuilderBackend.swift`: 19-card mock pool, initial 13/30 selection from screenshot, 2-copy max (1 for legendary), query filter, add/remove/clear/save, `savedMessage`.
- New `ConstructedDeckbuilderViews.swift`: Build your Deck, Death Knight + runes, Unnamed deck field, Search card..., Selected cards count, selected-list with minus buttons, Save deck / Clear, 5-column card pool with cost/name/text/type and Selected x/y states, click or context menu add/remove; 30-card limit.
- Wired `constructed/deckbuilder` branch; environment object added.
- Self-test: initial=13, add/remove ok, search(Bone)=1, clear=0 → PASS.
- Screenshot: `21-en-deckbuilder.png`.
- Issue found: after adding a new environment object, stale SwiftUI state restoration from older app version skipped window creation once. Removing `~/Library/Saved Application State/com.firestone.ui-prototype.savedState` fixed it; latest app launches normally.
- Text fitting fix: long card names use lineLimit 1 + minimumScaleFactor(0.62).
