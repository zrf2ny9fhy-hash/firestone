# 11-class hero portraits for My Decks

User: "这个部分与原app一样用角色的头像" and "其实一共11个职业".

- Downloaded Firestone/Zero-to-Heroes official card art for default heroes HERO_01..HERO_11 (256x256) and `hero_frame.png` (384x384 gold arch):
  warrior→HERO_01, shaman→HERO_02, rogue→HERO_03, paladin→HERO_04, hunter→HERO_05, druid→HERO_06, warlock→HERO_07, mage→HERO_08, priest→HERO_09, demon-hunter→HERO_10, death-knight→HERO_11.
- Saved as Resources/HeroPortraits/<class-id>.png and hero-frame.png. New HeroPortraitStore loads from bundle.
- DeckSummaryCard now uses hero portrait clipped to `UnevenRoundedRectangle` arch (top 45 / bottom 4) with the original hero_frame overlay, replacing SF Symbols/gradient circles for all 16 My Decks cards. Fallback remains for unknown names.
- Self-test still PASS. Screenshot 48-en-my-decks-portraits.png.
- Assets are reference-derived and local-only; not public redistribution.

## Follow-up: remove leftover square backdrop

User screenshot showed the portrait still had a purple square behind the arch: `UnevenRoundedRectangle` is not the same shape as `hero_frame.png`'s inner arch hole.
- Fixed by flood-filling the transparent central hole of `hero_frame.png` (384x384, bbox 78..306 × 67..329; 52,433 pixels), turning it into an alpha mask, compositing each HERO_01..11 art into that exact hole, then alpha-compositing the gold frame.
- 11 final PNGs in `Resources/HeroPortraits` are now pre-composited transparent arch portraits. `DeckSummaryCard` just displays Image(nsImage:) at 96pt (no second clip, no second frame).
- Rebuilt/signed, new screenshot 48-en-my-decks-portraits.png shows clean arched avatars with no square corners.


## Follow-up 2: shrink the skin like Firestone's CSS

User: "应该把外轮廓缩小放进框内，你刚才是直接截取了".
- Firestone `decktracker-deck-summary.component.scss`: `.skin { width:100% }`, `.frame { width:134%; top:-16%; left:-17% }`. So the skin is only 1/1.34 (74.6%) of the frame, not frame-masked at full size.
- Re-composited each of the 11 hero arts: resize to 287px on a 384 frame canvas, offset (49,46), apply the exact frame-hole alpha mask, compose hero_frame on top.
- This now shows head/hair/shoulders as in original 139 without the oversized crop. Screenshot 48 updated.
