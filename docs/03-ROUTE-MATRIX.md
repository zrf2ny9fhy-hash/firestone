# Firestone UI-only 原型 · 二级 tabs / 页面路由矩阵

依据：`01-UI-AUDIT.md` 的 149 项图库、v1.0.0 规格、Firestone 源码中的导航 enum、145 张图的 macOS Vision OCR。`source` 表示有源码 enum 证据；`OCR` 只表示截图可见文字，不等同于稳定 id。

## 0. 全局 IA

- 一级导航按 `menu-selection.component.ts`：constructed / battlegrounds / arena / tavern-brawl / mercenaries ｜ replays / achievements / collection ｜ profile / communities / streams → go-premium → login avatar。
- 右上角：share（截图）、settings（齿轮；关联 `general`）。
- 新原型启动默认页建议：`profile/match-stats`（用户参考截图就是 Match stats；原源码默认是 decktracker/decks）。保留 `lastRoute` mock 持久化。
- 所有内容为 UI-only mock state：正常/空/加载/禁用/详情；不接日志。

## 1. 构筑 Constructed（source: constructed-navigation.service.ts；OCR 020/021/025/026）

| 二级 tab / 页面 | 稳定 id | 子状态/详情 | mock 交互 |
|---|---|---|---|
| My Decks（默认） | decktracker/decks | deck-details | 套牌卡点击 → Deck Details；搜索；format/time/rank 下拉 |
| Meta Decks | constructed-meta-decks | constructed-meta-deck-details | 套牌卡 → meta deck detail；筛选 |
| Meta Archetypes | constructed-meta-archetypes | constructed-meta-archetype-details | archetype 卡 → detail |
| Stats | ladder-stats | overview / matchups（ConstructedStatsTab） | 切 Overview/Matchups；筛选 |
| Ranking | ladder-ranking | leagues / legend（DeckRankingCategoryType） | 切 Leagues/Legend |
| Deckbuilder | constructed-deckbuilder | 无 | 卡池→套牌合成；保存按钮 mock |
| Replays（enum 另有） | decktracker/replays | 列表→详情 | 只做路由与返回 |

## 2. 酒馆战棋 Battlegrounds（source: bgs-navigation.service.ts 的 CategoryId）

顶部栏按 16.12.8 截图收敛为 9 个：Your stats / Heroes / Quests / Trinkets / Rating / Records Broken / Perfect Games / Leaderboards / Simulator。源码 enum 的 personal-* / meta-* 额外类目保留在下面映射/未来下钻，不塞进顶部 tab 栏。旧版 032 截图和 040 截图本身 tabs 不一致（不同游戏版本），说明该模块的顶部 tabs 随版本变动。

| id | 建议显示 | 页面状态 |
|---|---|---|
| bgs-category-your-stats | Your stats | 总览；筛选 |
| bgs-category-personal-heroes | Heroes (personal) | 英雄卡；详情 |
| bgs-category-meta-heroes | Heroes (meta) | 英雄列表；筛选 |
| bgs-category-meta-quests | Quests | meta 任务列表 |
| bgs-category-meta-trinkets | Trinkets | 饰品列表 |
| bgs-category-meta-cards | Cards | 卡牌/turn impact 列表 |
| bgs-category-personal-quests | Your quests | 个人任务 |
| bgs-category-personal-hero-details | Hero details | 返回 Hero/Stats |
| bgs-category-personal-rating | Rating | MMR 图 |
| bgs-category-personal-stats | Your stats | 个人统计 |
| bgs-category-perfect-games | Perfect Games | 空态/列表 |
| bgs-category-leaderboard | Leaderboard | 排行列表 |
| bgs-category-simulator | Simulator | 3 个 mock 面板/结果占位 |

截图 OCR 可见：Heroes / Quests / Cards / Your stats / Rating / Perfect Games / Simulator；Trinkets 等 16.12.8 新增类目需从源码 13 项保留。

## 3. 竞技场 Arena（source: arena-category.ts；OCR 064-071）

| 稳定 id | 显示（截图） | 详情状态 | 交互 |
|---|---|---|---|
| arena-runs（默认） | My Runs | arena-deck-details | 点击 View deck / View run；筛选 region/time/class |
| arena-stats | My Stats | 无 | 时间/平均/leaderboard avg 筛选 |
| class-tier-list | Class Tier List | 无 | 时间/职业筛选 |
| card-stats | Card Stats | 无 | class/card type 搜索 |
| arena-high-wins-runs | High-win runs | high win run → deck/draft details | 筛选 class/wins；View deck |
| arena-deck-details | Deck Details | 返回 runs/high wins | Copy code（Toast） |

截图还有 Run overview / Copy code / Draft details（浮层场景归入 overlays）。

## 4. 对决模式 Duels（**OCR only**，源码快照内无 Duels 模块）

| 截图 label | 建议 route | 功能页 |
|---|---|---|
| My runs | duels/runs | 运行列表，默认 |
| My decks | duels/decks | 套牌列表 |
| Heroes | duels/heroes | 英雄/技能统计 |
| Treasures | duels/treasures | 宝藏统计 |
| High-wins decks | duels/high-wins | 高胜套牌/详情 |
| Leaderboard | duels/leaderboard | 排行榜 |
| Buckets | duels/buckets | 卡池 buckets |
| Deckbuilder | duels/deckbuilder | 构筑器 |
| 详情 | duels/runs/:id | starter deck / final deck / loot / treasures |

## 5. 乱斗 Tavern Brawl（OCR 079；1 张图）
- `tavern-brawl/meta` 单一页；顶部只有 Meta；内容是高胜套牌卡；点击 copy mock Toast。
- 21 个模块中仅 1 张参考图，二级、空态均待补证据。

## 6. 佣兵战纪 Mercenaries（source: navigation-mercenaries + pref-model；OCR 080/081）

| id | 页面 | 默认 |
|---|---|---|
| mercenaries-personal-hero-stats | Progression / 英雄统计 | 默认 |
| mercenaries-my-teams | My PVP Teams | 次级 |
| detail | selectedHeroId / selectedDetailsMercId | 从英雄行进入 |
| composition | selectedCompositionId | 队伍详情 |

OCR 顶部 Progression / My PVP Teams；columns: Lvl / Role / Name / XP / Coins …。

## 7. 对局回放 Replays（source: navigation-replays / current-view.type）

- `replays/list`（默认）：All regions / All game modes 过滤、日期分组、Watch 按钮。
- `replays/match-details`：selectedTab = replay | match-stats。
- `replays/match-details/replay`：事件时间线、速度 2x/4x/8x。
- `replays/match-details/stats`：Match stats。
- 返回：列表。

## 8. 成就 Achievements（source: achievements CurrentView；OCR 093-097）

- `achievements/categories`；`achievements/category`（类别下的子组）；`achievements/list`。
- 顶部截图: Hearthstone > Gameplay > General > Neutral Keywords，面包屑返回。
- filters: All achievements / completed / missing；search。
- 8 张 Firestone 专属成就的类别列表（Global / Ladder / Amazing Plays / Deckbuilding）在 OCR 095。
- 交互：类别下钻、返回、选中成就 detail、Set overlay 开关。

## 9. 收藏 Collection（source: collection current-view.type；OCR 098-108）

顶部 tabs：Cards / Card Backs / Portraits / Coins / Packs。
- `collection/sets` | `collection/cards` | `collection/card-details`
- `collection/card-backs` | `collection/card-back-details`
- `collection/hero-portraits` | `collection/coins` | `collection/packs`
- 子状态：filters（set/rarity/class/owned）、搜索、卡牌 detail 放大；packs 的 Best 5 / pity timer。
- 17 张截图中的 sets 视图属于 `collection/sets`（top enum 仍有 sets）。

## 10. 个人档案 Profile / Stats（source: StatsCategoryType；OCR 109-112）

- `profile/match-stats`（默认）：四个模式卡 Ranked / Arena / Battlegrounds / Duels；Winrate / Matches / Wins / Losses；职业表 sortable 列。
- `profile/xp-graph`：XP Graph 页。
- 其余职业/格式/时间下拉是 filter mock。

## 11. 社区 Communities（source: ComunitiesCategory；无图库）

- `communities/manage` / `communities/my-communities` / `communities/community-details`。
- 图库无独立参考图：先留 UI-only 空态/说明，不假称与 16.12.8 像素一致。

## 12. 主播直播 Streams（source: StreamsCategoryType；OCR 113）

- `streams/live-streams`（默认）；分类筛选、搜索、主播卡片、Viewer 数。
- 旁支 Twitch 图库（Twitch_Battlegrounds / Twitch_Constructed）作为 `proto/twitch-preview` 的演示屏，不进一级路由。

## 13. 会员 Premium（图库：Premium Duels 10 项）

- 顶部 `go-premium` → `premium/duels`（现用）→ `premium/duels/choose-one` details；旧页面标 deprecated，只在原型 JSON 里保留说明。
- 两个 3 项视频/截图是旧的 Duels Premium，不当作新收费功能。

## 14. 设置 General（图库 General 3；source 有 general app）
- `settings/general`（从右上 gear 进入）；左/内部分类由 `libs/settings` node 驱动（待回填）。
- mock 开关：主题、缩放、热键、数据导入、诊断；不真改系统。

## 15. 游戏内浮层（非一级导航；作为原型场景）

- `overlay/decktracker`（Constructed：牌库/手牌/场/坟场；搜索、折叠、hover）；对应图库 20 张。
- `overlay/arena/pick`（Choose a Card 评分）；`overlay/arena/draft`（Draft a new card 0/5 / redraft）。
- `overlay/constructed/mulligan`（Choose Your Deck / mulligan）。
- `overlay/battlegrounds`（英雄选择、对手阵形、战斗模拟、胜率环）。
- `overlay/duels/hero`、`overlay/duels/treasure`；`overlay/mercenaries`（技能/装备/任务覆层）。
- overlay 原型内用专用预览窗，不读取游戏；标注 mock。

## 16. 页面路由树（为 SwiftUI NavigationStack 的初始值）

```
/ (root)
├─ constructed/{decks,meta-decks,meta-archetypes,stats,ranking,deckbuilder}
├─ battlegrounds/{your-stats,personal-heroes,meta-heroes,meta-quests,meta-trinkets,meta-cards,personal-quests,personal-hero-details,personal-rating,personal-stats,perfect-games,leaderboard,simulator}
├─ arena/{runs,stats,class-tier-list,card-stats,high-wins-runs,deck-details}
├─ duels/{runs,decks,heroes,treasures,high-wins,leaderboard,buckets,deckbuilder,runs/:id}
├─ tavern-brawl/meta
├─ mercenaries/{personal-hero-stats,my-teams}
├─ replays/{list,match-details,replay,stats}
├─ achievements/{categories,category,list}
├─ collection/{sets,cards,card-details,card-backs,card-back-details,hero-portraits,coins,packs}
├─ profile/{match-stats,xp-graph}
├─ communities/{manage,my-communities,community-details}
├─ streams/live-streams
├─ premium/duels
├─ settings/general
└─ overlays/{decktracker,arena-pick,arena-draft,constructed-mulligan,battlegrounds,duels,mercenaries}
```

## 17. 下一步

1. 将本矩阵变成 SwiftUI 的 `AppRoute` enum + `PrototypeStore`（mock state）。
2. 先做主窗壳层：左栏 13 项原版 SVG、顶部 tabs、右上 share/settings，背景与暖色 palette。
3. 先实现 decktracker/constructed 的 6 tabs 和 profile/match-stats（用户截图），再扩展其他模块。
4. 每个页面至少做 "有数据 / 空态" 两态；不接真实日志。

## 18. 未证实的项

- Duels tabs 及 Tavern Brawl 没有任何源码 enum，仅 OCR；需要之后逐图再核。
- Settings 内部分类、Communities（无图）、Premium 新页面、Arena 新增类目未定。
- 源码 menu 与 16.12.8 截图的顺序仍需逐项比对；暂以截图左栏为准。
