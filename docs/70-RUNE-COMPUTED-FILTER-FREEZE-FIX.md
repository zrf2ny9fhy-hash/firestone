# “软件卡住” root cause: derived runes recomputed inside 6008-card filter loop

User: “还是卡住是因为文件太大了吗”.

Not file size: Resources 11MB, Firestone.app 23MB, RSS ~158MB. Process 3017 was **99.5% CPU**, STAT R, and `sample` showed 837/837 main-thread samples in:
```
ConstructedDeckbuilderView.body
 → filteredCards.getter
 → closure #1 in filteredCards (6008 cards)
 → runes.getter
 → selectedCards.getter (sort + Dictionary lookup + RefCard copies)
```
After changing runes to a computed property (Firestone auto-derived), every one of 6008 filter closure evaluations called `runes`, which recomputes `selectedCards` and sorts it each time → huge repeated work / endless SwiftUI layout invalidations. That's the freeze caused by the previous rune rewrite.

Fix (ConstructedDeckbuilderBackend.filteredCards):
```
let activeRunes = runes  // once per filter pass
...
let runeOK = heroClass != "Death Knight" || isCardCompatibleWithRunes(card, with: activeRunes)
```
Verified after rebuild (process 3975): CPU 0.0% (was 99.5), STAT S, window 323 `Firestone Firestone (145,64,1280,860)` visible, screenshot 111 shows FFB / pool 1,797, 13/30 unchanged. selftest PASS. No crash reports.
