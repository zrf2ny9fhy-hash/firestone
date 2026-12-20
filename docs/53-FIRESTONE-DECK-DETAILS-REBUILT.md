# Round 30: rebuild My Decks deck details as full Firestone Deck Details page

User gave Firestone screenshot (2170x1188) and said this page + similar pages must be same / redo. Previous page was simplified. Rebuilt `DeckDetailView`:
- header `< Rainbow Mage`, All time / All ranks filter menus + help icon
- 3 stat boxes: Total time played 1 hours 50 min / Turns to win 8.1 / Turns to lose 7.5
- Opponent class breakdown: donut + two-column legend using sample values totaling 14 games
- matchup table: 11 class crest rows; Total matches / Win% / Win% Play / Win% Coin; totals row 14 / 57% / 57% / 57% (from reference screenshot transcription)
- deck list: Copy deck code button, all 18 Rainbow Mage rows, independent ScrollView at 480px + custom magenta scroll lane
- right: Overall stats card (hero portrait, Rainbow Mage, Watch replays, Best against 3 crests, crown 57.1% winrate, star 14 games, mana curve 0,8,5,4,5,4,2,2) + Last 14 replays; header has Use class icons toggle; replay rows have win/loss colored edge, turn, hero vs opponent icons, opponent name, coin, play control; independent 228px ScrollView + magenta scroll lane
- bottom: Show as % toggle, Reset stats, Delete deck (mock actions via store.flash)
- reads HeroPortraitStore / ClassCrestStore for icons; reference deck art lookup via FirestoneDeckArt.
Verification: screenshot 93-en-deck-detail-rebuilt.png (no scroll overlap). Build+selftest pass.
