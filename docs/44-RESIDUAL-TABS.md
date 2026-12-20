# Remaining placeholder tabs replaced

Meta Archetypes locked page (reference 139), BG Records Broken, BG Leaderboards, Communities My/Manage, Duels Premium deprecated page, Account login, Live overview.

- PageTab now has `locked` flag; TopTabs draws a gold lock before Meta Archetypes. `ConstructedMetaArchetypesLockedView` is a real locked page (lock badge, Premium copy, Upgrade now, Unlock Premium Features side card).
- ConstructedMetaDecks locked screen reference 139 says “Unlock Premium Features / Upgrade now / and remove all ads”.
- BG Records Broken: 6 record cards (sample values marked as mock; no gallery screenshot exists).
- BG Leaderboards: Americas/Europe/Asia selector, 12-row mock leaderboard; no gallery screenshot exists.
- Communities: My Communities empty state + Manage Communities empty state (mock actions), no gallery screenshot.
- Premium Duels: deprecated page message and link copy; no gallery screenshot for this tab.
- Account: reachable now (`PrototypeStore.select` no longer intercepts `.login`), Sign in form + remember me + mock actions.
- Live: radio icon, “No live game detected”, Start live tracking mock action.
- ShellView routes all eight; ModulePlaceholderView fallback removed. Route audit: 53 declared tabs; only profile's match-stats/xp-graph (ProfileView handles) and general (SettingsMockView) are not via activeTabID == in ShellView.
- Screenshots 71..78.
- Limitation: records/leaderboard/community values clearly labelled mock; no-gallery-screenshot tabs have honest empty states and “No gallery screenshot exists” copy.
