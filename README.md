# Firestone for macOS

v0.10.38 [expands Battlegrounds stream learning](docs/releases/v0.10.38.md) to 13 streamers and a separate tournament channel. Search rooms by name, platform or number and review the source of a local sample batch.

v0.10.37 [shows wins, losses and ties in replay lists](docs/releases/v0.10.37.md), including the weekly Constructed sidebar. Arena replays now open individual games with portraits for both classes.

v0.10.36 [closes both deck trackers and counters between matches](docs/releases/v0.10.36.md), displays player IDs earlier, recognizes Standard decks queued in Wild and corrects the Argus portal counter.

v0.10.35 [fixes Huya’s browser upgrade redirect](docs/releases/v0.10.35.md) in the stream learning window and adds an option to open the selected room in your browser.

v0.10.34 [screens one local batch at a time](docs/releases/v0.10.34.md) and adds freeze and unfreeze suggestions. Review uncertain groups separately and confirm actions before export.

v0.10.33 [adds play and tavern upgrade suggestions](docs/releases/v0.10.33.md) to local Battlegrounds review. A fifth frame helps rule out temporary changes such as dragging a minion back to its original position.

v0.10.32 [adds on-demand action suggestions](docs/releases/v0.10.32.md) during local Battlegrounds sample review. Compare gold and board changes, then verify the action before export.

v0.10.31 [adds Arena draft practice](docs/releases/v0.10.31.md) with [deck-aware recommendations and local preference training](docs/ai-arena.md).

v0.10.30 [adds a local sample library](docs/releases/v0.10.30.md) with per-build action counts, game grouping and image checks before export.

v0.10.29 [adds local three-frame review](docs/releases/v0.10.29.md) and build-specific JSONL export for the Battlegrounds video trainer.

v0.10.28 [adds a manual stream learning window](docs/releases/v0.10.28.md) under AI Training → Battlegrounds. Opening the window alone does not load a stream or save frames.

v0.10.27 [isolates Constructed and Arena trackers between games](docs/releases/v0.10.27.md) and retires the previous deck view during loading.

v0.10.26 [adds local AI practice](docs/releases/v0.10.26.md) for Constructed, Arena and Battlegrounds, with [optional offline replay and background validation](docs/ai-tavern.md). The overlay does not play the game or display live AI advice.

v0.10.25 [restores the compact Battlegrounds reconnect menu](docs/releases/v0.10.25.md). One click disconnects immediately without a confirmation or cooldown. Optional automation can wait for the opponent’s board. Both modes also disconnect Battle.net and may require restarting Hearthstone during or after a match.

v0.10.24 [adds a standalone manual disconnect button for Battlegrounds](docs/releases/v0.10.24.md). It closes all of Hearthstone’s current connections, including Battle.net. You may need to restart Hearthstone after the match.

v0.10.23 [removes active Battlegrounds reconnect controls and the HS Reconnect integration](docs/releases/v0.10.23.md). Firestone continues tracking matches when Hearthstone reconnects on its own.

v0.10.22 [routes Battlegrounds reconnect through the optional, separately installed HS Reconnect app and tracks return to the lobby](docs/releases/v0.10.22.md). The previous process-wide reset has been removed.

v0.10.21 [fixes Battlegrounds move counting and restores the portrait of Aranna Unleashed](docs/releases/v0.10.21.md).

v0.10.20 [matches decks against the local Hearthstone collection automatically and fixes cropped Battlegrounds replay portraits](docs/releases/v0.10.20.md).

v0.10.19 [adds Hearthstone-Decks recommendations, class filters and local collection matching, and fixes Alleycat artwork](docs/releases/v0.10.19.md).

v0.10.18 [expands deck imports and adds a manual submission check](docs/releases/v0.10.18.md). See the [partner access checklist](docs/partner-access.md) for tested endpoints and outstanding permissions.

v0.10.17 [adds on-demand public article feeds, deck import and sharing, and local JSON exports](docs/releases/v0.10.17.md). Third-party accounts remain disconnected.

v0.10.16 [selects authorized statistics by game mode with local fallback](docs/releases/v0.10.16.md). Automatic mode now checks the available Firestone display feeds on demand. Selecting a source never enables uploads.

v0.10.15 [reduces idle deck selection scans and avoids redrawing all trackers on each board click](docs/releases/v0.10.15.md).

v0.10.14 [tracks shuffled cards and repeated deathrattles, separates attack markers from the deck, and improves Chinese Arena recognition](docs/releases/v0.10.14.md).

v0.10.13 [restores duplicate Arena picks on re-entry, updates the ready screen, and speeds up Chinese card recognition](docs/releases/v0.10.13.md).

v0.10.12 [keeps Arena draft panels in place and recovers picks made after a missed legendary team confirmation](docs/releases/v0.10.12.md).

v0.10.11 [separates legendary team previews from confirmed Arena picks and aligns companion card metrics](docs/releases/v0.10.11.md).

v0.10.10 [shows class crests on both Arena trackers, matches the season recap to the Arena palette, and fixes deck counts after transformations](docs/releases/v0.10.10.md).

v0.10.9 [prefers Chinese official card images, fills circular counter portraits and stabilizes the mulligan header](docs/releases/v0.10.9.md).

v0.10.8 [marks kept cards, redraws and the Coin, and brings the Arena counter layout to Constructed in navy](docs/releases/v0.10.8.md).

v0.10.7 [adds counter tooltips to Arena and Constructed, fixes Arena mulligan flicker and preserves attack marker positions](docs/releases/v0.10.7.md).

v0.10.6 [updates Arena overlays and redraft recovery, checks impact calculations across three modes, and improves Battlegrounds rating capture](docs/releases/v0.10.6.md).

v0.10.5 [aligns Arena battle trackers with the compact Constructed layout and supports correcting missed run results](docs/releases/v0.10.5.md).

v0.10.4 [verifies Battlegrounds cards, localizes 20 compositions, reduces live simulation overhead, aligns fullscreen indicators, restores opponent zones and the Arena season recap, and verifies Arena decks](docs/releases/v0.10.4.md).

v0.10.3 updates [Arena draft, redraft and starting-hand overlays](docs/releases/v0.10.3.md) and retains the Chinese season recap.

v0.10.2 keeps the [Chinese Arena season recap](docs/releases/v0.10.2.md) visible during hero selection and localizes the draft overlay.

v0.10.1 adds [opt-in Firestone aggregate display and source labels](docs/releases/v0.10.1.md). Community and local data were the default in that version. Upstream aggregates are never added to community or AI datasets.

v0.10.0 adds [personal accounts, opt-in backups, missing-record restore and developer community reports](docs/136-ACCOUNTS.md). Save the login code in a password manager. Email recovery is unavailable.

v0.9.42 updates the [Chinese secret helper](docs/135-SECRET-HELPER.md) with separate Standard, Wild and Arena pools, public spell school clues and independent tracking for each secret.

v0.9.41 shows all constructed replays from the past seven days in a scrollable sidebar, grouped by local date with start times and a total count. Earlier matches remain available in Replays.

v0.9.40 keeps Chinese counter names visible in compact and expanded overlays. Both sides share the same row height and scroll position. The panel grows down to four rows before scrolling. Dormant characters no longer add to board attack until they awaken.

v0.9.39 adds [source permissions, deck evidence and collection artwork](docs/134-DATA-SOURCES.md). Firestone statistics requests are disabled pending permission.

v0.9.38 adds [shared client and overlay statistics, optional community contributions and sample-aware recommendations](docs/133-INDEPENDENT-STATS.md). Personal reports stay local. Contributions are off by default.

v0.9.37 corrects [Arena counter labels, samples and class isolation](docs/131-ARENA-COUNTS.md).

v0.9.36 improves [constructed meta filters, Battlegrounds rating history and Arena interactions](docs/129-UI-INTERACTIONS.md). See the [settings audit](docs/130-SETTINGS-AUDIT.md) for remaining gaps.

v0.9.35 adds [live Battlegrounds hero rankings, hero profiles, synchronized hero offers and combat updates](docs/128-HERO-FEEDS.md).

v0.9.34 fixes [portrait masking and health, Battlegrounds pool hover and card loading](docs/125-HERO-PORTRAITS.md). It also improves combat simulation and reconnect status reporting.

v0.9.33 adds [collection galleries, pack history, and Battlegrounds buddy and trinket filters](docs/124-COLLECTION-GALLERY.md). The Settings button is tested across all 13 sections.

v0.9.32 restores [toolbar clicks and Settings, adds Arena class and deck data, Battlegrounds community views, and collection summaries](docs/123-CLIENT-AND-OVERLAY.md).

v0.9.31 improves [Constructed tracker scrolling, hover and zhCN card relationships](docs/122-TRACKER-AND-ZHCN.md). Board markers retain play order.

v0.9.30 adds [movable attack counters, anchored board markers and live tracker controls](docs/121-TRACKER-HEIGHT-AND-ATTACK.md). The compact tracker fits changing zones, including Other and visible Discover options.

v0.9.29 keeps the [compact opening overlay throughout Constructed play](docs/120-CONSTRUCTED-HUD.md), including its clock, counters and attack markers. After installing a local build, run `scripts/verify-installed.sh` to check the running executable.

v0.9.28 keeps the [compact Constructed trackers and final Battlegrounds forecast](docs/119-FINAL-ODDS-AND-TRACKER.md) visible through the appropriate phase transitions.

v0.9.27 fixes [Battlegrounds action counts and APM](docs/118-BG-ACTIONS.md) for tavern upgrades, purchases, sales, refreshes, freezes and repositioning.

v0.9.26 separates [Battlegrounds counters, tribes and the card pool](docs/117-BG-WIDGETS.md) and preloads official zhCN card faces without a temporary preview.

v0.9.25 adds a [draggable Battlegrounds pool and hover previews](docs/116-BG-POOL.md). Drag the title bar to move it and double-click to reset. Normal cards and spells no longer depend on the golden preview option.

v0.9.24 uses the same gold portrait frame and health gem for empty and occupied Battlegrounds simulator slots, including teammates. If skin art is unavailable, the portrait uses the base hero artwork when available.

v0.9.23 adds the [Battlegrounds simulator and interactive post-match charts](docs/115-BG-REPORT-AND-SIMULATOR.md), improves deck name contrast and blocks repeated disconnect attempts after login failure. The simulator uses the separately installed combat engine.

v0.9.22 fixes [long filter menus and card origins](docs/114-MENUS-AND-RUNES.md) and shows rune requirements for the selected deck. The [settings report](docs/111-SETTINGS-COVERAGE.md) tracks 369 connected controls, 6 notes and 78 save-only options.

v0.9.21 wires 25 more [settings](docs/111-SETTINGS-COVERAGE.md), expands replay filters and corrects board order indicators. See the [ten-page UI review batches and test scope](docs/113-UI-BATCHES.md).

v0.9.20 fixes [Battlegrounds Tavern spell counts](docs/112-TAVERN-SPELLS.md) in the overlay and combat simulator, including resumed games. The optional regression script checks the deathrattle of Ucha the Mighty with the installed combat engine.

v0.9.19 aligns [rank badges, replay controls and match counters](docs/110-UI-COUNTERS.md) across the client and overlays. The [settings report](docs/111-SETTINGS-COVERAGE.md) lists 341 wired controls, 6 notes and 106 save-only options.

v0.9.18 updates [Constructed and Battlegrounds overlays, reconnect handling, match results and mode data](docs/109-MODE-AUDIT.md). Automatic reconnect is off by default and can interrupt the game connection. This release also adds [inline keyboard shortcuts, widget controls and recent Constructed replays](docs/108-SETTINGS-REPLAYS.md). The settings catalog identifies 258 preferences that are saved for compatibility only.

v0.9.17 adds a [separate settings window](docs/107-SETTINGS.md), search, unread filters, shortcut editing, preference backups, Cloudflare controls and live overlay settings. Preferences marked **仅保存** are stored for compatibility and have no runtime effect yet.

v0.9.16 adds [private Cloudflare match history](docs/106-CLOUDFLARE.md) for Battlegrounds, Constructed and Arena. Open **Cloudflare → 云端战绩** to sync records, read them on demand, replay a Battlegrounds match or export JSON. No server credentials ship with the app.

v0.9.7 restores the [expanded Battlegrounds hero selection panel](docs/97-BG-HERO-OVERLAY.md). Minimize it to see three recommendations under each hero. The panel and desktop client share local game history, cached Firestone statistics and configurable aggregate feeds.

v0.9.6 fixes [missing Battlegrounds concessions, delayed placements and recovery after restarting the game](docs/96-BG-CONCESSIONS.md).

v0.9.5 adds [Battlegrounds hero recommendations, zhCN card data, rating history, lethal odds and reconnect checks](docs/95-BG-RATING-0.9.5.md).

v0.7.12 adds [movable overlays, a shared mulligan guide, local database updates and Battlegrounds combat simulation and reconnect controls](docs/92-OVERLAYS-0.7.12.md).

v0.3.67 updates [Battlegrounds tribe icons and placement impact rings](docs/86-BATTLEGROUNDS.md#v0367).

v0.3.66 adds [Battlegrounds tracking, local match history, overlay controls and optional simulation engine](docs/86-BATTLEGROUNDS.md). This is a partial implementation.

v0.7.3 includes [Arena hero selection, stable draft overlays, season recap and local score data](docs/85-ARENA-LIVE.md).

v0.3.3 connects the Constructed tracker, deck details, match history, statistics and rank chart through a local SQLite database. See the [usage, data model and checks](docs/82-CONSTRUCTED-LOCAL.md). Other sections still include prototype content.

See the [v0.3.x iteration log](docs/84-ITERATION-LOG.md) for the change-by-change history (v0.3.0 → v0.3.67).

Build with `./build-app.sh` and open `dist/Firestone.app`. The live tracker reads Hearthstone logs. Lobby recognition also needs Screen Recording permission for the game window.

## Earlier prototype notes

Plan changed on 2026-12-20: stop extending the HDTracker functional rebuild; build a **Firestone UI/UX interaction prototype from scratch**.

Current phase: UI audit. See:

- [Full UI audit](docs/01-UI-AUDIT.md)
- [149-item image index](docs/02-IMAGE-INDEX.csv)
- [22-module overview](docs/reference/module-overview.png)

Status: UI-only v0.1 app runs. Build with `./build-app.sh` and open `dist/Firestone.app` (display name **Firestone**). Old HDTracker repo remains clean at 0.6.35.

Source assets: user-supplied Firestone UI gallery/spec and a local Firestone frontend source snapshot. No LICENSE found for the source snapshot; do not publish copied original SVG/brand assets until authorization is established.


## v0.2 slice

Constructed My Decks + Deck Detail now uses `ConstructedBackend` (local mock service with filters/search/loading/empty state). Self-test: `swift run FirestoneUIPrototype --backend-self-test`. See `docs/06-CONSTRUCTED-UI-BACKEND.md`.

## Maintainer releases

Regular builds and installs stay local. On the release Mac, set the repository-local Git option `firestone.publishAfterInstall` to true and optionally set `firestone.releaseDirectory` to an existing folder for the ZIP and checksum. Review and commit the version, source changes and release notes before running `./install-app.sh` between matches. The opt-in path runs release checks, replaces the installed copy, verifies the running app and publishes the signed build on GitHub. It uses the existing Git and GitHub CLI logins. Store optional version notes in `docs/releases/vX.Y.Z.md`.

After a network interruption, retry `scripts/publish-installed.sh` with the same verified installation and commit. The script checks the remote branch, tag and downloaded files. It never replaces published assets. Disable automatic publishing with `git config --local firestone.publishAfterInstall false`.
