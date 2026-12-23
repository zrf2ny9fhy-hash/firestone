# ui1.pdf 69 页对照审查（设置窗口 + 构筑模式）

来源：`/Users/wanghan/Documents/ui1.pdf`（69 页，138 张 1170×930 截图，最后几张 1920×1128；v19.5.15）。
全部页面已用 macOS Vision OCR（/tmp/ui1-ocr）和缩略图人工过目；表内“状态”以实际代码为准。

## 总体结论
- 本次落地 **设置窗口**：ShellView 在 section == .general 时进入完整的 `SettingsCenterView`（标题栏/搜索/新功能/左侧分类树/隐藏高级设置/版本/右侧分组卡片），不再是旧英文 mock。
- 设置目录：`Resources/SettingsCatalog/settings_catalog.json` 35 页、41 分组、197 控件（toggle 132 / slider 24 / picker 10 / button 17 / note 14）。
- **逐页差异仍在**：PDF 的 44 页设置包含数百个 Firestone 实际设置项、完整说明文案、壁纸背景、各种 icon；当前首版是结构 + 代表项 + OCR 来的一部分 label，未做到逐像素一致。构筑模式 25 页只改了 tab 名称/顺序并加了「卡牌」tab，其余页面布局仍是原有实现。
- 下一轮必须按本表逐页补齐（不能把本表“已实现”当“像素一致”）。

## 设置部分（P1–P44）
| 页 | PDF 内容（OCR 标题/主要可见项） | 我们的实现 |
|---|---|---|
| 1 | 本地化（语言下拉、AI翻译）、账号 | localization / account 页：语言 picker、AI翻译 toggle、登录按钮、会员锁定 toggle |
| 2 | 管理员（重置/回放介绍/恢复/重启）、加载选项 | admin / launch 页：按钮 + 7 个启动项 |
| 3 | 加载选项、快捷键 | shortcuts：显示/隐藏 Alt+C / Alt+B / Tab / 滚动 |
| 4 | 快捷键、通知 | notifications：显示通知/位置/尺寸/经验回顾 |
| 5 | 通知、数据（缓存、对局历史、导出/导入） | data 页：分享、缓存、对局、导出导入；附官方卡池与 API 更新面板 |
| 6 | 数据、辅助功能 | accessibility：闪窗/系统通知/缩放 |
| 7 | 任务、抽奖 | tasks / lottery：主要 toggle 与 slider |
| 8 | 小组件、外观 | widgets / appearance：尺寸、主题、新卡牌砖块 |
| 9 | 外观、主播 | streamers：主播模式/完整畸变浮窗 |
| 10–11 | 全局选项、浮窗 | decktracker-global（22 toggle）/ overlay |
| 12–13 | 记牌器、你的套牌（新式记牌器，已使用/perk 等） | your-deck：代表 toggle + 宽度/透明度 slider |
| 14–20 | 你的套牌（计数器、尺寸、逐项计数器开关） | your-deck 只含主要开关；具体 N 个计数器逐项 toggle 未逐一复制 |
| 21–26 | 对手的套牌（大量逐项） | opponent-deck 代表项 |
| 27 | 起手换牌、回合计时器 | mulligan / turn-timer |
| 28–31 | 浮窗（APM、竞技场、对战胜率） | overlay / winrate（部分） |
| 32–34 | 对战胜率、随从列表、随从类型、战绩记录小组件、排行榜 | winrate / minion-list / minion-types / records-widget / leaderboard |
| 35–36 | 通用、赛季回顾 | battlegrounds-general / session-recap |
| 37–40 | 通用（在游戏中、第三方） | Twitch / Discord / 提交错误 |
| 41 | 附加组件 | addons |
| 42 | 加载选项（重复） | launch |
| 43–44 | 通用（竞技模式 Arena legendary buckets 等） | arena / 未在 PDF 中单独列出的通用项未全部复刻 |
| 1–44 | 侧栏共用的 35 个页面已建；40+ 页大多只在 JSON 中有代表项 | 39 页中没有覆盖到的页面为未实现（见上表） |

## 构筑部分（P45–P69）
| 页 | 内容 | 我们 |
|---|---|---|
| 45–47 | 我的套牌（所有地区/所有职业/模式/时段筛选、空状态、套牌列表） | `ConstructedDecksView` 原实现；本轮 tab 改名「我的套牌」 |
| 48–49 | 构筑套牌→卡牌搜索/卡牌过滤（标准/狂野/幻变） | `ReferenceCardLibraryView` 作为「卡牌」tab（复用） |
| 50–55 | 环境套牌（排名/胜率/职业/形态过滤） | `ConstructedMetaDecksView` 原实现；tab 改名「环境套牌」 |
| 56–61 | 环境套牌类型（archetype 统计） | `ConstructedMetaArchetypesLockedView`（锁定状态，未重做） |
| 62–65 | 统计数据、天梯排名 | 原 ConstructedStatsView / ConstructedRankingView（未重做） |
| 66–69 | 构筑套牌（deckbuilder、英雄/符文/卡牌） | 原 ConstructedDeckbuilderView（未做 PDF 样式的重写） |

## 本轮实际变化的文件
- `SettingsCenterBackend.swift`（新）：catalog 加载/本地热更/API 更新/设置值持久化
- `SettingsCenterView.swift`（新）：设置窗口
- `Resources/SettingsCatalog/settings_catalog.json`（新）：35 页 197 控件
- `ShellView.swift`：.general 时隐藏 app rail，走 SettingsCenterView
- `Models.swift`：constructed tabs 中文化+顺序（我的套牌/环境套牌/环境套牌类型/卡牌/统计数据/天梯排名/构筑套牌/记牌器）
- `ShellView.swift`：新增 constructed 的「卡牌」tab → ReferenceCardLibraryView
- `ConstructedMetaBackend.swift`：本地缓存 + 可选 API 刷新 (`constructedMetaAPIURL`)
- `SettingsCenterView.swift`：data 页附官方卡牌池状态、settings catalog API、constructed meta API 输入

## v0.4.1 — 全量设置树替换手工目录
- 用 Node + esbuild bundle Firestone 的 `settingsDefinition(context)`（libs/settings/view/.../settings-tree，真源码）并接入 zhCN i18n；导出完整设置树（12 顶层 group / 37 leaf / 423 设置）。
- `settings_catalog.json` 更新为 40 页 449 项：**362 toggle / 54 slider / 15 button / 15 note / 3 picker**。
- 覆盖所有 PDF 设置页（你的套牌、对手的套牌全部逐项 counter/switch 都在）+ 补回 manual 账号/快捷键/附加组件。
- 页面标题与 label/tooltip/texts 全部 zhCN（未翻译 key：locale→「语言」；`playerRenferal...` 为无 label 的个别 counter）。
- Data 页新增「本机浮层开关（立即生效）」：referenceAutoUpdate.enabled、bgHUD、bgHeroSelectWindow、bgShowRecap/Pool/Odds/Tribes/Ratings — **真实镜像 UserDefaults / BGStore.overlays / ReferenceLibraryAutoUpdater.enabled**。
- Constructed 过滤器中文化：所有模式/标准模式/狂野模式/幻变模式、所有时段的数据/过去30天/过去7天、搜索套牌…
- ConstructedMetaBackend：配置 constructedMetaAPIURL 后 load 即刷新 + 24h Timer 自动刷新。
- 仍不是像素级：壁纸背景、字体尺寸/间距、icon 没有 1:1；构筑 P45–69 的页面本体仍未按 PDF 重做（只中文化 filter + tab）。

## v0.4.2 — 构筑模式对齐 step 1（以 PDF P45–47 为准）
- `ConstructedDecksView` 顶部重做成 PDF 的两行筛选：所有地区 / 所有模式 / 所有时段的数据 / 所有分段；所有职业 / 按最近使用排序 / 搜索套牌… / 所有回放 + 使用职业图标 toggle。format/time/rank/search 继续生效。
- 空态改为 PDF 样式：flask 图标 + 「暂无记录」+「开始传统对战天梯以开启记录！或者先检查上面的过滤器：）」。
- Constructed tabs 去掉 PDF 没有的「记牌器」；去掉「环境套牌类型」的锁。
- ConstructedMetaViews 表头中文化：职业 / 套牌类型 / 胜率 / 对局 / 消耗 / 卡牌 / 保守胜率估计；空态中文。
- 未做（仍需下一轮）：环境套牌/类型/数据/排名/构筑页面本体的 1:1 布局、筛选联动。

## v0.4.3 — Constructed My Decks 三轮位置校验（核验-重改-再核验）
1. pass1 截图 1280×860 window (--section constructed --tab decks --empty-decks) vs P45_1 1920×1128。
   - 差：第4框 All ranks 英文；筛选框相对宽 (196 ≈16% vs 参考12.4%)；空态多「清除筛选」+ 右侧统计；搜索框显示 __no_such_deck__。
2. pass2：rank 中文化成「所有分段」且映射回 TrackerStatDatabase 的英文 rank；筛选宽度改 GeometryReader 比例（第一版 0.102→实测缩过头 9.7%）；count 摘要仅在非空显示；空态按钮移除；--empty-decks 不再写 query，改 filteredDecks 内部返回 []。
3. pass3：按 P45 实测比例改回 0.124/0.117/0.136/0.087（第一行/第二行同构）。
   - 第3轮截图显示比例接近参考，搜索框占位符为「搜索套牌…」，无多余摘要/按钮。
4. 仍未动：整体壁纸、字体大小、左侧 icon 风格、toolbar 右图标、精确 y 位置；constructed其它页面本体未改。

## v0.4.4 — 环境套牌 P48–59 对齐 step 2
- ConstructedMetaBackend 筛选项/默认值中文化+映射：标准模式/狂野模式、最新补丁、传说前2000…、所有职业/所有类型/200 场对局/不限奥术之尘/≤…奥术之尘。
- ConstructedMetaDecksView filter 改 PDF 两行：row1 format/patch/rank/class/archetype/minGames；row2 dust + 选择卡牌 + 右侧 保守胜率估计 toggle。
- 列序改为 职业(仅 icon) → 套牌类型 → 胜率 → 对局 → 消耗 → 卡牌；卡牌圆片 10 个 (32px)；消耗用 🪙；sourceLabel 中文「最近更新 … - 总对局数 …」。
- Meta 卡图：英文 name lookup（我们已中文化）失败 → 改从 meta coreCards id 提取后缀 (standard0-TIME_218 → TIME_218) 给 CardArtView。截图仍有占位（AsyncImage 网络 4s 未回），id 已确认存在于参考库。
- 未做：环境套牌类型/统计/排名/构筑本体还是旧 View。
- v0.4.4 核验：本地化后 backend-self-test 抓到 `live meta default Standard expected 20 rows, got 40`（filteredRows 条件 `formatOptions.contains(format) || detail.format==fmt` 让中文标准模式恒真）；已修为严格 `row.detail.format == fmt`，self-test PASS。

## v0.4.5 — UX 收尾：右侧「无回放」栏 + 环境套牌交互
- ShellView Constructed 所有 page 右侧加 `ConstructedReplaySidebar`（300pt, "无回放"）→ 与 PDF P45–69 右侧回放面板结构一致（ZStack overlay + page trailing padding 300）。
- 环境套牌表头改成可点击排序：职业 / 套牌类型 / 胜率 / 对局 / 消耗（每列 ▴▾ 或 ↕）→ 点击切换升/降序。
- 环境套牌行 hover 加高亮（hoveredRow state）。
- 仍余：环境套牌类型 / 统计数据 / 天梯排名 / 构筑套牌本体重做。

## v0.4.6 — Constructed UX 跑通（交互 & 后端）
- My Decks 原本只是 UI 的过滤现在全部真实生效：所有职业（中文→英文映射）、按最近使用/胜率/对局数排序、所有回放/有回放/无回放；使用职业图标 toggle 真的切到职业徽章。
- 抽成共享 `applyMyDeckFilters()`，视图 + CLI `--constructed-ux-check` 同一实现。
- `--constructed-ux-check` 实测（总 4 套牌）：潜行者→1、德鲁伊→1、死亡骑士→1；按最近使用首项 古神之血；按胜率首项 自定义 德鲁伊2 (33.3%/3)；按对局数首项 自定义 恶魔猎手 (27)；有回放→3，无回放→1。
- 构造函数 backend 数据/过滤仍来自 ConstructedBackend+my_decks.json/constructed_meta_cache，无新网络依赖。

## v0.4.7 — 环境套牌类型 P56–61 主体 + 全屏最大化
- 重做 ConstructedMetaArchetypesLockedView（原为 Premium 锁屏）为 PDF 样式：all meta filters（同 meta 两行）、职业 icon、套牌类型、胜率、对局、核心卡（10 圆片 by id 后缀）。
- 数据来自 ConstructedMetaBackend.filteredRows 按 archetype 聚合（sum games / weighted winrate / first row cards）。可排序胜率/职业（↕）。
- 全屏修复：WindowGroup defaultSize 1512×942 + ShellView.onAppear 延迟 0.6s 设 NSWindow frame = screen.visibleFrame 并 minSize(1200,760)。实测窗口从 1280×860 → 1512×891（图二式完整画面）；--section constructed 时还是 meta-decks。图一裁切问题解决。
- 仍然：stats/ranking/deckbuilder 未重做；docs/91 remains 0/69 pixel-identical.

## v0.4.8 — 统计页中文化 + 多分类下拉不透明/互斥
- ConstructedStatsBackend 过滤默认值中文化（所有模式/所有时段的数据/所有分段/所有套牌 + 映射）。
- Stats 页按 P63：filter 第一行 所有地区/所有模式/所有时段的数据/所有分段 + 眼睛/剑 toggle；第二行所有套牌；3 列数字卡（对战场数/游戏时长/胜局回合数/败局回合数/胜率/先手胜率/后手胜率）+ 己方职业明细/对手职业明细标题。
- FSFilterMenu：引入 FSFilterMenuCoordinator（共享 openMenuID）——**任一菜单打开时其余自动关闭**（截图里看似半透明其实是4个菜单同时打开互相穿透）；menuBackground 仍为不透明 #1e0116 + clipShape；选择后/onDisappear/Esc 自动关闭。
- 仍未：天梯排名/构筑套牌本体未重做。

## v0.4.9 — 小窗=全屏一致（WindowSizeGuard）+ 下拉互斥 CUA 实测
- 用户截图复现：窗口被 resize 回 980×891 → filter 文本截断「所…/过去3…」。0.4.7 minSize 只在 launch 时设，拖拽/空状态回归可绕过。
- 新增 WindowSizeGuard（ShellView.swift）：监听 NSWindow.didResizeNotification，若 width<1200 或 height<760 就 setFrame(screen.visibleFrame) 回满屏可见区；同时 contentMinSize=1200×760。
- cua 实测 0.4.8：Constructed 卡牌 tab，invoke Standard → Wild/Arena 选项出现；再 invoke All classes → 树里 Wild 计数 1→0，职业选项出现 → FSFilterMenuCoordinator 互斥生效。Escape 在后台窗口不触发 onExitCommand（需前端焦点），toggle 同一按钮可关闭。
- 未做：卡牌 tab 的筛选仍英文（Standard/All classes...），排名/构筑本体。

## v0.5.0 — 修正：窗口可自由缩放，窄窗口等比缩放=全屏同排版
- v0.4.9 WindowSizeGuard 会强制 setFrame 回 visibleFrame → 用户无法调窗口大小（拉小自动弹回）。已移除。
- 新方案：ShellView.body 外包 GeometryReader；宽<1512 时 `scale = geo.width/1512`，内容 frame 宽 1512、高 = geo.height/scale，`.scaleEffect(scale, anchor:.topLeading)` → 所有页面（含 Settings）小窗时视觉等比缩小，排版与全屏一模一样；宽>1512 不缩放。
- 窗口可自由 resize，启动只设宽松 minSize(720×520)。不再强制最大化。

## v0.5.1 — 修复“缩到 980×712 不能再缩”
- 诊断：启动后 SwiftUI 把 NSWindow.minSize/contentMinSize 自动种成了当前恢复窗口大小（日志 before min=(980,712) → after (480,360) 保持）。
- 修复：configureWindowOnLaunch 同时设 `w.minSize` 和 `w.contentMinSize = 480×360`，窗口可以继续往小缩；<1512 时沿用 GeometryReader 等比缩放（和全屏同排版）。

## v0.5.2 — FSFilterMenu 真不透明化（ZStack Rectangle）
- 现场 0.5.1 cua 截图确认：环境套牌类型打开标准模式后还能看到下层“不限奥术之尘” → 之前 `.background(menuBackground)` 没有盖住 ScrollView（浅透）。
- 0.5.2 把 open menu 改为 `ZStack(.topLeading){ Rectangle().fill(menuBackground); ScrollView{ VStack rows } }`，再由外层 frame(宽,高=min(选项*30,360)) / overlay border / clipShape / offset(y:29) 定位 → 不透明矩形作为真实底层。
- 应用于共享组件 FSFilterMenu → 我的套牌/环境套牌/环境套牌类型/统计/排名/卡牌(构造)+其它用它的页面全部生效。

## v0.5.2 (cont.) — 右侧「无回放」只保留 3 个 tab
- 按用户反馈/PDF：**环境套牌、环境套牌类型、卡牌、构筑套牌 四页不需要右侧无回放**。
- mainPageBody：仅 activeTabID ∈ {decks, stats, ranking} 时显示 300pt sidebar + trailing padding；其余 constructed tab 直接 pageBody 全宽。

## v0.5.3 — 下拉“透字”真正原因：行级 zIndex（不是透明度）
- 像素检查 0.5.2：菜单第二行主色 (29,1,22)=#1e0116、选中行 #5f0b47，Rectangle 已画。但“不限奥术之尘”文字画在菜单上 → 是 z-order：zIndex 设在了 FSFilterMenu 子元素上，未能越过父 HStack 的兄弟行（下一行先结束所以后画）。
- 修复：4 个多行筛选页（我的套牌/环境套牌/环境套牌类型/统计数据）给 row1 `.zIndex(3)`、row2 `.zIndex(2)`；容器 zIndex100 仍高于正文 → 行1 菜单覆盖行2，行2 菜单覆盖正文。

## v0.6.0 — 构筑「卡牌」页重做（P62/发现）+ 使用次数后端
- 新增 ConstructedCardLibraryView（Constructed card-library 路由指向它，arena 仍用旧 Reference view）。
- 子 tab：拼装（默认，最新版本专属词条）→ 文本含「拼装」的 13 张 (BE_) 卡 5 列网格（strip HTML <b>）。发现 → 搜索框"搜索卡牌" + 13 职业 chips（所有职业/Deathknight/...）+ "卡牌/使用次数" 表头 + 4470? 6470 张 isStandard||isWild 卡行：cost 方块、名字、卡图、右对齐使用次数；可点击打开卡详情（含"记录使用一次（+1）"）和 contextMenu 记录 +1；表头可排序、搜索、职业筛选。
- 新 `CardUsageBackend`（@MainActor, ObservableObject）：JSON 持久化 Application Support/.../constructed_card_usage.json（counts + processedGames）；`recordUsage(cardID:count:)` 公开接口；`ingestAllLocal()` 从 LocalHistory.games 的 Play 事件（player==me）按 game id 去重累计；loadIfNeeded 启动自动收集。入口已注入 App environment。
- 实测本地历史：35 场 / Play 事件 887 次 / 72 张 distinct → 使用次数展示来自这些计数。
- 依据：用户要求 发现=标准+狂野所有构筑卡、右侧使用次数、交互、后端接口、可自动累计。

## v0.6.1 — 发现页卡图条修好（自建 loader）
- AsyncImage 在发现页多行同时请求时一直 spinner（zerotoheroes 256x URL curl 200 JPEG 却不出图）。
- 新 ConstructedCardArtCache（NSCache + inflight 去重）+ DiscoverArtStrip（URLSession.data，本地 MetaCardArtStore 优先）→ 发现页卡图加载成功（debug 截图确认）。
- 行宽：cost 30 → 名字 → art 165×32 → 使用次数右对齐 80。
- `--card-discover` 在 .task 里再设一次 subTab（@State 初始值没生效问题绕过）。

## v0.6.2 — 右上工具栏 + 发现页行改记牌器同款
- TopTabs right toolbar：`显示/隐藏: Alt+C` + share(三节点 Canvas) + bug(ladybug) + gear + ? + Discord + globe（6 图标，28×30 hit area）。gear=store.select(.general) 原交互不变；share=NSSharingServicePicker(repo URL)；bug=GitHub issues/new；?=README；Discord=discord.gg/firestone；globe=firestoneapp.com；Alt+C 文本点击提示。
- 发现页行改用 tracker 的 `FirestoneDeckCardRow(artID,cost,name,rarity,isLegendary,height:30,onHoverChange:)` → 背景氛围 art + 前层渐隐 banner + cost 方块 + 名字 + 传奇星，跟记牌器一样；内容块固定宽 420 贴在左侧，Spacer 到右对齐使用次数。
- hover 行 → `TrackerCardDetailOverlay(name,cardID,tokenIDs:[])` 512x 大卡悬浮（和记牌器一样），点击仍开详情 sheet，右键 +1。
- 表头「卡牌」通过 ZStack 居中（复制头右侧「使用次数」保留），LazyVStack spacing 4（每行之间一点空隙）。

## v0.6.3 — 发现页悬停/点击详情位置与宽度调整
- 行内 art/卡牌块宽 420 → 210（改窄 1/2），仍靠左。
- 点击行 = pin 同一个 `TrackerCardDetailOverlay`（不再弹 sheet；拼装格仍 sheet）；hover = 临时 same detail。`pinnedCard ?? hoveredCard` 决定 active。
- 详情从 topTrailing 移到对应行右侧：row `.overlay(alignment:.leading)` + `.offset(x: 210+24)` → 行垂直居中对齐详情中部；行 zIndex 100 防被后续行覆盖。
- 点击空白：FSPageScroll `.background(Color.black.opacity(0.0001).contentShape(Rectangle()).onTapGesture{ pinnedCard=nil; hoveredCard=nil })` → 详情消失；再次点击同一行也取消。

## v0.6.4 — 发现行右移 + 悬停放大不被行高裁掉
- 全部发现行 `.padding(.leading, 8)` 右移一小格。
- 行布局 `.padding(.vertical, 4).frame(height: 38)`（FirestoneDeckCardRow 本身 30 → 1.1x =33 有溢出空间）；LazyVStack spacing 4→0（视觉空隙维持 ~8）。
- 保留 zIndex 100；解决“卡牌突显效果被边框遮挡/超不出原边框”。
- v0.6.4 追加：发现行 hover/pin 的 TrackerCardDetailOverlay 在 overlay 里被提议 30pt 高 → HearthstoneCardRender aspectRatio 后缩到极小。修：`.fixedSize()` → 正常 264×400 大卡。

## v0.6.5 — 详情大卡顶部被 ScrollView 裁剪
- cua 实测 0.6.4：详情 fixedSize 已是 264×400、在行右并居中；但第一行详情上半被 ScrollView 顶裁（只从名字开始）。
- 修：发现 FSPageScroll `.allowScrollOverflow()`（macOS14+ scrollClipDisabled，低版本原样）→ 允许详情溢出滚动区/原边框。行 zIndex 100 保留。

## v0.6.6 — 详情改全局 overlay（不裁切）+ hover 恢复 + 点击 forceHover
- 0.6.5 scrollClipDisabled 未解决：详情仍被 ScrollView 顶部裁。
- 方案：discoverList 用 `.coordinateSpace("discoverRoot")` + 每行 GeometryReader Preference(`DiscoverRowFramesKey`) 记录 row rect；详情放**外层 VStack 的 overlay(alignment:.topLeading)**，GeometryReader 里用 `.position(x: 8+210+24+132, y: clamp(rect.midY, 202, H-202))` 固定 264×400 → 永远完整显示（会在顶部时向上覆盖 chips 区，不裁）。
- hover: onHoverChange sets hoveredCard（进入=显示，移走=nil）；click pins pinnedCard（同一行再点取消）；active = pinned ?? hovered。
- `FirestoneDeckCardRow(... forceHover: active)` → 点击（pin）和 hover 一样的凸显（金色描边/放大/光晕）。
- 点击空白：列表背景 .onTapGesture → pinnedCard=nil, hoveredCard=nil。

## v0.6.7 — toolbar 移到客户端右上贴顶
- TopTabs 的 Alt+C/share/bug/gear/?/Discord/globe HStack 从 tabs 同行移出，改挂 TopTabs 的 `.overlay(alignment: .topTrailing)`，+padding top 2 / trailing 24 → 窗口右上贴顶（在 tabs 行上方），tabs 不变。
- 截图确认 /tmp/firestone-topright.png。

## v0.6.8 — 拼装不需要卡牌详情
- 拼装网格里点击卡牌不再打开 ConstructedCardDetail sheet：ForEach 直接 assembleCard(card)（去掉 Button），删除 `@State selectedCard` 与 `.sheet(item:)`。
- 发现页的 hover/pinned `TrackerCardDetailOverlay` 详情保持不变。

## v0.6.9 — 构筑套牌：职业徽章进下拉框 + 首次打开空卡组
- FSFilterMenu 新增可选 `iconProvider: ((String)->NSImage?)?`：选中的值左侧和菜单每个选项左侧都显示 20px/18px 职业徽章；ConstructedDeckbuilder header 用 width170 的 FSFilterMenu + ClassCrestStore.image 替换框外 icon。
- ConstructedDeckbuilderBackend.configure 删掉 initialNames 预填 13 张 → 默认 selected = []; 首次打开 Ongoing (0/30)、左侧无卡牌、Runes —、Wild DK pool 1882（原 1781）/Standard 396（原 350）。
- BackendSelfTest 同步更新 6 条断言（initial total 0、1882、396、返回 DK 空、runes 空、displayRunes 3 空）；SELF TEST PASS。
- 截图 /tmp/firestone-deckbuilder-empty.png。

## v0.7.0 — 环境套牌「所有职业 / 所有类型」多选下拉（按截图）
- 新 ConstructedMetaMultiFilter.swift: MetaMultiFilterMenu（checkbox 复选方框 + 22px 职业徽章 + 中文职业名；可滚动；底部 清除/应用 粉色按钮 82×24；应用才提交 selection）。
- ConstructedMetaBackend 新增 `heroClasses: Set<String>`, `archetypes: Set<String>`（空=所有），filteredRows 用 set 过滤，保留旧 heroClass/archetype 单值兼容 self-test。
- ConstructedMetaViews: 用 MetaMultiFilterMenu 替换 所有职业/所有类型 两个 FSFilterMenu；职业 options 按截图中式顺序（圣骑士/德鲁伊/恶魔猎手/战士/术士/死亡骑士/法师/潜行者/牧师/猎人/萨满祭司），archetype icon 用 row.heroClass 的 ClassCrestStore；menu 400 高；共用 FSFilterMenuCoordinator 互斥。
- 打开时 draft=selection，清除清 draft，应用提交并关闭。

## v0.7.1 — 所有职业菜单宽度与上框对齐
- 像素测量：菜单与上框左缘都 x=109（已对齐）；差的是宽度 260 vs 180。改 heroClass MetaMultiFilterMenu menuWidth=180（=width），右缘也齐。

## v0.7.2 — 环境套牌类型页也改多选下拉
- ResidualViews ConstructedMetaArchetypesLockedView: 所有职业/所有类型 两处 FSFilterMenu → MetaMultiFilterMenu（中文职业顺序 + ClassCrestStore 徽章 + checkbox + 清除/应用；hero menuWidth=180 与上框对齐；archetype menuWidth=360）。
- 加同款 heroClassFilterOptions/archetypeFilterOptions 计算属性；后台复用 heroClasses/archetypes Set 过滤。

## v0.7.3 — 右上 toolbar 略缩小并更右上
- toolbar overlay：scaleEffect(0.9, anchor:.topTrailing)；padding trailing 24→12；top 2→0 并 offset(y:-38) 贴顶（只留一点缝）。
- v0.7.3 实测 offset -38 裁顶（AX Share top30.6 < window top33）→ v0.7.4 改 offset -27，顶边留 ~10pt，不裁切。

## v0.7.5 — 含无回放页：回放栏宽度减半
- `mainPageBody`（decks/stats/ranking）ConstructedReplaySidebar frame width 300→150，pageBody overflow padding(.trailing) 300→150 → 「无回放」和左侧竖线一起左移预留宽度 1/2。

## v0.7.6 — 修正方向：回放栏 300→450（向左移 150 = 原宽度1/2）
- v0.7.5 误解成减半 150；用户澄清“向左移动，即宽度改为450”。sidebar width + trailing padding 都改 450，左侧竖线/无回放文字左移 150。

## v0.7.7 — 删除「对决模式」入口与详情页
- Models.swift: 移除 `AppSection.duels` case、rail 中的 `.duels`、title "Duels"、preferredTab "duels"、整套 duels PageTabs。
- ShellView: 删除 8 个 `store.section == .duels` 详情路由（DuelsLeaderboard/Heroes/Runs/Decks/Treasures/HighWins/Buckets/Deckbuilder）；rail 分隔线 index [5,8,10,11]→[4,7,9,10]；`--section duels` 不再能选中（allCases 无 case）。
- 保留 ProfileMode.duels 统计与 Premium 的 Duels Premium tab（不属于左栏对决模式入口）。

## v0.7.8 — 删除「佣兵模式」入口与详情页
- Models.swift: 移除 AppSection.mercenaries case / rail .mercenaries / title "Mercenaries" / preferredTab "mercenaries" / Mercenaries PageTabs。
- ShellView: 删除 2 个 store.section == .mercenaries 路由（MercenariesProgressionView / MercenariesTeamsView）；rail 分隔 index [4,7,9,10]→[3,6,8,9]。

## v0.7.9 — 左栏 Premium / Account 回到底部贴底
- NavigationRail: ForEach 内 `if section == .premium { Spacer(minLength:0) }` 把最后两个图标推到 VStack 底；删除原先末尾 Spacer；分隔线保持 [3,6,8,9] → 与原软件位置一致（心形 + Account 贴底）。

## v0.7.10 — 左栏图标尺寸/间距/位置修整
- 删掉 LIVE（.streams）rail 项（保留 AppSection.streams case，不再从 rail 可见）。
- Spacer 改在 `.profile` 前 → 底部组：Profile / Premium / Account 贴底（profile 靠近最后 icon）。
- 分隔线 index [3,6,8,9]→[3,6,7,8]；rail 宽 76→84（右竖线右移）；rail icon 30→36；symbol 19→22（login 27→29）；行高 52→56 均匀。

## v0.7.11 — 账户页图标改成 Firestone logo
- Models AppSection.iconAsset: .login → "firestone_logo_no_text"（左栏 Account 图标变成火焰 logo，不再 person.crop.circle.fill；symbol .login 仍存在但 iconAsset 优先）。
- LoginAccountView 顶部 flame.fill symbol → FSIcon(name:"firestone_logo_no_text", size:46)。

## v0.7.13 — ui3 酒馆战棋：8 个中文 tab（第一步）
- Models.battlegrounds tabs：旧13英文 → ui3 8 中文：你的统计概况 / 英雄 / 流派 / 卡牌 / 等级 / 精彩对局 / 排行榜 / 模拟器。
- 新增 meta-comps 流派初版 BGWorkspace.compositions（Powered by Experts/Slyders 两卡；Composition/Rating/Difficulty/Core cards/Add-ons；external.comps 数据）。
- your-stats 文案 Highest Rating / Placement / Net Rating。docs/92 交互审查已写成。

## v0.7.14 — ui3 酒馆战棋 你的统计概况
- BGWorkspace.yourStats 独立视图：3 张统计卡（Highest Rating/Matches/Time played）+ Hero/Placement/Games played/Net Rating/Placement Distribution 表 + 盾牌「暂无记录」空态。
- controls: 你的统计概况 加 英雄·饰品（statsKind）、mode 改 Battlegrounds / Battlegrounds Duos、全局加 补丁 37.2.2 下拉。
- 数据接 BGStore.complete（本地 sqlite + BGGame）、time/mode 过滤、statsKind 饰品当前展示空态。

## v0.7.15 — 英雄头像与边框精确贴合（mask 来自 frame 透明洞）
- 新增 Resources/BGHeroPortraits/_hero_mask.png（Pillow flood-fill `_hero_frame.png` 的 alpha 透明洞 + 1px 膨胀，98×111）。
- BGHeroArtStore.heroMask；BGHeroPortraitView 的 Image 由近似 BGHeroArchShape 裁剪改为 `.mask(heroMask)`，边框 _hero_frame.png 仍 overlay → 像素级贴合，不漏出头像。

## v0.7.16 — your-stats 顶对齐 + 英雄/流派/卡牌/对局 ranks 筛选
- yourStats 外层加 frame(maxWidth/maxHeight:.infinity, alignment:.topLeading)（修切换 tab 后大块顶部空白）。
- 新 @State ranks → All ranks / Top 500 (5700+) / Top 2500 (6700+) / Top 10% (7800+)，在 personal-heroes / meta-comps / meta-cards / perfect-games 显示。
- 英雄页隐藏 time 下拉；搜索占位 Search hero...（ui3 P5）。

## v0.7.17 — your-stats 对齐原版布局
- 根因：yourStats 的 VStack 被父容器垂直居中 → 底部加 Spacer 顶对齐（frame topLeading 保留）。
- 统计卡改宽度 150 + 边框，三张 + 第4张半透明占位（原版有）；padding top6。
- your-stats 去掉 All time 和 Search 输入（ui3 只有 英雄/酒馆战棋/补丁 三个筛选）。

## v0.7.18 — 英雄页列名/列补齐（P5）
- Row 增加 pickRate（external.pickRate）；表头在 Placement 后加 Pick rate(74)。
- 非 personal 列尾补 Net Rating(80)/Games played(80)；Best tribes → Strongest when in Lobby(150)。

## v0.7.19 — 酒馆战棋去英雄原画背景
- BGWorkspace 的 `.background { ZStack { BGHeroArtStore.heroImage(...).scaledToFill().opacity(0.14) + RadialGradient } }` 整段删除 → `.background(FS.background)` (#21141e)，与其它板块统一酒红底。

## v0.7.20 — 酒馆战棋各 tab 筛选条按 ui3 重排
- your-stats: 英雄·饰品 / Battlegrounds / 补丁; heroes: mode / patch / tribes / ranks; comps: patch / ranks / time; cards: patch / cardType(Minions·Spells·Timewarped cards) / tribes / cardTier(1-7) / turns(All turns+1-10) / ranks; rating: mode / patch / Show each match; leaderboard: mode / Europe·Americas·Asia-Pacific; perfect-games: heroes/tribes/cards/comps.
- 新 state: cardType, cardTier, turns, showEachMatch, heroesFilter, cardsFilter, compsFilter；search placeholder 按 tab：Search hero... / Search card... / Search player...。

## v0.7.21 — 卡牌页表格 ui3 化
- BGTable cards：表头只 Card + Impact(120 右对齐)；tier 标题 "Tier N"→"Tavern Tier N"；行 BGRoundArt 40 + 卡名 + "N games" 小字 + 右侧 Impact；移除 cards 的 Games/Avg.Placement 列（仍用于其它 tab）。
- 新增 BGTable.comma 千分位。

## v0.7.22 — 环境套牌/环境套牌类型 卡牌圆片改 BGRoundArt + 稀有度色环
- 新增 MetaCardCircle (MetaArtStores.swift): BGRoundArt(size:32){CardArtView(...)} + Circle().stroke(metaRarityRingColor(rarity),1) → 满铺圆形；不改变外框几何。
- rarity 色：Common→白、Rare→蓝、Free→绿、Epic→紫、Legendary→黄。
- ConstructedMetaViews.metaRow 和 ResidualViews archetype 聚合行两处 `CardArtView.clipShape(Circle).stroke(FS.win...)` → MetaCardCircle；rarity 取 refLib.card(named:card.name)?.rarity。

## v0.7.23 — 等级 Rating 页 ui3
- BGWorkspace.rating: HStack 左 Rating / Matches 小标 + BGSeries 面积图；右 300 宽 Last N replays 面板：评分粉标、BGPortrait、回合数、Watch（打开 replay sheet）/ Copy link（写剪贴板 firestone://bg/<id>）。
- v0.7.20 已有 mode/patch/Show each match 三筛选。

## v0.7.24 — 酒馆战棋 卡牌页 全量卡池目录（版本/种族/星级检索）
- 新增 BGCardCatalogView (BGTable.swift)：数据源 lib.minions（reference_library.json 1913 张，tier/races/isBaconPool/name）；query 搜索名，tribe 用 races→BGStore.tribe 映射过滤，cardTier 数字过滤，patch「全部版本」=全部 1913 /「补丁 37.2.2」=isBaconPool 453。
- statistics 的 meta-cards 改为 BGCardCatalogView(...)；卡片 Impact/Games 从 external.cards 按 id 叠加（缺失显示 – / 0 games）。
- cards controls 的 patch 菜单加「全部版本」；默认仍补丁37.2.2。

## v0.7.25 — 卡牌页按 7 张原型逐项比对
- 子标题：How does this work?（左）+ Last updated 2 hours ago · Total games 886,707（右）。
- 表头 Tavern ↕ | Card ↕ | Impact ↕，行中 Tavern 列留白。
- 分组 Tavern Tier N → 再按种族：Aberration/Beast/Demon/Dragon/...（raceLabel 去复数）；No tribe。
- 每行双圆图（普通 id + 金色 id+"_G"）。
- Tribes 改 MetaMultiFilterMenu 多选（自带 checkbox / Clear / Apply），Tier 也改多选 Set<Int>；turns 仍单选 All turns+1-10；ranks 选项改 All ranks/Top 50% (5700+)/Top 25% (6700+)/Top 10% (7800+)。
- BGCardCatalogView 参数 tribes:Set<String>, tiers:Set<Int>。

## v0.7.26 — 卡牌页接本地对战统计 + Turns 真过滤
- BGCardCatalogView 新参 games:[BGGame], turns:String；localSamples：对每局取所有 round 的 mine card ids 收集 placement，显示 games=local count；impact=basePlacement(所有games) − 该卡avg placement（与旧 BGTable 同法）。
- turnCardIDs：turns!="All turns" 时仅保留该回合出现过的卡。
- external.cards games>0 时优先 external；否则 local。

## v0.7.27 — 排行榜页 ui3 列序
- BGTable leaders：表头 Rank ↕ / Rating ↕ / Name ↕；行 #rank(70) → rating(210) → name；右上 Last updated 3 hours ago；非 leader 的其它 tab 逻辑不变。

## v0.7.28 — 卡牌页去重 + 1–7 星标记
- minions 过滤 m.id.hasSuffix("_G")（普通/金色都曾单独成行重复）；再按 name 去重；双圆仍用 id + _G 图。
- 行前 Tavern 列替换为 ★ × tier（1–7）金色标记。

## v0.7.29 — 卡牌页表头排序交互 + Impact 列左移
- BGCardCatalogView 新 @State sortColumn("Tavern") / sortAscending；点击 Tavern 按钮切换 tier 升降序，点击 Impact 按钮切换 impact 升降序（无 impact 值置底），Card 标题去掉 ↕。
- 列宽：Tavern 70, Card 450, Impact 120 紧跟（左对齐）+ Spacer；行内 name VStack 375 宽用于对齐 Card，Impact 左对齐。

## v0.7.30 — 卡牌行按图：紫盾 tier 徽章 + 单圆图（去金色）
- 去掉 v0.7.28 的 ★×tier 文本和双圆（普通+_G 金）。新增 BGTierShield（purple shield.fill + 金色 tier 数字 1-7）在 Tavern 列；行只留一个 BGRoundArt 普通卡图。
- _G 依旧过滤 + unique by name 去重。

## v0.7.31 — 用官方酒馆战棋 1–7 星徽章资源
- 来源 npm `battlegrounds-card-renderer@1.3.1` → `assets/images/battlegrounds/tavern-tiers/{1..7}.png`（紫盾+金星，129×134）；下载到 Resources/TavernTiers/。
- BGTierArtStore 加载 FSResources.root/TavernTiers/N.png；BGTierShield 改为原版 PNG 34×38，无图 fallback SF shield。

## v0.7.32 — Tier 下拉菜单贴合内容 + 每个选项带官方 1–7 星徽章
- MetaMultiFilterMenu 新增 var menuHeight: CGFloat? = nil；默认 = min(options.count*30+44,400)；Tier 7 项→254 高度，不再空。
- cardTierOptions icon 传 BGTierArtStore.images[tier]（官方紫盾金星 PNG）。

## v0.7.33 — 精彩对局 Perfect Games ui3
- BGWorkspace.perfectGames：games.filter(\.perfect) 按日期(MMM d, yyyy)倒序分组；行 Perfect! + BGPortrait 28 + 英雄名 + BGLineup(26) + Watch（replay sheet）/ Copy link；空 No perfect games yet。
- body perfect-games 分支改 perfectGames。

## v0.7.34 — Card 表头居中 + BG 卡图缓存 + hover/点击并排普通/金色卡面
- 表头 ZStack：Tavern 左(可排序)、Card 全行正中(无箭头)、Impact 右(可排序)；行 Impact 也回右对齐。
- 新 BGMinionCircle：BGRoundArt + ConstructedCardArtCache 缓存加载，替代 AsyncImage（解决部分占位卡图）。
- BGCardCatalogView hoveredMini/pinnedMini；行 onHover/onTapGesture，active 行 overlay BGMinionDetailPair（普通+金色 BGMinionCardFace 各 220×344，verticall center on row）；点空白清 pinned/hover。
- BGMinionCardFace：art 220 + 名称 + refPlainText + ⚔/♥ + tier 星盾；金色用金边+金色渐变。

## v0.7.35 — Impact 全局排序 + tribes 圆形图标
- sortColumn == "Impact" → 扁平全 list 排序（不再 tier/race 分组）；Tavern 排序仍分组。
- cardTribeOptions icon = BGHeroArtStore.tribeImage(t)（No tribe nil）。
- MetaMultiFilterMenu option 图：24px scaledToFill + clipShape(Circle())，行高31 + 底分隔线。

## v0.7.36 — 官方完整卡面详情（普通+金色）+ 详情左移 + 点空白消失
- BGMinionDetailPair .task: hsbg.cards/api/v1/cards?q=<中文名> → data first minion → image/imageGold → https://hsbg.cards + path 官方完整卡面 webp (220 宽 each)，失败回退 BGMinionCardFace。
- detail padding(.trailing) 8→360（向左靠近圆形头像）；背景清除色 0.0001→0.001。
- patch 文案全局改英文 Patch 37.2.2；cards 菜单加 Past 30 days / Past 7 days / Past 3 days / This season（保留 全部版本）。

## v0.7.37 — tribes 下拉去掉 No tribe 空图行
- cardTribeOptions 只剩 11 项（Aberrations…Undead），与 Resources/BGTribeIcons 的 11 个 jpg 一一对应核对无缺；消除无图空白行。


## v0.7.38 — 金色=三连确认
- hover 右卡沿用 hsbg.cards imageGold（三连卡面，攻击/血量翻倍）；fallback 自绘金色卡面也按 ×2 攻击/生命显示。

## v0.7.39 — BG 卡牌详情按构筑 TrackerCardDetailOverlay 样式
- hsbg.cards API 加 locale=zh-cn → 中文官方完整卡面 (locales/zh-cn/...webp)。
- BGMinionDetailPair 官方普通+三连图各 264 宽，spacing4+padding4+shadow（同构筑详情），弃掉 220 宽无阴影的自绘框；失败仍回退 BGMinionCardFace。

## v0.7.40 — 官图加载时不露自绘 fallback；详情放大 264→340
- BGMinionDetailPair nil 时改 ProgressView（width 684 height 440），不再显示 BGMinionCardFace。官方图 340 宽 x2。

## v0.7.41 — 卡牌详情原图尺寸 512×672（不受行限制）
- BGMinionDetailPair 官方普通/三连图各 .frame(width:512,height:672) + fixedSize 并排 1028 宽；加载 Progress 1028×672。

## v0.7.42 — tribes 下拉种族图标放大 24→40
- MetaMultiFilterMenu 新增 iconSize=24 (default), rowHeight=max(31,iconSize+8)；auto menuHeight=options.count*rowHeight+44（去 400 cap）。
- cardTribes 调用 iconSize:40, menuWidth 210→220 → 行高48，菜单 11×48+44=572；仅 tribes，其它菜单不变。

## v0.7.43 — 英雄页 All tribes 同款多选 + 详情半大/不裁顶
- BGWorkspace @State heroTribes:Set<String>；games 的 tribe 过滤：personal-heroes 时用 heroTribes（any）而不是 tribe 单值。
- 英雄页 tribe 控件 FSFilterMenu → MetaMultiFilterMenu(selection:$heroTribes, options:cardTribeOptions, menuWidth:220, iconSize:40)（前图后文字/checkbox/清除应用）。
- BGMinionDetailPair 官方图 512×672 → 256×336（半大），Progress 516×336；row overlay 用 GeometryReader global midY，shift=max(0,80-(midY-168)) 顶部 clamp 不裁顶。

## v0.7.44 — tribes 图标回退原版 24pt
- 0.7.42 的 iconSize:40/menuWidth220 过大 → card & hero 两处都回 default 24pt/row31/menu 11*31+44=385，menuWidth 210。

## v0.7.45 — 详情行垂直居中 + 右移不挡图标/文字
- 去掉 v0.7.43 GeometryReader top-shift；回到 overlay(alignment:.trailing) 默认垂直中心 → 被对应行上下平分。
- padding(.trailing) 360→240，516 宽详情右移，左缘在 name 列(~485)之后。

## v0.7.46 — tribe 下拉图标用 BGRoundArt 放大裁剪撑满圆
- BGTribeIcons 256×256 四角纯白 → Image scaledToFill+Circle 仍白边；改用 BGRoundArt(size:iconSize){Image.scaledToFill}（scale1.3 + mask 0.88）填满圆。

## v0.7.47 — 详情恢复顶部 clamp + 左移一张卡
- 0.7.45 去掉 GeometryReader shift 后顶部又裁切 → 恢复 shift=max(0,80-(midY-168))。
- trailing 240→496（左移 256=一张卡宽）。

## v0.7.48 — 详情 trailing 496→340 刚好贴文本右
- 计算：text column end≈605 design；detail width 524 → trailing 340 ⇒ left 604（不遮文字，紧贴）。保留顶部 clamp shift。

## v0.7.49 — 修 GeometryReader 对齐：详情回红框（右对齐）
- 0.7.47 加 GeometryReader 后 overlay alignment .trailing 失效，内容 left 对齐 → 挡住左侧。
- 在 GeometryReader 内加 .frame(width:geo.size.width,height:geo.size.height,alignment:.trailing)（垂直仍 center），trailing 340 生效、回红框。

## v0.7.50 — 详情再缩小一点
- 每张官方卡面 256×336 → 220×288；Progress 452×288；trailing 340→380 保持中心；clamp 半高 168→148。

## v0.7.51 — 允许详情溢出上框：去 clamp shift + scrollClipDisabled
- 去掉 0.7.47 的 GeometryReader top-shift；详情在行内按垂直中心对齐（可超出上框）。
- BGCardCatalogView FSPageScroll 后加 .bgScrollClipDisabled()（macOS14+ scrollClipDisabled(true) 本地 helper），允许 overflow list clip。

## v0.7.52 — BG 详情改独立 NSPanel，可越主窗口外框
- BGMinionDetailPanel.shared: borderless nonactivating NSPanel level floating; show(card,midY global) → x=main.maxX−380*scale−452*scale, y=screenH−midY−296*scale/2; 按 main.width/1512 scale 缩放 NSHostingView；行 overlay GeometryReader onAppear/show,onDisappear/hide。
- 去 SwiftUI inline overlay，由 NSPanel 渲染 BGMinionDetailPair（官方中文普通+三连 220×288 design）。

## v0.7.53 — 详情浮窗碰屏幕底框时上移
- BGMinionDetailPanel.show: y0 按行 midY 居中后，clamp 到屏幕 visibleFrame.minY ... maxY−height；碰底框整体上移，仍可越主窗口外框。

## v0.7.54 — 详情底框 margin 10pt
- y clamp: min(max(y0, visible.minY+10), max(visible.minY+10, visible.maxY−height−10))；碰底框时候详情的底边在边框上方 10pt。

## v0.7.55 — 撤 NSPanel，详情只收在 app 窗口内
- 外框 = app 窗口外框。BGMinionDetailPanel.show 调用移除 → 回到 SwiftUI overlay。
- GeometryReader 读 row midY；用 NSApp window frame 转 SwiftUI global top/bottom，clamp center 在 [top+148+10, bottom−148−10]，bottom 边距框10pt；默认仍行中心。

## v0.7.56 — 表头层级：下拉/滚动时不遮，详情时可遮
- info HStack + Tavern/Card/Impact ZStack 加 background(FS.background) + zIndex20；FSPageScroll zIndex = detail active ? 30 : 0。
- 解决 scrollClipDisabled 行内容溢出盖住表头；只有 hover/pin 卡牌详情时滚动层可越表头。

## v0.7.57 — 表头恒在滚动层上 + 详情 clamp 到 scrollFrame
- 去掉 detail-active 的 scroll zIndex 条件（hover 残留会挡表头）；表头 z20 恒定上。
- 加 BGScrollFrameKey PreferenceKey 量 FSPageScroll global frame → 详情 center clamp 到 scrollFrame ±(148+10)，不越表头，不复盖。

## v0.7.58 — 详情提升到顶层 overlay（能盖表头，行不能）
- cardRow 不再渲染详情，只用 GeometryReader 在 onAppear 记录 detailMidY（.named("cardRoot") 坐标）。
- BGCardCatalogView VStack 加 .coordinateSpace(name:"cardRoot") + .overlay(alignment:.topLeading) GeometryReader：active 时 BGMinionDetailPair(452×296).position(x: width−380−226, y: clamp(detailMidY,158,height−158)) → 层级高于表头。
- 表头 z20 恒在上，滚动行 z0 不再盖表头；详情 overlay 可盖表头。

## v0.7.59 — 我的套牌 所有分段 / 所有回放 下拉文字显示全
- 两处 FSFilterMenu width u*0.087 → u*0.115（侧栏 450 后 u 变小导致 所... 截断），其余 filter 宽度不变。

## v0.7.60 — 修顶层详情永远 loading
- 0.7.58 顶层 overlay 复用同一 BGMinionDetailPair；@State tried=true 早退导致换卡不再请求 → 永久 spinner。
- 删 tried；task(id:card.name) 开头 normal=nil;golden=nil，再请求。

## v0.7.61 — 构筑套牌三步流：模式→职业→构筑
- ConstructedDeckbuilderView @State step=0 (模式) →1(职业)→2(构筑)。
- step0: 选择模式 / 或 导入套牌；Standard/Wild 两个 210 大图标；ModeIcons 新增 Mode_Standard_Gryphon.png + Mode_Wild.png（HearthSim hs-icons 官方）。
- step1: 选择职业（返回模式）：4/3/4 三行 11 职业 ClassCrestStore 大图；点击 backend.selectHeroClass → step2。
- step2: 原构建器；标题 Build your Deck → 构筑套牌，class FSFilterMenu 变 class crest 按钮（点击回 step1）。

## v0.7.62 — 标准/狂野模式图标换官方彩色徽章
- HearthSim 的 Mode_Wild/Gryphon 是黑色剪影 → 换 wiki.gg：Standard = Year_of_the_Scarab.png (596×664 gold scarab badge), Wild = Wild_icon_large.png (311×378 stone infinity badge)。代码 Standard 改引 Mode_Standard_Scarab。

## v0.7.63 — 模式选择布局美化
- 两个 modeChoice 改 HStack(spacing:0) 各 .frame(maxWidth:.infinity)（padding.horizontal80）→ 中心约 25%/75% 与原版一致；icon 210→230，VStack spacing 22→26。

## v0.7.64 — 职业选择页显示已选模式徽章，点击返回
- classSelection header: 去 chevron，右加 Button{modeIcon(chosenMode=="Standard" ? Scarab : Wild)} 30×30，点击 step=0 回模式层。

## v0.7.65 — ui4 第1页 Arena My Runs
- Arena tabs：Card Stats→Cards，删 Card Library → 5 tabs 对齐 ui4。
- DraftRun.patch:String? 接口；DraftBook.start 新建本地 run 写 patch "Patch 37.2.2"。
- ArenaRunsBackend: arenaType("Underground Arena" default; All Arena/Underground Arena/Arena/Arena Legacy), patchFilter(All time/Patch 37.2.2/Current season/Past 7 days/Past 3 days), useClassIcons；RunRow mode/patch/season。
- ArenaRunsView：筛选行 arena/patch/class + Use class icons toggle；空态 key 图标+Nothing here yet+Start playing Arena…；右侧 Stats overview（有数据才显示真实 runs/winrate，无数据留空）；Start local season 放侧栏底部。

## v0.7.67 — ui4 第3页 Arena My Stats（真数据）
- ArenaStatsBackend 去 Mock 默认：从 ArenaStore.book 的 runs/games 计算 11 职业行（runs/winsPerRun/gamesPlayed/winrate），无数据 0 行；winrateFirst/coin/time 无数据接口保留显示 –；leaderboardAverage nil → –。
- ArenaStatsView：arena/patch 筛选 + Use class icons + 右侧 Show as %；6 张统计卡（Leaderboard avg/Gold/Dust/Pack/Ticket/Match time）；表头 8 列同 ui4；去掉 Total 行；启用 useClassIcons 行用 ClassCrestStore。
- self-test mock 断言改 ArenaStatsBackend(fixtures:true)。

## v0.7.68 — ui4 第4页 Arena Class Tier List
- ArenaTierListBackend 去 Mock 默认：从 ArenaStore.book 真 runs/games 算 winrate/games，按 winrate 排名分 Tier A/B/C，winsProfile = run.wins 0..12 分布；How to play 接口 howToPlay:String? 留空。
- UI 筛选 arena/patch/useClassIcons；Last updated just now · Total games 真值；列 Name/Winrate/Wins profile/How to play；profile bar normalize。
- self-test tier 改 fixtures:true。

## v0.7.69 — ui4 第6页 Arena Cards Stats
- ArenaCardStatsBackend 去 Mock 默认：ArenaStore.book picked/offered/games/draws 真算；deckWR/drawnWR/pickRate6/pickRate/Total games/Total offered；Mulligan WR/Kept% 留 nil → –；attachCards 填 name/cost/cardClass/cardType；totalGames/totalCardsDrafted。
- ArenaCardStatsView：筛选 arena/patch/class/card class/card type + Advanced stats + Use class icons + Search; subtab Stats/Assemble/Discover/Legendaries（非 Stats 空占位）；9 列排序表头；Last updated just now 真 counts。
- self-test arenaCards 改 fixtures:true。

## v0.7.70 — ui4 第8页 card class 菜单修正
- cardClassOptions: ["All card classes","Only neutral","Exclude neutral"]（之前误用职业列表）；filter 按 Only neutral=>Neutral / Exclude neutral=>非 Neutral。

## v0.7.71 — Card Library 用官方中文完整卡面 + Arena 5 tab 真正生效 + 职业图标默认
- ReferenceCardLibraryView cardTile → HearthstoneCardRender(256x) 官方 zhCN 完整卡面；cardDetail 同样 512x 330 宽；去掉自绘渐变卡面。
- Models Arena tabs 最终改为 5：My Runs/My Stats/Class Tier List/Cards(card-stats)/High-win runs（0.7.65 替换因文本不匹配未生效，此次修复）；Card Library tab 移除。
- ArenaRuns/Stats/TierList/CardStats useClassIcons 默认 true → 每职业显示 ClassCrestStore 对应徽章。

## v0.7.72 — Arena Cards Stats 行加卡图（记牌器 FirestoneDeckCardRow）
- row 加 rarity；Name 列改用 FirestoneDeckCardRow(artID: id, cost, name, count:1, isLegendary, rarity, height:30, compactArena:true) → 费用+卡名+DeckbuilderTileBanner 卡图缩略背景（与记牌器一致）。

## v0.7.73 — Arena run first-card 圆图撑满
- ArenaRunsViews 展开 run: first card 的 CardArtView 28×28 clipShape(Circle) → BGRoundArt(size:28){CardArtView}（1.3 zoom + 0.88 mask）去掉竖图两侧白边。

## v0.7.74 — ui4 第10页 Arena Cards → Legendaries（传说团队）
- 新 ArenaLegendariesBackend：拉 static.zerotoheroes.com/api/arena/stats/legendary-buckets/{arena-underground|arena}/{last-patch|past-7|past-3|current-season|past-20}.gz.json?v=1；按 playerClass ALL / class 过滤。
- rows: legendaryCardId 中文名/cost/type + packageCardIds (COMES WITH 3 张) + offered/picked/offeredHighWins/pickedHighWins/totalWinsWhenPicked → Pick rate/PR6+/Avg wins。
- ArenaCardStatsView 的 Legendaries 子页：3 列 legend card、Hide low data、Sort(Offered/Pick rate/Average wins)、legendary picks · legendaries 信息行；数据异步加载。

## v0.7.75 — Legendaries 卡按原软件样式
- 左圆形 BGRoundArt(74) + 蓝费用圆章；卡名金色 + 中文类型（随从/法术/武器/地标）+ class crest；
- 「包含」3 条用 FirestoneDeckCardRow(compactArena, height26) 做费用+卡名+横条卡图；
- 底部 4 指标改中文「出现次数 / 选取率 / 6+胜选取率 / 平均胜场（x.xx/12）」，百分比用 ArenaMetricColor.rate 高低绿红。

## v0.7.76 — Legendaries 包含行卡图 full-bleed（超出内边框）
- comes with 行不用 FirestoneDeckCardRow（hover 边框/裁切线）；改 legendPackageRow: DeckbuilderTileBanner(maxWidth) + 暗渐变 + 费用章 + 名；VStack padding.horizontal -14 使卡图铺到卡片边框，外层 clipShape(rounded4) 裁圆角；去掉最上边那条线。

## v0.7.77 — Legendaries 部分头像空白修复
- 传说圆图由 AsyncImage(CardArtView) 改 ArenaLegendaryCircle：共享 ConstructedCardArtCache.load（inflight 去重 + cache）→ 加载；失败 fallback 官方 art.hearthstonejson.com/v1/256x/{id}.webp。

## v0.7.78 — Legendaries hover/点击详情 + 原版高亮 + 费用章 rarity 配色
- legendDetailID state; legend 顶级 HStack + 每条 package onHover 进入显示官方 zhCN HearthstoneCardRender(512x, 264w) 右侧 overlay；离开消失；onTapGesture 也可高亮/显示。
- package 行 hover/active: scale1.05、白边、白 glow、zIndex；动画。
- 费用章颜色改回 firestoneManaCostBackground/Foreground(card.rarity)（原 firestone 稀有度配色）。

## v0.7.79 — Legendaries 单行高亮/可超框/详情贴右
- legendActiveKey (row.id#idx) 区分重复 package；只高亮 hover 的这张。legendDetailID 供详情卡 id。
- 去掉 legendCard 外层 clipShape → hover/shrink 可超框。
- detail 改 legendDetailInline：在 active 行的 .overlay(alignment:.leading) 用 GeometryReader 定位到 g.size.width+12 (264宽，垂直取 max(mid,132))，贴在原卡右边 12pt；去掉全局 trailing overlay。

## v0.7.80 — Legendaries 详情原大小 512
- legendDetailInline HearthstoneCardRender(512x).frame(width 264→512)，position x +12+256，y max(mid,388)。

## v0.7.81 — Legendaries hover 行盖住竖线（边框）
- legendCard 原先 .overlay(stroke) 在内容之上 → 放大行会被竖边框压住；改 .background(ZStack fill+stroke) 让边框在内容背后。
- ForEach legendCard 加 zIndex：legendActiveKey == main cid 或 hasPrefix(row.id+"#") → 10，压住相邻列。

## v0.7.82 — Legendaries 512 详情改顶层 overlay（PreferenceKey anchor）
- 局部 overlay 的 GeometryReader 可能被压/裁导致详情小；active 行现在用 LegendDetailAnchorKey 记 global frame，legendariesView 顶层 overlay 用 512 HearthstoneCardRender，按 anchor.maxX+12、anchor.midY 定位。
- legendDetailAnchor state + onPreferenceChange；局部 legendDetailInline 只发 preference。

## v0.7.83 — 最左一栏 hover 行再突出
- legendPackageRow active: scaleEffect 1.05→1.08 + offset(x:-4)；zIndex/边框 behind 保留。

## v0.7.84 — 详情顶层盖字 + 256 宽
- detail overlay 从 legendariesView 移到 ArenaCardStatsView root（filter zIndex100 之上）；512→256 宽，x = anchor.maxX +12+128，y clamp 在 root 内。

## v0.7.85 — 最左列 hover 越框（ScrollView clip buffer）
- 原因：最左列卡片左缘正好是 FSPageScroll clip 边界，1.08 放大/-4 offset 被 ScrollView 裁掉。
- LazyVGrid 加 .padding(.horizontal, 24) → 边界留 24pt，hover 缩放可以越出 card border。

## v0.7.86 — Arena Cards subtab 删 Assemble
- ArenaCardStatsView subTabs: ["Stats","Assemble","Discover","Legendaries"] → ["Stats","Discover","Legendaries"]；Discover/Legendaries 左移到 Stats 后。

## v0.7.87 — Arena Cards → Discover 套用构筑发现页
- 新增 arenaDiscoverList/Row：同构造卡牌发现页（搜索、职业 chips、卡牌/使用次数排序、FirestoneDeckCardRow、hover/pin TrackerCardDetailOverlay 512）。
- 卡池 = library.cards.filter(\.isArena) 官方竞技场全部（1181）。
- @EnvironmentObject usage: CardUsageBackend; ArenaDiscoverRowFramesKey; discover state。

## v0.7.88 — 缺名 package 用官方 zhCN HearthstoneJSON 兜底
- ArenaLegendariesBackend officialCards: [id: ArenaOfficialCard] (id,name,cost,rarity,type)；load 时若有 id 不在 refLib 则 fetch api.hearthstonejson.com/v1/latest/zhCN/cards.collectible.json 一次。
- 缺名 legendary row 的 name/cost/type 用 official 重算；legendPackageRow cname/ccost/crarity = library ?? official ?? fallback。

## v0.7.89 — zhCN 官方数据优先
- 不再只在 missing 时拉：ArenaLegendariesBackend 每次加载 buckets 后都会 loadOfficialCards()（zhCN HearthstoneJSON）。
- row name/cost/type 以 official 覆盖 refLib；legendPackageRow cname/ccost/crarity = official ?? library ?? fallback。

## v0.7.90 — Match stats 改为 1-3 图样式，删 XP Graph
- Models profile tabs 只留 Match stats；ProfileView else 改 EmptyView（XP Graph tab 删除）。
- MatchStatsView HStack 过滤 Duels 模式卡 → 3 张（Ranked/Arena/Battlegrounds），frame(maxWidth:660) 居中。

## v0.7.91 — Replays 列表图1样式
- ReplaysBackend: heroQuery/opponentQuery 搜索；gameModeOptions 扩 All game modes/Ranked/Casual/Friendly/Arena/Battlegrounds/Duels。
- ReplaysListView: gameMode 筛选 + Search hero + Search opponent + Use class icons；官方 ClassCrestStore 职业图标；row 加 Copy link（NSPasteboard firestone://replay/<id>）；dateGroup "Dec 22, 2026" 格式。

## v0.7.92 — Match stats 真实数据 + BG 英雄头像
- 新 ProfileMatchStatsProviding (snapshot) + LocalProfileMatchStatsProvider：LocalHistory GT_RANKED → Ranked rows; ArenaStore.book.runs → Arena; BGStore.complete → BG（按 hero 统计 Top1/Top4, matches count, winrate=top4%）。
- ProfileMatchStatsBackend(fixtures:false 默认) 订阅 LocalHistory.$games / ArenaStore.$book / BGStore.$games 自动 rebuild；模式只将 [ranked, arena, battlegrounds] 供 UI 过滤。以后可替换 provider 为云端。
- statsRowIcon BG: BGHeroArtStore.heroImage(heroID: row.id) 圆图；row 名 refLib.bgName(row.id)。
- 自测 ProfileMatchStatsBackend(fixtures:true) 保留旧 mock 断言。

## v0.7.93 — Arena High-win runs 圆形改官方职业徽章
- runRow 的头像由字母渐变圆 → ClassCrestStore.image(run.heroClass) 34×34 圆图（fallback 保留）。

## v0.7.94 — Arena High-win runs 接真实本地数据
- ArenaHighWinsBackend(fixtures:false) 从 ArenaStore.book.runs 取 wins>=11，按 created 降序；dateGroup = 当前首行日期；订阅 $book。
- selectedDraftRun 暴露真 DraftRun；View groupedDeck 用 selectedDraftRun.cards + refLib 解析 name/cost；draftPicksPanel 用 DraftRun.picks offered/selected 构造 realPickRows；artID=group.id。
- self-test high-win 改 fixtures:true 保留原 mock 断言。

## v0.7.95 — 删 replays 的 Match details tab
- Models replay tabs: 只剩 [Replays]；ShellView replays 只 route list。
- ReplaysBackend showingDetail; watch(record) 设 true → ReplaysListView body 内切 ReplayMatchDetailsView；backToList 设 false。删 watch 里的 tab 切换。

## v0.7.96 — Replays 列表按模式（Standard/Wild/Arena/Battlegrounds/Brawl）呈现
- ReplayRecord: rankName/stars/isFirst/arenaWins/bgAfter/bgDelta/bgPlacement/bgBoard/bgHero。
- ReplaysBackend.rebuild: LocalHistory(record) + ArenaStore.book.runs(arena-*) + BGStore.complete(bg-*), 订阅三源。
- gameModeOptions = All game modes/Standard/Wild/Arena/Battlegrounds/Brawl; LocalGame record gameMode=deck.format (standard/wild), rankName/stars/isFirst 写入。
- 行: 构造/竞技 : 段位徽章+3星、HeroPortraitStore 双方英雄头像、VS、幸运币(后手)、duration min、Watch/Copy；Arena 用 rosette+win count；BG: bgAfter 分数、BGHeroArtStore 英雄圆图、名次、bgBoard 7 个 BGRoundArt、bgDelta、时长、Watch。

## v0.7.97 — Replays Use class icons 开关
- constructedReplayRow 的 player/opponent 头像改 replayHeroIcon：backend.useClassIcons==true → ClassCrestStore 职业徽章；false → HeroPortraitStore 英雄皮肤头像。BG 行保持 BGHeroArtStore 英雄头像。

## v0.7.98 — 英雄头像去圆框，幸运币用 GAME_005 官方图
- heroPortrait / replayHeroIcon 去掉 Circle().stroke overlay；保留圆形裁切。BG 头像仍自带描边？(BGHero still stroke; 未指定)
- coinIcon(second) → ClassicCoinView: ConstructedCardArtCache load("GAME_005") 256x 官方幸运币原画，22×22 Circle clip。

## v0.7.99 — Replays all modes 按 playedAt 日期排序
- ReplayRecord.playedAt: Date；LocalGame.started / Arena run.created / BG g.start；filteredRecords.sort { playedAt > }；dateGroups 由排序后列表生成。

## v0.8.0 — Replays 标准/狂野段位改官方徽章图
- Resources/RankIcons/{bronze,silver,gold,platinum,diamond,legend}.png（从官方段位截图裁切）；RankMedalStore.image(rankName) 中/英匹配；rankBadge 用 36×26 image + stars 3 星行（record.stars）。Arena 保持 rosette 胜场。

## v0.8.1 — 段位徽章放大 +底部段位数字；BG 分数盾形底
- rankBadge medal 36×26→46×34，overlay bottom Text(rankLevel(rankName)) 13pt white shadow。
- BG rating: shield.fill 32 + 12pt white number。

## v0.8.2 — ArenaDraft overlay 克苏恩圆图撑满 + Replay 竞技场胜场官方徽章
- ArenaDraftViews.history first card: CardArtView.clipShape(Circle()) → BGRoundArt(size:19){CardArtView}。
- Replays rankBadge Arena: AsyncImage zerotoheroes deck/ranks/arena/arena{w}wins.png (0-12)，fallback rosette。

## v0.8.3 — Counters 面板卡图改 BGRoundArt 撑满圆
- TrackerGlobalEffectPanel.effectRow: CardArtView 32 roundedrect → BGRoundArt(size:32){CardArtView} + circle stroke；布洛克斯加等 Counter 行统一。

## v0.8.4 — 圆形 counter card art 改 BGRoundArt 撑满
- TrackerKnownCounterWidget counter.cardID: CardArtView 58 clipCircle → BGRoundArt(size:58){CardArtView}（1/0 圆形 overlay 计数）。

## v0.8.5 — 对手手牌 overlay 幸运币
- OpponentHandEntry.isCoin:+ at opponentHand map & append (entity.card == GAME_005)。
- OpponentHandBadges: isCoin == true → ClassicCoinView(size: diameter) 代替 M 圆；else 原 M/round 标。
- ClassicCoinView size 参数化 (default22)。

## v0.8.6 — 起手换牌/选套牌阶段卡名优先官方 zhCN 数据库
- 新增 OfficialCardCatalog.shared：拉 https://api.hearthstonejson.com/v1/latest/zhCN/cards.collectible.json → [id:ArenaOfficialCard] published。
- OpeningGuide @ObservedObject official；row cardName = official.name(id) ?? catalog?.name ?? id; cost 同 fallback。

## v0.8.7 — 所有 overlay/记牌/客户端卡名优先官方 zhCN
- Resources/OfficialCardsZhCN.json (8342 官方 collectible zhCN) 随包；OfficialCardCatalog.init 同步读取→byID，后台 latest 更新。
- LiveOverlay: DeckCard(2处), globalName, TrackerCardSeed(zone/e.card) 优先 official.name；OpeningGuide official。
- ArenaDraftViews (sort/firestone row/help/first), ArenaHighWinsViews (deck/pick), ArenaRunsViews, ArenaCardStatsBackend, ReplaysViews 名字 official 优先。

## v0.8.8 — Official zhCN all-cards tokens（TIME_020t2）
- 新增 Resources/OfficialAllCardsZhCN.json（36803 条 all cards 精简 id/name/cost/rarity/type）；OfficialCardCatalog 合并 all + collectible 并网络刷新 all/collectible。
- TIME_020t2 → 第一道阿古斯传送门。

## v0.8.9 — 全量 zhCN 卡名统一覆盖客户端卡行
- FirestoneDeckCardRow displayName = OfficialCardCatalog.shared.name(artID) ?? name → 一处覆盖所有客户端/记牌卡行。
- ArenaLegendaries loadOfficialCards 改用 OfficialCardCatalog.shared.byID（全量 tokens）；ArenaCardStatsViews cname official 优先。

## v0.9.0 — BG 开局页 Session Recap overlay 可移动
- BGWindows.show recap 调用补 move: true（对应 OverlayPanel freeMove）；其余 overlay 原本已有（pool/APM）。

## v0.9.1 — 酒馆战棋阵容卡图铺满椭圆

- 基于 v0.9.0，保留 Session Recap 的拖动与位置设置。悬停查看对局详情时，随从原画等比放大并居中裁切，让原图两侧的白边落在椭圆外。
- 对手悬停、战斗记录、历史阵容和模拟器共用同一个随从组件。保留椭圆尺寸、间距、金色边框、嘲讽描边和圣盾光效。小尺寸下的攻击力和生命值会缩小以保持单行。
- 使用七随从阵容检查了 26、29、34、35、44、60、62 点宽度的渲染效果，左右边缘均未观察到原图白边。

## v0.9.2 — 战棋阵容、回合与 Replays

- Last warbands 显示英雄头像、名次和右侧阵容。正六边形种族、酒馆星级徽章及各等级升本悬停同步更新。
- 识别战棋评分、单场加减分和名次。回放列表区分构筑段位与战棋赛前分。
- 战棋对局内各阶段均可手动重连，恢复同局回合与历史。详见[本版说明与限制](93-BG-REPLAYS-0.9.2.md)。

## v0.9.3 — BGPiece 椭圆遮罩调整
- BGComponents.BGPiece: old artSide size/0.68 + clip Ellipse → ZStack Ellipse 底 + CardArtView(size*1.18) scaleEffect(1.3).mask(Ellipse().scaleEffect(0.88)) → full bleed oval art。

## v0.9.4 — 战棋阵容与详情图裁切

- 在 Last warbands 的名次右侧查看该场最后记录的阵容。按原站位显示最多七个随从，重复卡分别保留，展开可读攻血。
- v0.9.3 的内缩遮罩会在大图顶端露出底色，左右超出描边。现先放大原画，再沿最终椭圆裁切，攻血和状态边框单独绘制。使用同一阵容对照检查了紧凑行和详情图。
- 延续 [v0.9.2 的评分、回合恢复、升本及回放功能](93-BG-REPLAYS-0.9.2.md)。

## v0.9.8 — BG 重连偶发失败修复
- BGReturnGate.required 固定 1（原 min(2, baseline) 会因重连后只有 1 条 ESTABLISHED 连接而永不确认）。
- click 移除 failedGame 永久拦截；超时/失败后 blockedSegment=nil，可再次点击重试（retryAfter 冷却仍在）。
- 等待上限 100→160 ticks (50s→80s)。
- login.ready == nil 不再视为未登录（仅明确 false 阻塞）；超时反馈条件同步。
- OverlayChecks gate 断言改为 connections=0 失败→1 通过。

## v0.9.9 — 断线后「请重新启动」对话框自动处理
- BGReconnect: 检测 FATAL_ERROR/LOGIN 或每 8 tick OCR 屏幕「重新启动/restart」提示 → 发 Return 确定 → terminate + NSWorkspace.openApplication 重启炉石 → 新 pid 重置 started/gate 继续等回桌（总 320 ticks）。
- 新增 restartPromptVisible() (DeckSelectOCR.captureWindow + VNRecognizeTextRequest) 和 relaunchAfterDisconnect()。

## v0.9.10 — Firestone 公开大数据：构筑 Meta 自动刷新 + Mulligan 留牌统计
- ConstructedMetaBackend: refreshFromFirestone() 拉 standard/wild legend last-patch overview-from-hourly.gz.json → group archetypeId/top20 → MetaDeckSnapshot（core/added/removed/Cards + dust + winrate），写 constructed_meta_cache.json，6h stale 自动刷新，source firestone-live。
- 新 FirestoneMulliganBackend: 拉 constructed/stats/archetypes/{format}/legend/last-patch/mulligan-{class}.gz.json；按 deck.cards 重叠 coreCards 选 archetype；keepRate=keptInMulligan/drawnBeforeMulligan*100; impact=(inHandAfterMulliganThenWin/inHandAfterMulligan−winrate)*100；OpeningGuide 默认 scope 时优先 Firestone rates，表头显示 Firestone N 场、来源标注。

## v0.9.11 — 投降后大厅积分结算修复
- BGWindows stage: ended & conceded & placement==nil → "lobby" (原 result，投降无结算画面 OCR 读错数据)。
- BGStore.lobbyScore guard: 允许 pendingSettlement != nil 时在 lastScene GAMEPLAY 也接受大厅分数（投降后 LoadingScreen 可能仍 GAMEPLAY）。

## v0.9.12 — 拔线后「正在重新连接」卡住自动重启
- BGReconnect: prompt OCR 不再要求 !connected（日志 scene=GAMEPLAY 但客户端仍卡 reconnect dialog）。
- restartPromptVisible 加 正在重新连接 / 退出游戏 / reconnecting 关键词 → 走 Return + terminate + relaunch。

## v0.9.13 — 帮助选择的数据：BG 卡牌平均排名 + Arena 选牌率/影响
- BGStatsFeed.fetch Firestone 源追加 card-stats endpoint；averagePlacement → Stat.average；averagePlacementOther − averagePlacement → Stat.impact；BGCardCatalogView 行显示「平均排名 X.XX」。
- ArenaCardStatsBackend.loadFirestoneStatsIfNeeded: /api/arena/stats/draft/{mode}/{time}/{context}.gz.json?v=6；pickRate=picked/offered, pickRate6Plus=statsByWins[6 or 3], pickDelta=high−rate。再拉 /cards/... 填 drawnWR/deckWR/mulliganWR/keptPct/totalGames。Stats subtab task 调用。

## v0.9.14 — 同局第二次拔线重连修复
- click: current = BGStore.live ?? LiveOverlay.state.battleground；disconnect 验证去掉 raw.segmentID == frame.segmentID 严格相等。
- success 分支彻底 reset：blockedSegment=nil, failedGame=nil, retryAfter=Date()。

## v0.9.15 — 决赛胜率 overlay 不显示
- BGWindows odds valid: 去掉 rounds.last.id 与 turn/visibleTurn 的严格条件，改为 !game.rounds.isEmpty && !game.ended → 决赛阶段显示 store.odds。
