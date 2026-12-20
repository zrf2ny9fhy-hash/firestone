# Battlegrounds · Perfect Games vertical slice

Reference `Battlegrounds_App_window/042_87016cda.png`.

- `BattlegroundsPerfectGamesBackend`: 9 mock perfect games (rating 5348..7966, hero, duration, 7-entry lineup, tribes), filters All heroes / All ranks / All anomalies / All tribes, dateGroups, loading state.
- `BattlegroundsPerfectGamesViews`: 4 menu filters, Jun 14 2023 date group, row with rating, hero circle, "Perfect!", 7 colored lineup circles, duration, Stats and Watch buttons. Buttons call PrototypeStore.flash (UI-only mock message).
- Wired `battlegrounds/perfect-games`; env object; self-test covers 9 games, 1 date group, Shudderwock filter → PASS.
- Screenshot `29-en-bg-perfect-games.png`.
- Remaining BG tabs: Trinkets, Records Broken, Leaderboards, Simulator.
