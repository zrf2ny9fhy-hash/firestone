# DK rune validation corrected to Firestone's derived-rune algorithm

User: “符文系统判断有问题，仔细研究炉石传说死亡骑士符文判定” + “让rea帮你想想”.

## Evidence (REA source)
`Firestone-REA-analysis/source/firestone/libs/legacy/feature-shell/src/lib/js/components/decktracker/main/deckbuilder/constructed-deckbuilder-cards.component.ts`
```
private isCardCompatibleWithRunes(card, dkRunes) {
  if (!card.additionalCosts) return true;
  const freeRunes = 3 - dkRunes.length;
  const runesMissing = Object.entries(card.additionalCosts)
    .map(([key, qty]) => Math.max(0, qty - dkRunes.filter(r => r.type === DkruneTypes[key]).length))
    .reduce((a,b)=>a+b, 0);
  return runesMissing <= freeRunes;
}
```
`.../overlay/dk-runes.component.ts` derives runes from the deck:
- for each card get `additionalCosts` entries
- group by rune type, take **max quantity per type**
- expand each type max times to a list; pad missing slots to 3 with `emptyrune.png`.

Official Death Knight Deep Dive: “your Rune selections will automatically update as you add cards to your deck” (https://news.blizzard.com/en-us/article/23852696/death-knight-deep-dive).

## Old (wrong) implementation
- `@Published runes = ["Frost","Frost","Blood"]` was a fixed manual selection; `cycleRune(at:)` cycled slots and blocked if any selected card “required” the old rune.
- Adding a card never changed runes. That's not how the deckbuilder works → user clicked rune and got “Run e change blocked…” / saw wrong legality.

## New implementation
- Removed `runes` stored state, `runeMessage`, `cycleRune`, runeCompatible.
- `runes` is now computed from `selectedCards`: per type max of card.runeCosts (order Frost → Blood → Unholy).
- `displayRunes` pads to 3 with "" → UI shows official empty rune icon (runeSlot is a static image; no click-to-cycle).
- `isCardCompatibleWithRunes` exactly Firestone formula: `freeRunes = 3 - runes.count`, `runesMissing <= freeRunes`.
- `filteredCards` and `add` use this predicate. Adding/removing cards auto-updates runes; no illegal deck possible.
- e.g. after clear (0 runes) add Horn of Winter (2F) → runes FF; add Arcanite Ripper (1B) → FFB; FFB filters out/hides Plague Strike (1U); after removing Arcanite, adding Plague Strike → FFU.
- selftest updated for all these transitions + empty-rune DK wild pool 1885; initial FFB still availableCount 1797 / Standard 404.
- Screenshot 110 = deckbuilder after fix: 2 Frost + 1 Blood, pool 1,797 of 6,008, 13/30.

## Freeze report
At 17:34:07 process 11245 ended normally (AppKit applicationShouldTerminate:YES), no DiagnosticReports entry; after rebuild process 3017 is 0% CPU, network loaded successfully. After build the window was behind other apps; brought to front with `open dist/Firestone.app`, window 284 at (145,64,1280,860) confirmed and screenshot 110 taken. Conclusion: no crash/hang trace; app simply was not left running/frontmost after the rebuild. Should still monitor if it reoccurs.
