# Scroll indicators at window border

User feedback: vertical scrollbars should sit near the window border, not 24pt inside the page content.

- Added `FSPageScroll<Content>`: a page-level `ScrollView` with `.padding(.trailing, -24)` around the container and `.padding(.trailing, 24)` on its content. This extends only the right edge to the window border; content width/right margin and left alignment stay identical.
- Replaced 26 page-level ScrollViews (Achievements both tabs, Arena My Runs/My Stats/Tier List/Card Stats/High-win list+deck detail, BG Cards/Heroes list+detail/Perfect Games/Quests/Rating/Your stats, Constructed Decks/Meta list+detail/Ranking/Stats overview+matrix/Deckbuilder main card pool, Replays list, Tavern Brawl).
- Left untouched: nested widgets (FSFilterMenu options scroller, Replay timeline scroller, Deckbuilder selected-cards sidebar), TopTabs horizontal hidden indicator, and ShellView mock placeholder/settings/XPGraph which already pad inside their ScrollView.
- Converted MatchStatsView too (outer padding) to FSPageScroll, so profile table scrollbar reaches the border.
- Verified: screenshot 42-en-achievements-list.png shows indicator at window edge, content unchanged; after re-activation the top row is fully visible.
