# Streams · Live streams slice

Reference `Streams/113_e4a17c23.png`.

- `StreamsBackend.swift`: 5 exact rows from reference (RduLIVE / bunnyhoppor / Virtuozz777 / quakerlegend / LateKnightsGam...), flags, ratings 12764/49/92/2960/5, viewers 3208/499/265/47/3 (total 4022), game class icon(s), original stream titles including Russian/German text.
- `StreamsViews.swift`: Live streams heading, `?` help, 5 full-width rows (seal rating badge, flag, streamer, viewers, 1–2 class icons with VS, title, Twitch-like badge); row click toast. No filter/search (matching screenshot).
- Wired streams/live-streams, env object, self-test (5 rows, viewers 4022, first RduLIVE, last title) PASS.
- Fixed localized comma in viewer count: Text(verbatim:) shows `3208 viewers` like original.
- Screenshot 44-en-live-streams.png. Limitation: original medal art/hero portraits/Twitch icon replaced by SF Symbols & stylized badge.
