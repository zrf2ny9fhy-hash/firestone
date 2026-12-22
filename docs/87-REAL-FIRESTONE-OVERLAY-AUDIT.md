# 真实 Firestone 实机 overlay 对照（2026-12-22）

参考：用户提供的 12 张实机截图（18:12–18:40）。来源只作 UI 证据：不回写用户数据。

| 截图 | Firestone 组件 | 我们对应 | 状态 / 行动 |
|---|---|---|---|
| 18:12:07 构筑选套牌 | 右侧「牌组起手换牌指南」：留牌率%/卡牌/换牌率影响、牌组统计、同卡表全球统计、个人对局统计 | 无（选套牌时只有 live deck overview） | GAP：需要 mulligan guide 数据与面板 |
| 18:29 / 18:32 战棋大厅 | Session Recap（0 games，1st–8th，刷新/设置/关闭） | `BGRecap` 窗口1 | 有；默认左上，截图在右上（可拖/位置差） |
| 18:33:24 选英雄 | Firestone Hero selection 大窗：tabs Hero selection/Opponent/Live stats/Battles；Rating/Tribes filter；Heroes tier list + 4 个英雄大卡（名次分布/平均/选取率/局数/Strategies/Recommended curves）+ 右侧 tier list | `BGHeadsUp` 仅在卡片下显示 Top4+avg 小标签；BGWorkspace 有 meta heroes 页 | GAP：大窗未做；标签已对齐 (v0.3.68) |
| 18:36:39 战斗 | 顶部 Win/Tie/Loss + ⚔ 平均(幅度) + ☠；伤害数字是游戏本体 | `BGOddsView` 顶部中央 | 基本有；文案/数值排布略不同 |
| 18:38:50 战后 | Session Recap 单面板 | `BGRecap` | 有 |
| 18:39:47 竞技场大厅 | 右上 Season Recap：runs / avg wins / 各胜场档 | `ArenaRecap` | 有 |
| 18:40:55 英雄留牌 | 左大面板 `Mulligan <hero>`：Kept% | Card | Impact + 游戏牌上方 Kept%/Impact；右 deck tracker + Counters | 我们留牌只显示每张牌小 box（`LiveMulliganKeptStats`）+ center「Starting Hand · Personal history」 | GAP：大 Mulligan guide 面板未做 |
| 18:38:05 等战棋对局 | 左上 APM panel：ACTIONS THIS TURN / PEAK APM / AVERAGE APM | 无 | GAP：需要动作计数数据源（未虚报） |
| 同上 | 左侧竖列回合线：1..12 回合号 + 对局英雄头像（+ 对战标记） | v0.3.71 `BGTimeline`（rounds 的 rival hero） | 已加（第一版） |
| 同上 | 右侧 Turn N + Cards/Mechanics/Comps tabs + 部落 hex 行 + Tier/种族分组列表 | v0.3.71 `BGPool`（原只有 Minions/Comps；现三 tabs + Mechanics 列表） | 已改 |
| 同上 | 右侧中「57秒 / 59秒」回合倒计时 | v0.3.71 `BGHeadsUp` TimelineView（60s 近似） | 已加（近似） |
| 18:37:37 | 悬停对手：Board as seen X turns ago | `BGHeadsUp` 对手 hover | 有 |
| 18:38:23 | 悬停随从：Recommended curves 浮窗（Tier3→4, Turn4 统计） | 无 | GAP |
| 18:36:47 / 18:38:16 | 随从/英雄竖条、Tier 列表、牌池 hex 行 | `BGPool` / `BGTimeline` | 部分 |

## craft / REA 结论
- craft：旧 handoff（参考库自动更新）与本任务无关；本任务新建 brief，记录此对照、行动计划与 gap。
- REA：当前 active target 是旧 FireBox PE（与 Firestone 无关），不适用于 Firestone；本轮对照使用用户实机截图 + Firestone 上游 GitHub 源码/模板（`bgs-action-count.component.ts` 等）作证。

## 待做 gap（后续）
1. Firestone Hero selection 大窗
2. 构筑/战棋 Mulligan guide 面板
3. APM 面板（需从日志统计每回合动作/reroll/buy/sell/play/spell）
4. Recommended curves 浮窗
5. BGOddsView 精确文案与 4.0(4-4) 字段
6. Session Recap 可拖动/位置


## v0.3.72 — 第二轮对齐
- **Hero selection 大窗** `BGHeroSelectionWindow`（turn 0 + offers，默认开；`bgHeroSelectWindow=false` 回到旧 Top4 标签）：tabs、Rating/Tribes filter、4 个 hero 大卡（名次分布柱、Average position、Pick rate、Matches、Strategies）、右侧全英雄 tier list。
- **BG hero stats**：生成 `~/Library/Application Support/FirestoneUIPrototype/battlegrounds.json`（Firestone hero-stats mmr-50 last-patch，117 heroes）：average/distribution/pickRate/tribeStats；`BGImport.Stat` 新增 pickRate/totalOffered/totalPicked 可选字段。
- **APM 面板** `BGAPMView`：BGPower 跟踪 `NUM_CARDS_PLAYED_THIS_TURN` 的日志时间戳，4s 窗口算 PEAK APM、回合开始算 AVERAGE APM；BGHeadsUp 左上显示 ACTIONS THIS TURN / PEAK APM / AVERAGE APM（只 recruits）。
- **BGOddsView 精确格式**：`4.0 (4-4)` 由 BGForecast 的 dealt/taken min/max + wins/losses 算；第二行 lethal %（kills/deaths ÷ simulations）。
- **Session Recap 可拖动**：NSPanel.isMovableByWindowBackground；保留拖动后的 frame，不再弹回左上。
- **Mulligan guide 大面板**：constructed mulligan 的 slot1 标题改 `Mulligan <deck name>` + `vs All classes · Last patch · Coin and Play` + games；列标题 Kept% / Card / Impact；strategy tips 读 `bgs-hero-strategies.json`（Firestone: static.zerotoheroes...）显示在 hero 卡。
- **仍 gap**：hero-specific Recommended curves 数据在 OSS 里没有（只有 16 条通用曲线，tips 无曲线引用）；目前 hero 卡只保留 Recommended curves 文本链接，未造假数据。

## v0.3.73 — Recommended curves 数据接口 + 本地自动录入
- `BGHeroCurveStore`：**本地 BG 对局自动推导** hero-specific curves（`BGStore.$games` 变化即重算）：Tier2/3/4 首到回合、best、mostPlayed、reaches 分布；`source=local-derived`。
- `hero_curves.json` 本地覆盖文件：同一 schema，3 秒 mtime 轮询自动热加载。
- API 数据源：BG Settings 的 `Hero curves API URL`（`bgHeroCurvesURL`）→ Refresh 或 store 启动自动拉取；缓存 `hero_curves.api.json`。
- 优先级：local 文件 > API cache > local-derived。
- Hero selection 卡片显示 curve 摘要（Best/Popular turns、T4 分布、来源）。
- CLI：`--bg-curves-check`（输出 derived/localOverride/api 数量）、`--bg-curves-api <url>`（API 拉取测试）。
- 文档：`docs/88-HERO-CURVES-DATA-INTERFACE.md`（schema + 示例 + 优先级）。
