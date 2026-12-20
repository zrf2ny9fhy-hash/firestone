# Watch label / play-button spacing

User feedback (crop): "watch 离播放键太近了，参考原版修改".
Root: in Duels My runs (DuelsPersonalViews) and Replays list (ReplaysViews) the `Watch` button/Text and the following play.fill square were in an HStack(spacing: 0) with no trailing padding. Added `.padding(.trailing, 10)` on Watch in:
- DuelsPersonalViews.swift match row (my-runs expanded row)
- DuelsPersonalViews.swift deck detail match row
- ReplaysViews.swift replays list row
- Bordered Watch buttons (ArenaRuns/BG PerfectGames/Replays detail) unaffected.
Screenshots 51, 53 and 39 replaced with post-fix captures; visually verified gap.
