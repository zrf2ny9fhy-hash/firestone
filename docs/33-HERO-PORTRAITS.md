# 11-class hero portraits for My Decks

User: "这个部分与原app一样用角色的头像" and "其实一共11个职业".

- Downloaded Firestone/Zero-to-Heroes official card art for default heroes HERO_01..HERO_11 (256x256) and `hero_frame.png` (384x384 gold arch):
  warrior→HERO_01, shaman→HERO_02, rogue→HERO_03, paladin→HERO_04, hunter→HERO_05, druid→HERO_06, warlock→HERO_07, mage→HERO_08, priest→HERO_09, demon-hunter→HERO_10, death-knight→HERO_11.
- Saved as Resources/HeroPortraits/<class-id>.png and hero-frame.png. New HeroPortraitStore loads from bundle.
- DeckSummaryCard now uses hero portrait clipped to `UnevenRoundedRectangle` arch (top 45 / bottom 4) with the original hero_frame overlay, replacing SF Symbols/gradient circles for all 16 My Decks cards. Fallback remains for unknown names.
- Self-test still PASS. Screenshot 48-en-my-decks-portraits.png.
- Assets are reference-derived and local-only; not public redistribution.
