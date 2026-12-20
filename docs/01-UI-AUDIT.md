# Firestone UI-only 原型 · 全量 UI 审阅基线

日期：2026-12-20
范围：用户改计划后，只做 Firestone 客户端 UI/UX 可点击原型；不接日志、真实数据、竞技场剩牌、牌库联动。旧 HDTracker 仓库保持 0.6.35，不再修改。

## 1. 输入与证据

| 输入 | SHA-256 | 覆盖 |
|---|---|---|
| `Firestone_UI图清单.md` | `0f9fe39dcc4cb8973b841280843b2fc74f10115d2320cbbdd2890aa507e8d0bf` | 290 行；22 个 section，149 行图 |
| `Firestone_UI_UX规格.json` | `bd297e394cf34a00bd84eb217560248add142140275bdf4cd0a70bfe511606a4` | v1.0.0 锁定规格 |
| `Firestone_UI_UX规格总表.md` | `75abbe8adeaa18c2180eca9c63d1d559fc7be0b588794885609bad35d7e5b38e` | 规格总表 |
| `Firestone_UI全套界面图.zip` | `632e0b96916c7866d1db01074fd80cd71e50cf43c5d3977624d7b785557fdff4` | 177 条目 / 152 文件 / 25 目录 |

- Craft `core_archive_show` `ev_c597736b5c11b2691c8cc55e5f92f121020ebda91ddf1b99ccdcdc81d4bd513d`：137 PNG、8 JPEG、4 MP4、1 HTML、1 README、.DS_Store；0 完整性矛盾。
- REA `inspect_artifact` `ev_9f29f7fcd410ff14e9b3ddcc2729f48600a6b87de5333a9b8eddb025c52dd258`（parent `ev_021bec0a…`）：177 节点/532 覆盖单元，source_complete，0 完整性矛盾。
- 清单统计：PNG 137 + JPG 8 + MP4 4 = 149 项；22 逻辑模块对 23 文件夹，其中 Premium Duels 拆 2 个目录（现用 9 + 已弃用 1 = 10）。
- `docs/02-IMAGE-INDEX.csv`：149 行逐项索引（模块、目录、文件名、像素尺寸、官方说明）；`docs/reference/module-overview.png`：22 模块首图总览。

## 2. 图库模块 → 目录 → 数量（按清单顺序）

| # | 图库模块 | 张数 | 目录 | 文件类型 |
|---:|---|---:|---|---|
| 01 | 对局记牌器 / 游戏内浮层 | 20 | In_game_deck_tracker_and_overlays | png×20 |
| 02 | 酒馆战棋 · 浮层 | 14 | Battlegrounds_Overlays | jpg×1 png×13 |
| 03 | 酒馆战棋 · 主程序窗口 | 12 | Battlegrounds_App_window | png×12 |
| 04 | 收藏管理 | 11 | Collection | jpg×1 png×10 |
| 05 | 对决模式 · 主程序窗口 | 10 | Duels_App_window | png×10 |
| 06 | Premium · 对决模式 | 10 | Premium_Duels_* 两目录 | mp4×2 png×8 |
| 07 | 构筑模式 · 主程序窗口 | 9 | Constructed_App_window | jpg×2 png×7 |
| 08 | 竞技场 · 主程序窗口 | 8 | Arena_App_window | png×8 |
| 09 | 佣兵战纪 · 浮层 | 8 | Mercenaries_Overlay | png×8 |
| 10 | 竞技场 · 浮层 | 7 | Arena_Overlays | png×7 |
| 11 | 酒馆战棋 · BG 窗口 | 6 | Battlegrounds_BG_window | png×6 |
| 12 | 成就系统 | 5 | Achievements | jpg×1 png×4 |
| 13 | Twitch · 酒馆战棋 | 5 | Twitch_Battlegrounds | png×5 |
| 14 | 对决模式 · 浮层 | 5 | Duels_Overlays | png×5 |
| 15 | 个人档案 | 4 | Profile | png×4 |
| 16 | 构筑模式 · 浮层 | 3 | Constructed_Overlay | mp4×1 png×2 |
| 17 | 对局回放 | 3 | Replays | png×3 |
| 18 | 通用设置 | 3 | General | jpg×1 mp4×1 png×1 |
| 19 | 佣兵战纪 · 主程序窗口 | 2 | Mercenaries_App_Window | png×2 |
| 20 | Twitch · 构筑 | 2 | Twitch_Constructed | jpg×2 |
| 21 | 本周乱斗 · 主程序窗口 | 1 | Tavern_Brawl_App_window | png×1 |
| 22 | 主播直播 | 1 | Streams | png×1 |

## 3. 原版主菜单的一一对应（源码证据）

来源：`Firestone-REA-analysis/source/firestone/libs/legacy/feature-shell/src/lib/js/components/menu-selection.component.ts`。
Craft evidence `ev_a04a41613e5363a41131f4ca5afc49d6589ec6c5cc623af2d72eb9b2572d3aba`（第 1–220 行）。`main-window.component.ts` 还用 `<menu-selection [selectedModule]="value.currentApp">` 和右上角 control-share / control-settings。**这是旧版 Firestone 的菜单定义；与 16.12.8 截图是否完全一致仍需按用户截图（左栏 12 个图标）再对一次。**

| 顺序 | module id | 含义 | 原版 SVG | 图库对应 |
|---:|---|---|---|---|
| 1 | decktracker | 构筑 | `whatsnew/decktracker.svg` | Constructed_App_window |
| 2 | battlegrounds | 酒馆战棋 | `whatsnew/battlegrounds.svg` | Battlegrounds_App_window / BG window / Overlays |
| 3 | arena | 竞技场 | `whatsnew/arena.svg` | Arena_App_window / Arena_Overlays |
| 4 | tavern-brawl | 本周乱斗 | `tavern_brawl.svg` | Tavern_Brawl_App_window |
| 5 | mercenaries | 佣兵战纪 | `whatsnew/mercenaries.svg` | Mercenaries_App_Window / Overlays |
| — | 分隔线 | | | |
| 6 | replays | 对局回放 | `whatsnew/replays.svg` | Replays |
| 7 | achievements | 成就 | `whatsnew/achievements.svg` | Achievements |
| 8 | collection | 收藏 | `whatsnew/collection.svg` | Collection |
| — | 分隔线 | | | |
| 9 | profile | 个人档案 | `profile.svg` | Profile |
| 10 | communities | 社区 | `community.svg` | （图库无独立目录） |
| 11 | streams | 主播直播 | `streams.svg` | Streams |
| 12 | go-premium | 会员 | `whatsnew/go_premium.svg` | Premium · 对决模式（仅旧有截屏） |
| — | 分隔线 | | | |
| 13 | login-info | 登录 / 头像 | 运行时 avatar | — |

另有顶部右上角：分享（control-share）、设置（control-settings）。左上品牌资产：`firestone_logo_no_text.svg`（+ `firestone_logo.svg`/`firestone_logo_full.svg`）。
**资产路径**：`Firestone-REA-analysis/source/firestone/libs/shared/assets/src/assets/svg/…`；`whois` 的 `whatsnew` 目录下恰好 10 个模块图标，profile/community/streams/tavern_brawl 在 `svg/` 顶层。

## 4. 各模块内部 tabs（源码 enum 摘要）

- 构筑 `DecktrackerViewType`: decks / ladder-stats / ladder-ranking / replays / deck-details / constructed-meta-decks / constructed-meta-deck-details / constructed-meta-archetypes / constructed-meta-archetype-details / constructed-deckbuilder。参考截图顶部显示 My Decks / Meta Decks / Meta Archetypes / Stats / Ranking / Deckbuilder。
- 酒馆战棋 `CategoryId`: your-stats / personal-heroes / meta-heroes / meta-quests / meta-trinkets / meta-cards / personal-quests / personal-hero-details / personal-rating / personal-stats / perfect-games / leaderboard / simulator。
- Replays: list / match-details；selectedTab: replay / match-stats。
- Mercenaries: mercenaries-personal-hero-stats / mercenaries-my-teams。
- Streams 默认 selectedCategoryId = live-streams；Profile (stats-desktop) 默认 `match-stats`。
- 竞技场、成就、收藏、Duels 的二级型录尚未全部读取；后面逐个补并转成 UI-only 路由。

## 5. 实现分层（新原型）

1. **App 主窗壳层**：左图标栏（按照截图 12 项 + logo + 右下登录头像/会员）；顶部 tabs；主内容；设置/分享控制。
2. **主窗一级模块页**：构筑、战棋、竞技场、乱斗、佣兵、回放、成就、收藏、个人档案、社区、直播、会员、设置。
3. **游戏内浮层/专门窗口**：记牌器、起手、竞技场选牌、战棋浮层、佣兵浮层、Twitch 画面。它们作为原型里的“浮层预览”场景，不接真实数据。
4. **mock 交互**：页面切换、tab 切换、筛选器下拉、展开/折叠、hover、弹窗、返回、空态、开关与滑杆。所有数字/列表是明确标注的 mock 数据。

## 6. 待定/边界

- 图库里 **没有 communities 的独立截图**（源码菜单有）；mailbox/live 在 CurrentAppType 枚举里也不在图库。先标为“无参考图，不能指定像原版”，后续从源码或用户补充确认。
- Firestone 源码副本无 LICENSE 文件；原 SVG/商标素材只在本地原型内使用，未确认授权前不入公开 GitHub。
- 用户最新截图为 16.12.8 暖色 Match stats 界面；旧源码 menu 顺序需与它再核对。优先以用户截图为准，不盲信旧菜单。
- 逐张 149 张图尚未全部用视觉逐像素审阅（已解析 149 条说明、生成 22 模块总览、对齐 13 主菜单/13 图标）；下一轮在每个模块内逐图审阅后进入 UI 编码。

## 7. 当前状态

- 新工程目录：`FirestoneUIPrototype/`（仅 docs 和引用拼图，尚未写应用代码）。
- 旧 HDTracker 仓库：clean，0.6.35，不再推进。
