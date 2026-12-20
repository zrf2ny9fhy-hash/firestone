# Duels · Leaderboard (131) + Heroes (127)

- DuelsBackend: 15 leaderboard rows exactly (rank, rating, name, region); Heroic / All ranks filters. 9 Heroes rows: Tier A Rattlegore 63.04 (40.00) 15,009 runs (2), Infiltrator Lilian 62.58, Drek'Thar 62.52, Archwitch Willow 62.13 (83.33); Tier B Instructor Fireheart 58.12 (0.00), Turalyon, the Tenured 56.64 (33.33), Professor Slate 56.60 (0.00), Mozaki, Master Duelist 56.17, Drek'Thar 56.12. Each has 13-bin placement histogram.
- DuelsViews: leaderboard table with top-3 orange strip/highlight, alternating rows, two FSFilterMenus. Heroes tiers + filters Hero / All Heroes / All modes / All ranks / Past 30 days / Global winrate; Hide low data hides rows below 5000 runs.
- Tab order fixed per references: Deck builder before Buckets; title "Deck builder"; "My PvP Teams" casing.
- Self-test: 15 leaderboard, top rating 11216, 9 heroes, 2 tiers, hero filter=1, hide low data works -> PASS.
- Screenshots 49-en-duels-leaderboard.png, 50-en-duels-heroes.png.
- Note: hero avatars on this screen still gradient circles with initials (the next portrait pass can reuse the official hero art). Original Duels hero art not cropped yet.
