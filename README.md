# Firestone UI-only Prototype

Plan changed on 2026-12-20: stop extending the HDTracker functional rebuild; build a **Firestone UI/UX interaction prototype from scratch**.

Current phase: UI audit. See:

- [Full UI audit](docs/01-UI-AUDIT.md)
- [149-item image index](docs/02-IMAGE-INDEX.csv)
- [22-module overview](docs/reference/module-overview.png)

Status: UI-only v0.1 app runs. Build with `./build-app.sh` and open `dist/Firestone.app` (display name **Firestone**). Old HDTracker repo remains clean at 0.6.35.

Source assets: user-supplied Firestone UI gallery/spec and a local Firestone frontend source snapshot. No LICENSE found for the source snapshot; do not publish copied original SVG/brand assets until authorization is established.


## v0.2 slice

Constructed My Decks + Deck Detail now uses `ConstructedBackend` (local mock service with filters/search/loading/empty state). Self-test: `swift run FirestoneUIPrototype --backend-self-test`. See `docs/06-CONSTRUCTED-UI-BACKEND.md`.
