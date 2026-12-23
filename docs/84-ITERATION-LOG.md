# Firestone v0.3.x 迭代记录

> 整理日期：2026-12-21（Asia/Hong_Kong）
> 范围：v0.3.0 → v0.7.3（重点是本轮对话驱动的 v0.3.24 → v0.4.1；竞技场 0.3.41 → 0.4.1）
> 仓库：<https://github.com/zrf2ny9fhy-hash/firestone>

这份文档把本轮“发现问题 → 定位根因 → 修改 → 验证 → 发布”的聊天记录整理成可追溯的迭代记录。
版本号、commit 和发布时间均来自 git tag；实机验证来自窗口几何、截图、`--live-check` 和 `--hand-audit`。

## 0. 一句话结论（v0.7.3 时点）

- 启动记牌器客户端默认进入 **Constructed → My Decks**
- 结算时保留套牌概览（套牌名/段位/胜率/W-L/完整牌表），并把列位置恢复为选牌阶段的位置
- **选择套牌阶段**：外框自动贴合最后一张牌的底边（切换套牌重新 fit）；也可拖底边手动调长/调短，手动后在切套牌/重进大厅前保持；重新进入或换套牌恢复自动
- **进入战斗等新阶段时**：按当时内容做一次 auto-fit（两列），之后该阶段内长度固定；不随 zone 收起/展开或内容变化
- 战斗列包在 ScrollView 里 → 内容高于窗口时从**顶部**开始显示（header 不再被居中裁切），并且可以滚动
- **阿古斯传送门计数器**：开局第一道不算（显示 0）；之后每有一张传送门洗入牌库 +1
- 地标（LOCATION）也有**回合数徽章**（记录它进场的回合）
- 所有 overlay 的移动改为跟真实鼠标位置（`NSEvent.mouseLocation`）+ `setFrameOrigin`，不再延迟/重绘卡顿
- Replays 缺名的英雄技能/英雄牌有离线中文 fallback；对手牌库里的已知牌（莱恩国王）会显示
- v0.3.41–v0.3.46 新增 **竞技场（Arena Live）**：选牌/英雄浮窗识别、本地轮次历史、套牌评分、英雄与卡牌统计/梯度、season recap；选完30张的「做好准备」界面继续显示带☆评分牌表；规格见 docs/85-ARENA-LIVE.md

## 1. 全量版本总览（v0.3.0 → v0.7.3）

| 版本 | commit | 主题 |
|---|---|---|
| v0.3.0 | 194160e | 构筑本地跟踪：大厅识别、对局日志、客户端统计接通 |
| v0.3.1 | 6ff089a | 标准/狂野星级；赛前/赛后星级识别 |
| v0.3.2 | 97f6caf | 职业对位胜率显示；hover 图不参与面板尺寸测量 |
| v0.3.3 | e6e45b3 | 显示套牌名；对手手牌回合；英雄攻击力 |
| v0.3.4 | 0ac707d | 本地天梯推断（星/段位/连胜规则、OCR 校验、`--ladder-audit`） |
| v0.3.5 | a5afd3a | Prepare/无 CardID 的 FULL_ENTITY 不算 Unknown；留牌 M 标；`--hand-audit` |
| v0.3.6 | c6b32f8 | 场攻随从回合徽章移到顶部中心 |
| v0.3.7 | bdb9142 | 控制权转移（黑暗贿赂）后保留我方牌库；传送门生成牌入牌库合并已知/未知 |
| v0.3.8 | af6e038 | 回合计时器默认位置调整到截图位置 |
| v0.3.9 | 634ee85 | Counters 归属：对方塞入的起始手牌莱恩国王归 Opponent |
| v0.3.10 | df438df | 召唤入场随从的回合徽章使用召唤回合 |
| v0.3.11 | affd4bc | 计时器进度改为当前行动方已用回合时间 / 75s 动态增长 |
| v0.3.12 | bc07269 | 场攻回合徽章间距 .125h；死语召唤回合 |
| v0.3.13 | 71020e3 | Profile 统计 Name 列内容居中 |
| v0.3.14 | 0a0f42c | 留牌概览表头用与数值一致的列宽 |
| v0.3.15 | bdba5e8 | 对手身份行只显示/复制 BattleTag |
| v0.3.16 | f4b4ed4 | 三格身份行（ID+复制 / 手牌 / 牌库） |
| v0.3.17 | 32b3ec0 | 留牌每张牌叠加 Kept%/Impact；Kept% 红→黄→绿渐变 |
| v0.3.18 | 9e22896 | 留牌表头带整体居中 |
| v0.3.19 | f8dcb35 | 3 张留牌 span .907h；复制按钮右对齐 |
| v0.3.20 | 877b1c3 | 留牌阶段隐藏冗余的 Starting Hand 列表 |
| v0.3.21 | db51bf0 | 隐藏的莱恩国王（TIME_875t）从 block source 推断，我方牌库显示姓名 |
| v0.3.22 | 651c742 | 稳定 hover 命中区域，修 灵魂献祭 抖动 |
| v0.3.23 | e96a770 | 4 张留牌 span .925h 对齐 |
| v0.3.24 | 6133014 | 结算后显示套牌概览（settled 战绩/推断段位，只保留 slot0） |
| v0.3.25 | cc6ffd0 | 阿古斯传送门链排序；结算 slot0 恢复选牌阶段 anchor |
| v0.3.26 | b05e14d | 选牌/结算共用头部：套牌名 + 段位居中 |
| v0.3.27 | d777737 | 启动默认 Constructed → My Decks（`--section/--tab` 仍可覆盖） |
| v0.3.28 | 96c251b | 列可拖高（底部手柄）；所有 overlay 拖动改善跟手 |
| v0.3.29 | b122e8d | Replays 缺名的 17 个英雄技能/英雄 ID 加离线中文 fallback |
| v0.3.30 | 5334b78 | 对手牌库的已知牌（莱恩国王）在对手 Deck 区显示 |
| v0.3.31 | 4b74340 | 修正底部拖拽方向/映射：下拖变长，并改用 mouseLocation |
| v0.3.32 | 49bdfb1 | 尝试自动内容高度（+11pt 手柄、delta）；**因 fittingSize=0 实际未生效** |
| v0.3.33 | b4ce55c | 修 `sizingOptions=[]` 导致 fittingSize=0；切换套牌会重新自动贴合 |
| v0.3.34 | be0ed56 | 精确贴底：去掉 +11pt 与灰色手柄线；保留透明的底边拖动区 |
| v0.3.35 | 5311a58 | 战斗底边 resize 改用 AppKit NSView grip（SwiftUI overlay 手势被父 simultaneouslyDrag 抢） |
| v0.3.36 | e30000b | Deck/Hand 等 zone 收起/放开立即 reflow，不再等 0.5s poll 才改窗口高度 |
| v0.3.37 | 0272c03 | 回退自动高度/reflow：固定手动长度；修缩高后顶部被居中裁切的 bug |
| v0.3.38 | a04ca79 | 阿古斯传送门洗入牌库计数器（开局第一道不计）；地标 LOCATION 回合徽章 |
| v0.3.39 | f9e72ab | 仅选择套牌阶段恢复外框自动贴合底牌下边；战斗保持固定长度 |
| v0.3.40 | 8135e8b | 阶段切入时 auto-fit 两列；战斗列改 ScrollView 顶对齐（修 header 被居中裁切） |
| v0.3.41 | 3c04631 | Arena 选牌/英雄浮窗（OCR），Arena.log 本地轮次、套牌评分、Season Recap、--arena-check |
| v0.3.42 | 34a6a25 | Arena 英雄 Pick rate / PR 6+；本地对局/抽牌样本、Impact/胜率渐变、六胜率、arena-stats 接口 |
| v0.3.43 | e7adacb | 传说团队居中（橙色宝石校准）、首选与补选区分/纠错 |
| v0.3.44 | c9f0336 | 奖励页隐藏选牌数据；等待识别出位置再显示，不再预画占位 |
| v0.3.45 | e2ff857 | 缺帧稳定性（复查/沿用位置）、奖励页立即隐藏、无变化跳过重绘 |
| v0.3.46 | 4334791 | 选好30张套牌后（竞技场「做好准备」界面）继续显示带☆评分的 ArenaDeckPanel |
| v0.3.47 | b0c0d21 | ArenaDeckPanel 可拖动（draft+ready）；默认位置左移40pt |
| v0.3.48 | 01b7d4f | NSEvent monitor拖拽生效；顶部职业头像+中文职业名；修 NSHostingView 尺寸回弹（默认左移生效）；未变不重绘防 hover 闪 |
| v0.3.49 | 8331bbf | Secret helper 悬停行高亮可超出边框（scrollClipDisabled + 包边留白） |
| v0.3.50 | e62feb3 | 战斗左右 liveColumn：ScrollView scrollClipDisabled → 悬停高亮可越出边框 |
| v0.7.3 | pending | toolbar 0.9缩、trailing24→12、offset y -38 贴顶 |
| v0.7.2 | pending | 环境套牌类型页 所有职业/所有类型 也改 MetaMultiFilterMenu（同款 checkbox） |
| v0.7.1 | pending | 所有职业菜单宽 260→180（与上框左右都对齐） |
| v0.7.0 | pending | 环境套牌 所有职业/所有类型 多选下拉：checkbox+icon+清除/应用；backend sets |
| v0.6.9 | pending | 构筑套牌：FSFilterMenu iconProvider 职业徽章进框；首次打开空卡组（去 initialNames）self-test 更新 |
| v0.6.8 | pending | 拼装网格点击详情移除（无 selectedCard/.sheet）；发现页详情不变 |
| v0.6.7 | pending | toolbar 移到客户端右上贴顶 overlay（tabs 行上方） |
| v0.6.6 | pending | 详情改全局 measured overlay 不裁；hover 显示/移走消失；点击 forceHover |
| v0.6.5 | pending | 发现 ScrollView scrollClipDisabled → 详情大卡不再顶部裁剪 |
| v0.6.4 | pending | 发现行右移8；行高38留白让 hover 1.1x overshoot 不被裁 |
| v0.6.3 | pending | 发现行图片宽减半 210；点击=pin hover detail 同款；行右侧居中详情；点空白消失 |
| v0.6.2 | pending | 右上 6 图标工具栏（Alt+C/share/bug/gear/?/Discord/globe）；发现行=FirestoneDeckCardRow+Tracker hover 大卡；居中「卡牌」+4pt spacing |
| v0.6.1 | pending | 发现页 art 条自建 URLSession+NSCache loader 修好 spinner；--card-discover task |
| v0.6.0 | pending | 构筑卡牌页重做：拼装(13张新版)/发现(6470卡+使用次数排序+搜索+chips)；CardUsageBackend 持久化+Play事件自动累计 |
| v0.5.3 | pending | 下拉透字根因=行 z-order；4 个多行筛选页 row1 z3 / row2 z2 |
| v0.5.2 | pending | FSFilterMenu 真不透明：ZStack Rectangle 底 + ScrollView，修“上层选项透出下层文字” |
| v0.5.1 | pending | SwiftUI minSize 自动种成当前窗口尺寸→重置 min/contentMin=480×360 可继续缩 |
| v0.5.0 | pending | 移除 WindowSizeGuard；GeometryReader 等比缩放窄窗（同全屏布局，可自由调大小） |
| v0.4.9 | pending | 小窗=全屏一致 WindowSizeGuard（resize<1200→visibleFrame）+ CUA验证下拉互斥 |
| v0.4.8 | pending | 统计页中文化/3列数字卡 + FSFilterMenu 互斥/不透明（coordinator） |
| v0.4.7 | pending | 环境套牌类型主体重做 + 启动全屏可见区（1512×891）修复小窗裁切 |
| v0.4.6 | pending | UX 跑通：My Decks 职业/回放/排序/职业图标真实生效 + --constructed-ux-check |
| v0.4.5 | pending | Constructed UX：右侧无回放栏、环境套牌表头排序、行 hover |
| v0.4.4 | pending | 环境套牌对齐 P48–59：筛选中文两行、列序、职业图标、卡片圆片、源文案 |
| v0.4.3 | pending | Constructed My Decks 三轮位置核验：所有分段中文/宽度比例/空态极简/搜索占位 |
| v0.4.2 | pending | Constructed 对齐 step1：My Decks 筛选/空态、去记牌器 tab、去锁、Meta 表头中文 |
| v0.4.1 | pending | 全量真设置树（40页449项）替换手工目录；live 镜像真实 UserDefaults；constructed 过滤中文；meta API 24h 自动刷新 |
| v0.4.0 | pending | ui1.pdf 设设置窗口（35 页/197 控件）、构筑 tab 中文化、settings catalog 后端/API、ConstructedMeta API 缓存；docs/89+90 |
| v0.3.73 | pending | Recommended curves 数据接口：本地对局自动推导 + hero_curves.json 热加载 + API URL；docs/88 |
| v0.3.72 | pending | 第二轮：Hero selection 大窗、英雄stats导入、APM、odds range/lethal、Session Recap 可拖、mulligan guide header |
| v0.3.71 | pending | 真实 Firestone overlay 对照审计 docs/87；对战棋加回合时间线、Turn/Cards-Mechanics-Comps 三tab、60s 倒计时 |
| v0.3.70 | c37fb51 | 参考卡库自动更新改接中文官方：webapi.blizzard.cn constructed(标准/狂野)+tavern；dbfId 映射；zhCN 补缺口；中文化 |
| v0.3.69 | 534c6b1 | 畸变怪 tribe 图标：参考卡 Zoatroid BG36_098 的 cardart/256x → Aberrations.jpg，替换 eye.fill |
| v0.3.68 | f616b99 | 战棋选英雄 Top4 标签对齐：spread h×0.30→h×0.322 |
| v0.3.65 | 5714bb3 | 右侧记牌器被拖到屏外(y−908)不见 → 0.3.59自由移动后加回最小可见80pt clamp；重启复位 |
| v0.3.64 | 821c9ce | 留牌阶段不再显示牌上方的 Pick rate/Impact marker（slot3 arena mulligan 禁用）；左 Pick rate 面板保留 |
| v0.3.63 | d1f16f2 | 留牌左侧 Pick rate 插件高度=20N+24 内容高（不再整屏高留空白）；右列仍全高；加自测 |
| v0.3.62 | 82aa43e | redraft 闪动：stabilized 扩展 .redraft；克苏恩 BE_013 圆形计数 0/4（CTHUN_ABILITY tags）铺满圆； |
| v0.3.61 | 82aa43e | redraft 2x 锚点用大标题+卡名框；arena ended 隐藏 settlementColumn 只留 ArenaDeckPanel；Counters 图标 32金边； |
| v0.3.60 | 3ca76c5 | 删除“战吼+两次”全局效果启发式（误抓荒芜之地乱斗打手） |
| v0.3.59 | d108e06 | 左右记牌器自由移动：slot0/1 去掉 area clamp（全高列纵向只13pt空间→不能动） |
| v0.3.58 | abb8415 | 右侧 live 列(slot0)不再可拉长拉短（只 slot1 留 grip；setTrackerHeight(0) no-op） |
| v0.3.57 | 794cc1c | 留牌全高/Deck unknown放宽/滚轮禁用/🎁顺序稳定4连修 |
| v0.3.56 | 5911aae | 重选新卡：评分条改为用卡名 OCR 框定位到卡牌正下方；修 OCR 费用前缀/缺前缀 → END_033 |
| v0.3.55 | e31434f | 战斗左右列 ScrollView 加 scrollDisabled(true)：滚轮不再上下滑动 |
| v0.3.54 | fc5e08f | 留牌阶段两侧持续 auto-fit（首帧数据未齐导致过小锁定） |
| v0.3.53 | 05f55a8 | 左侧 Season Recap 面板也可拖动（recapOffset + monitor） |
| v0.3.52 | 361a305 | Counters/global effect 图标改用 CardArtView 大图（克苏恩 BE_013 等） |
| v0.3.51 | 8b6ca6c | 对手回合计时黄线从右往左镜像（我方仍左→右） |

> 注：v0.3.32 的“自动高度”只是表面发布，根因在 v0.3.33 才修掉；v0.3.34 再去掉了多余 11pt 和灰色手柄。

## 2. 本轮详细迭代（v0.3.24 → v0.3.40）

### v0.3.24 · 结算后不消失，显示套牌概览

**反馈**：结算阶段记牌器不能直接消失，要和选牌阶段一样显示套牌概览，但用结算后的战绩/段位。

**改动**：

- `LiveFeed.swift`：`LiveSnapshot.phase` 对 `.ended` 返回 `"Result"`，让 `state.phase` 在结算时不为空。
- `LiveOverlay.swift`
  - 新增 `LiveSettlement { totals, rankLabel }`，`updateSettlement()` 从 `LocalHistory.games` 取本局的
    `modeTotals` 和 `LadderReading`（`effectiveAfter` 已由天梯推断算好）。
  - `flushGames()` / `refresh` 后调用 `updateSettlement()`；轮询里先 `capture`/`flushGames` 再 `present`，避免先闪旧值。
  - `present` 在 ended 时只保留 slot0；`column` 的 ended 分支调用 `settlementColumn`，与 `lobbyColumn` 共用
    `deckOverviewColumn(_:totals:rankText:)`。
  - `zones` 在 lobby/ended 都返回 Deck 概览。
- `LiveChecks.swift`：加 ended phase 与段位文案断言；`checkWindows` 的 ended 分支改为断言 slot0 可见、其余隐藏。

**验证**：`swift build` + `--live-check`；结算后可见套牌名/段位/胜率/W-L/完整牌表。

### v0.3.25 · 阿古斯传送门顺序 + 结算位置恢复

**反馈 1**：“阿古斯传送门记录错误，此时应该为3”，确认应按 第一道 → 第二道 → 第三道 → 最后一道 排序。

- 问题：原排序按中文名的 Unicode，等于把 第三道 排在 第二道 前。
- 在 `ConstructedTrackerView.swift` 新增 `argusPortalChainPosition(_:)` 与 `trackerCardDisplayOrder(_:_:)`：
  先按费用；同费用且为传送门时用自定义序号；其它按名字。
- `LiveOverlay.swift` 的两处排序（`zone()` 和 graveyard/zone rows）改用该函数；`LiveChecks` 加四张传送门的顺序断言。

**反馈 2**：“结算时记牌器位置稍微往下放一点，跟选择套牌阶段的位置一致就好。”

- 实测确认：战斗时把列往上拖过（11:31 截图列顶约屏幕 32pt，默认/选牌阶段约 127pt），结算沿用了这个 anchor。
- 新增 `deckSelectAnchor`（在 `state.scene == "TOURNAMENT"` 时记录 `positions[0]`）和 `settlementPositionGame`；
  进入 `.ended` 时把 `positions[0]` 还原为选牌阶段的 anchor。其它 slot 不动，也不影响战斗中的拖动。

### v0.3.26 · 选牌 + 结算头部：套牌名居中

**反馈**：“选牌阶段这个位置套牌名称要居中，结算时也一样套牌名称居中。”

- 在共用的 `deckOverviewColumn` 里把左格 VStack 改 `alignment: .center`，
  `.frame(maxWidth: .infinity, alignment: .center)`，并加 `.multilineTextAlignment(.center)`；
  左右 padding 改为 `.horizontal`，避免只偏 5pt。
- 下面段位行也随同一块居中（自然配对两行标题）。

### v0.3.27 · 启动默认 My Decks

**反馈**：“启动记牌器客户端默认此界面”（截图是 Constructed → My Decks）。

- `PrototypeStore.init` 的默认 `start` 从 `.profile` 改为 `.constructed`；
  `AppSection.constructed` 的 `preferredTab` 是 `tabs[0]` = `decks`。
- `--section` / `--tab` 解析未改，仍可覆盖。
- 验证：`NSUnbufferedIO=YES … --debug-nav` 输出 `NAV DEBUG section=constructed tab=decks`。

### v0.3.28 · 记录长度可调 + 所有 overlay 的拖动更跟手

**反馈 1**：“无论是战斗阶段还是进入前还是结算后的记牌器都应该能上下调节长度。”

- `LiveOverlay` 加逐 slot 的 `heights`，`present` 用 `h` 计算列窗口高度（120 … area.height−12），
  并让顶部固定：`y = area.midY + defaultH/2 − h`。
- `LiveWidget` 给列底部加 resize 手柄（此时是可见的灰色 capsule），`resizingSlot` 阻止它同时触发整列移动。

**反馈 2**：“所有记牌器和所有插件的移动都不是很丝滑跟随。”

- 原来用 SwiftUI `DragGesture.translation` 计算，并且 `setFrame(frame, display: true)` 每事件重绘整个 hosting view。
- 所有插件的 `drag` 改用真实 `NSEvent.mouseLocation` 的位移；`movePanelBy` 改为 `setFrameOrigin(origin)` 轻量移动。
- 同时把 resize 也纳入了 `resizingSlot` 的互斥保护。

### v0.3.29 · Replays 缺名英雄技能/英雄牌

**反馈**：“客户端中记录 replays 里还是有些牌识别不出”，截图出现 `JAIL_EVENT_101hp`。

- 扫描历史库中所有回放 `events.card`：17 个 ID / 261 次事件不在本地 `ReferenceLibrary`，集中为英雄技能/英雄牌。
- 新增 `ReplayCardNames.swift`（来源 HearthstoneJSON zhCN）：

  | ID | 中文名 |
  |---|---|
  | JAIL_EVENT_101hp | 坍缩之星 |
  | HERO_10cbp | 恶魔之爪 |
  | HERO_06ebp | 变形 |
  | EDR_445p | 巨龙的祝福 |
  | HERO_01bp | 全副武装！ |
  | HERO_03dbp | 匕首精通 |
  | HERO_09dbp | 次级治疗术 |
  | CS2_017_HS1 | 变形 |
  | CS2_101_H2 | 援军 |
  | END_000p | 青铜龙的祝福 |
  | HERO_08fbp | 火焰冲击 |
  | HERO_10akhp | 恶魔之爪 |
  | HERO_11cbp | 食尸鬼冲锋 |
  | CATA_190h | 灭世者死亡之翼 |
  | EDR_449p | 月亮的祝福 |
  | HERO_07dbp | 生命分流 |
  | HERO_11bp | 食尸鬼冲锋 |

- `LocalReplayView.name(_:)` 查找顺序：catalog → `ReplayCardNames.fallback` → 卡组牌 → 原 ID。
- `opening` / `kept` 也检查过，没有缺名。
- 回归：`checkReplayCardNames()`（`JAIL_EVENT_101hp == 坍缩之星`、`HERO_10cbp == 恶魔之爪`、17 条）。

### v0.3.30 · 对手牌库的已知牌（莱恩国王）

**反馈**：“我洗入对方牌库里莱恩国王，对方记牌器并无记录。”

- 日志验证：11:58:32 我方 `TIME_875t id68` 的 trigger 在对方牌库新建了空 CardID 的
  `FULL_ENTITY ID=85`/86；v0.3.21 的 block-source 推断**已把它们的 card 设为 TIME_875t**。
- 真正缺的是展示：对手 Deck 的 `zones` 一直用 `remaining`（只算自己），对手 counts 永远是 `[:]` → 只剩 Unknown。
- `LiveMatch` 新增 `knownDeckCounts(_:)`（`!card.isEmpty && !concealed` 的 DECK 实体计数）；
  `zones` 中 `deckCounts = own ? (remaining ?? [:]) : match.knownDeckCounts(player)`。
- 回归：`checkHiddenKingLlaneInDeck` 增加对手 known deck 断言；`--hand-audit` 实机 11:58:40 确认 `86:TIME_875t`。

### v0.3.31 · 底部拖拽方向/映射修正

**反馈**：“选择套牌阶段这下拉映射有问题，思考如何能像火石记牌器那样能手动调节长度。”

- 根因：底部手柄按上边缘公式写的 `target = startHeight − translation.height`，向下拖反而变短；
  且用 SwiftUI translation 在高度变化后会漂。
- 改为 `NSEvent.mouseLocation`：鼠标下移（y 减小）→ 高度增加
  `target = startHeight + startMouse.y − mouse.y`，顶部固定。
- 加 `resizeMouseStart` state；`resizingSlot` 的互斥保护保留。

### v0.3.32 · 自动高度第一次尝试（未真正生效）

**反馈**：“所有阶段的外框自动和最下边的卡牌贴齐，但能拉长或拉短。”

- 新增 `fittingHeights`；`autoTrackerHeight` 尝试读 `NSHostingView.fittingSize.height`；
  把 `heights` 语义从“绝对高度”改为相对 auto 的 **delta**。
- 每个 `present` 测量；拟合变化 -> 设置 `fittingChanged` -> 递归 `present` 一次（带 `reflowingHeights` 防循环）。
- **但有 bug**：所有 hosting view 都设了 `sizingOptions = []` 来避免 SwiftUI 自己改窗口 → `fittingSize` 永远是 0；
  实际上高度从没自动变过，用户当时看到的“贴底”是自己手动拉出来的。

### v0.3.33 · 找到并修复 fittingSize 永远 0

**反馈**：“我从图一切到图二，图二应该也能贴在最下面卡牌的底边才对。”（图一 Rogue 20 行 → 图二 DH 17 行）

- 做最小 repro：`NSHostingView.sizingOptions = []` ⇒ `fittingSize == (0,0)`；不设时 20 行=587，改成 16 行=475。
- 修复：在创建 typed `NSHostingView` 的地方存 `fitProbes[slot]` 闭包；
  测量时临时 `view.sizingOptions = [.intrinsicContentSize]` → `layoutSubtreeIfNeeded()` → 读 `fittingSize.height`
  → 还原 `[]` → 再 layout。
- `window.contentView` 静态类型是 `NSView` 没有 `sizingOptions`，所以必须用这个泛型捕获的 closure，而不能直接 cast。
- 实机日志：
  - 恶魔猎手：`FIT 587.0 -> 503.0`，窗口 `599 -> 515`
  - OCR 切到古神之血：`FIT 503.0 -> 531.0`，窗口 `515 -> 543`
- 测试修正：无 selected deck 的 legacy 列 fit=123（auto 134→normalH 135）；
  原来缩 60 会碰到最小 120 的 clamp，所以 `checkWindows` 的 resize 断言改成扩长 `normalH+60`。

### v0.3.34 · 精确贴底 + 去掉灰色手柄

**反馈**：“还是会超出一点，然后我不喜欢下面的灰色横线小标帮我去掉。”

- `autoTrackerHeight` 从 `fitting + 11` 改为 **精确 fitting**（`+11` 是上一版给手柄留的 strip，视觉上多出一条）。
- 删除 `Capsule()` 灰线；`resizeHandle` 变成 **透明**的 11pt 底边 hit zone，`.help("拖动上下调节记牌器长度")` 保留。
- 实测：17 行 DH 列窗口 250×504（fitting 503 → 取整 504），底边正好在「愤怒残魂」；灰线消失。

### v0.3.35 · 战斗阶段底边拖动调长度

**反馈**：“战斗阶段左右侧记牌器不能上下拉改变长短”“底部拖动改变长短”（同选牌阶段一样）。

- v0.3.34 把可见手柄删了之后，底边变成纯 SwiftUI `.overlay { Color.clear.contentShape(Rectangle()) }` + `DragGesture`。
- 最小 NSWindow + CGEvent 实验发现：**SwiftUI overlay 的子 DragGesture 一次都没有触发**；父视图的
  `.simultaneousGesture(drag)` 每次都收到（1 个 parentDrag），即使加 `.highPriorityGesture` 也没用；
  没有父手势时，纯 `Color.clear` 也不可 hit。`NSViewRepresentable` 放进 SwiftUI overlay 也一样被吃掉。
- 最终方案：窗口 contentView 改为 AppKit `TrackerWindowContainer`（NSHostingView + 底部 11pt
  `TrackerResizeGripView` NSView 兄弟）；grip 直接处理 `mouseDown/mouseDragged/mouseUp`
  → `LiveOverlay.beginResize/updateResize/endResize`（NSEvent.mouseLocation，下拖变长）。
  最小实验验证 nsDown/nsDrag/nsUp 各一次，parentSimul 0。
- `beginResize` 先设 `resizingSlot` → 父 SwiftUI drag 的 onChanged 看到非 nil 就 return，两者不再打架。
- `checkWindows` 加断言：slot0 的 contentView 是 `TrackerWindowContainer` 且 `grip is TrackerResizeGripView`。

### v0.3.36 · Zone 收起/放开不再卡顿

**反馈**：“这个记牌器 deck，hand 等收起放开有卡顿。”

- 根因：`TrackerZoneBlock.open` 是局部 `@State`；toggle 后 SwiftUI 内容立刻变了，但窗口自动高度只在
  下一次 0.5s poll 的 `present` 中重新测 fitting → 先停顿、再突然跳到新高度，看起来就是卡顿。
- 新增 Environment 闭包：`trackerReflowRequest`（`TrackerReflowRequestKey`，默认空操作）：
  - `TrackerZoneBlock` 的 `Button { open.toggle(); reflowRequest() }`
  - `TrackerGlobalEffectsBlock` 的全局效果收起/放开同样触发
  - `legacyColumn` 的 compact 按钮也触发
  - `LiveWidget` 在最外层注入 `.environment(\.trackerReflowRequest, { requestContentReflow() })`；
    `requestContentReflow()` 用 `DispatchQueue.main.async` 等本帧 SwiftUI 状态生效后调用
    `model.reflowContentHeight(library:)` → `present` → `fitProbe` → 立刻改窗口高度
    （不再等 0.5s poll）。
- 另外 `checkWindows` 增加 `container.hitTest(底部5pt) is TrackerResizeGripView` 断言，
  确保 AppKit 底部 resize 命中区在窗口里真的可 hit。

> 注：0.3.32–0.3.36 的“自动内容高度 + delta + 立即 reflow”在 v0.3.37 已按用户要求撤销。

### v0.3.37 · 回到固定长度；拉短后保留顶部

**反馈**：“上拉之后上边也不见了”“这个改回之前的长度不变吧”。

- 根因 1：v0.3.36 的 immediate reflow 使收起/展开 zone 会立刻改窗口高度（auto+delta），
  不是用户想要的“长度不变”。
- 根因 2：`liveColumn` 用 `.frame(maxHeight: .infinity, alignment: .top)` 包裹 `TrackerColumnView`；
  当手动拉短后的窗口高度小于内容高度时，SwiftUI 把溢出的 child **居中裁切** →
  截图右侧从 `布洛克斯加的奋战`（2 费）开始，顶部 header 和 0/1 费牌都不见了（左列内容正好≤窗口所以正常）。
- 修正：
  - **回退 auto-fit/delta/reflow**：`heights[slot]` 改回绝对高度；`resolvedTrackerHeight` 直接
    `heights[slot] ?? min(790, area.height*0.79)`，clamp 120…area.height−12；设置后长度固定，
    zone 收起/展开、内容变化不再改窗口高度。删除 `fittingHeights / fitProbes / reflowingHeights /
    trackerReflowRequest` 及其调用。
  - 保留 v0.3.35 的 AppKit 底部拖拽（手动调长/短仍工作）。
  - `liveColumn` 改为 `VStack(spacing:0) { TrackerColumnView(...); Spacer(minLength:0) }
    .frame(maxWidth:.infinity, alignment:.top)`，确保内容超出窗口时**顶部对齐**，只裁底部。

### v0.3.38 · 阿古斯传送门计数器 + 地标回合徽章

**反馈 1**：“阿古斯传送门的结算插件，每有一张传送门洗入牌库加一，开局洗入牌库的不算在内，开局为0，然后加一。”

- 机制：奇闻只把 **第一道阿古斯传送门 (TIME_020t2)** 放进初始牌库；之后第二道 t3 → 第三道 t4 →
  最后一道 t5 来自前一张传送门召唤的恶魔的亡语“洗入你的牌库”。所以初始第一道不算，计数从 0 开始，
  局内每次洗入 +1（通常 0 → 1 → 2 → 3）。
- 日志证据（12:59:04）：`FULL_ENTITY Creating ID=162 CardID=` → `tag=ZONE value=DECK` →
  `tag=CONTROLLER value=1` → `SHOW_ENTITY 162 CardID=TIME_020t3` → `HIDE_ENTITY` → `SHUFFLE_DECK PlayerID=1`。
- `LiveMatch`：
  - `argusPortalShuffles: [Int:Int]`、`pendingArgusPortalDeck: Set<Int>`、`argusPortalIDs = TIME_020t2…t5`。
  - `ZONE→DECK` 且 `phase == .battle`：若 card 已是传送门 → +1；若 card 空 → pending id（等 SHOW 再判断）。
  - `SHOW_ENTITY` 设 card 后，若 `e.zone == DECK` 且 pending 且 card 是传送门 → +1。开局（phase 非 battle）的
    第一道无论在 DECK、被塞纳留斯之斧抽到（ZONE=HAND）还是 SHOW 都不计。
  - 实机 `--hand-audit 13:00:00` 输出 `argusPortalShuffles 1=1`（12:59:04 洗入第二道后）。
- `LiveOverlay.counterItems(player)` 在「有 TIME_020 系列实体 or 自己选牌含 TIME_020 or 计数>0」时加
  `TrackerCounterSeed(id:"argus-portal", label:"Argus Portals", value:"\(count)", cardID:"TIME_020t2")`，
  显示在 Counters 圆标里（开局 0 也显示；非阿古斯套牌不显示）。
- 回归 `checkArgusPortalCounter()`：开局第一道不计；battle 的未知→ZONE DECK→SHOW TIME_020t3 →
  1；第三道 → 2。

**反馈 2**（截图）：1 耐久地标没有回合数徽章 → “地标也要计算回合数”。

- 根因：`LiveMatch` 设置 `entered` 的条件是 `value == "PLAY" && e.entered == 0 && e.type == "MINION"`；
  而 `markers` 的对手场面数组是 `cards(3-me,"PLAY").filter { $0.type == "MINION" }` → LOCATION 被排除。
- 修复：`ZONE→PLAY` 的 entered 条件加入 `|| e.type == "LOCATION"`（并在 CARDTYPE 从后到 LOCATION 时补 entered
  的边界）；`markers` 的 board 过滤加入 `|| $0.type == "LOCATION"`（徽章位置数组也包含地标，避免其余随从 index 偏移）。
- 实机 `--hand-audit`：`locations 41:FIR_907/2/zoneGRAVEYARD/entered7`（地标三回合前上场，round badge 正常）。
- 回归：`checkArgusPortalCounter()` 里同一测试加 LOCATION entered 断言。

### v0.3.39 · 仅选择套牌阶段自动贴合底牌

**纠正**：“我说的是选择套牌阶段要改成外框自动贴合底牌下边。”

- 0.3.37 把自动高度整体撤回了（所以选择套牌阶段又回到默认高度，底部留空）。
- 0.3.39 做混合模式：
  - **选择套牌阶段（TOURNAMENT, slot0）** 每次 `present` 用 `fitProbes[0]` 测 SwiftUI 内容高（临时
    `sizingOptions = [.intrinsicContentSize]` → 读 `fittingSize` → 还原 `[]`），把 `heights[0]` 设为 fit
    → 自动重排一帧 → 外框底边正好在最后一张牌下边。
  - 选择套牌阶段首帧 display 的 `fit`=503 → 窗口 504（实测激活 HS 后 bounds 250×504）。
  - `lobbyManualHeight`：在选牌大厅手动拖底边后不再被自动 fit 覆盖；`lastLobbyDeckCode` 变化（切换套牌）
    或重新进入大厅时清掉手动标记并重新 auto-fit。
  - **战斗/结算**保持0.3.37的固定长度（绝对 `heights[slot]`）；不会因 zone 展开或内容变化改窗口高度。
  - 顶部对齐 + AppKit 底部拖拽保留。

### v0.3.40 · 战斗列顶部恢复 + 阶段切入 auto-fit

**反馈**：“战斗阶段记牌器还是有问题”（截图显示战斗列从 0 激活/1 波涛形塑 开始、顶部包头皮条没显示），
随后“上边部分显示不全”。

- 证据：0.3.39 战斗实测右列窗口 251×478 —— 这是选牌阶段 auto-fit 的 `heights[0]` 被原样带进战斗；
  战斗内容（windowbar/identity/胜率/deck list）通常更高 → 被截断；且 0.3.37 改的
  `VStack+Spacer` 结果仍是居中裁切。
- 用多色分段最小渲染实验验证：`VStack{content;Spacer}` + `.frame(maxWidth:.infinity,alignment:.top)`、
  `.frame(maxHeight:.infinity,alignment:.top)`、ZStack 全部把溢出内容**居中**（图中 GGBB 中段）；只有
  GeometryReader / 固定高度 / ScrollView 才把顶部显示出来（RRRR GGGG）。但 GeometryReader 会让
  `fittingSize` 失效，所以选 **ScrollView**（`deckOverviewColumn` 早已用，fittingSize 正常）。
- 修复：
  - `liveColumn` 的 `TrackerColumnView` 改为 `ScrollView(.vertical, showsIndicators:false) { ... }`
    → 顶部对齐 + 空间不足时可滚动；保留 `coordinateSpace("trackerBattle")` / onPreferenceChange / drag。
  - 新增 `lastFitPhaseKey` / `phaseFitPending`：scene/phase 变化时（TOURNAMENT→GAMEPLAY|mulligan→battle→ended）
    给 **slot0+slot1** 做一次 `fitProbes` 内容高度测量并设 `heights[slot] = clamp(fit)`；递归 present 一帧后
    设回 false。之后该阶段不再因内容/toggle 改高度。
  - 选牌阶段仍每次自动 fit（手动拖过后暂不自动，切套牌/重进大厅恢复）。
  - battle 的 fit 从 lobby 的 478 修正为完整内容高（≤ area.height−12），截断修复。


## 3. 关键根因复盘

### 3.1 隐藏 TIME_875t（莱恩国王）的两段路

1. 起始/触发 block：`FULL_ENTITY` 的 CardID 为空、CONTROLLER=对手，且 `SHUFFLE_DECK PlayerID=2`。
   只有 block 的 source entity（blockSourceCard）是 TIME_875t；在 block 内新建的实体需要继承该身份。
2. 自己的 `remaining()` 需要把继承 card 的实体计进 Deck（v0.3.21 已做）；
   对手 Deck 则要单独用 `knownDeckCounts` 才会显示已知牌（v0.3.30）。
   `concealed == true` 的对手牌永远不能泄漏。

### 3.2 拖动“卡顿”和“反向/漂移”

- SwiftUI `DragGesture.translation` 在窗口自己移动后不可靠：窗口挪动会改变手势的参考系 → 看起来滞后/抖动。
- `setFrame(display: true)` 会走完整布局/重绘；`setFrameOrigin` 只挪窗口。
- 最终统一方案：`NSEvent.mouseLocation` 的 Cocoa 屏幕坐标（y 向上），移动时直接用“起点 + 鼠标位移”；
  高度 resize 用 `startHeight + startMouse.y − mouse.y`。注意 SwiftUI translation.y 向下为正，而 NSEvent y 向上为正。
- `resizingSlot`/`draggingSlot` 两个互斥标记：防止底部拖高同时触发整列移动；`present` 在 dragging 期间不再 setFrame 打架。

### 3.3 自动高度失败的原因链

- `NSHostingView.fittingSize` 在 `sizingOptions = []` 时为 0（不是 nil）。
- 临时启用 `.intrinsicContentSize` 有正确值，但读完后必须还原 `[]`，否则会触发 Auto Layout 自动改窗口。
- **“内容高度”不能加别的 padding**：0.3.32 的 +11 造成 v0.3.34 用户说的“超出一点”；最终直接等于 fittingHeight。
- 取整：`rect.integral` 会使高度变成 504（从 503）；比较测试用容差 1.5，不要求严格相等。
- 自动高度 + 用户 delta：`heights[slot]` 存 delta；牌数变化/切换套牌时 auto 重算，delta 保留。delta 仅本轮进程内存（重启重置）。

### 3.4 Replay 名字

- 本地参考库（HearthstoneJSON 构建时的快照）缺 17 个英雄技能/英雄牌 ID；回放记录只存 ID。
- 用最新 HearthstoneJSON zhCN 建离线 fallback（不联网），并在 `LocalReplayView.name` 里优先于 deck 列表。
  主 catalog 永远优先；这样以后 catalog 更新后也不会被 fallback 盖掉。

## 4. 验证清单（每个发版都跑）

```bash
cd FirestoneUIPrototype
swift build
swift run FirestoneUIPrototype --live-check
./build-app.sh
codesign --verify --deep --strict dist/Firestone.app
dist/Firestone.app/Contents/MacOS/Firestone --backend-self-test
```

`--live-check` 里包含（历次新增）：

- 天梯推断（stars / floors / win streak / Legend / OCR verification）
- privacy、entry turn、attacks、secrets、counters、reset、routing、tail、SQLite 去重
- 150 次 hover 面板变更与 artwork 更新、固定几何
- nonactivating panel lifecycle、mouse passthrough、`checkWindows`（含 ended 只有 slot0、resize 断言）
- `checkReplayCardNames`（17 条缺名 fallback）
- `checkHiddenKingLlaneInDeck`（我方遮挡牌 + 对手 knownDeckCounts）

其它排查工具：

- `--hand-audit <Power.log> HH:MM:SS <base64 deck code>`：回放 GameState，打印 counts/诊断
- `--ladder-audit`：打印已标注的天梯 ledger
- `--debug-nav`：`NSUnbufferedIO=YES` 时输出 `NAV DEBUG section=... tab=...`

## 5. 发布与安装流程（本轮实际用法）

1. 检查对局状态：`Power.log` 最后一条 `tag=STATE value=` 是 `COMPLETE` 还是 `RUNNING`。
2. 构建验证 → `ditto -c -k --keepParent dist/Firestone.app Firestone-0.3.XX-macOS-arm64.zip` → `shasum -a 256`。
3. `git add -A && git commit && git push`；`git tag -a v0.3.XX -m ... && git push origin v0.3.XX`；
   `gh release create v0.3.XX dist/Firestone-0.3.XX-macOS-arm64.zip ...`
4. `COMPLETE`（大厅）：`./install-app.sh` → `open -a /Applications/Firestone.app` → 确认新 PID 和 `Info.plist` 版本。
5. `RUNNING`（对局中）：放一个 watcher（如 `/tmp/firestone-switch-0330.py`），等 `STATE value=COMPLETE`
   后退出旧应用、ditto 新 `.app`、`open`、确认新 PID 与版本，写 `SWITCH OK -> 0.3.XX`。
6. `0.3.34` 的 zip sha256：`3db374dd75ef010cc7346dafa5934ee1896ba5429eb8dd5c3caeef1266047ca8`。

## 6. 关键文件索引

| 文件 | 作用 |
|---|---|
| `Sources/FirestoneUIPrototype/LiveOverlay.swift` | 浮层窗口、slot 布局、高度/位置、resize/probe、`TrackerWindowContainer`/`TrackerResizeGripView`、settlement、zones |
| `Sources/FirestoneUIPrototype/LiveMatch.swift` | GameState 实体、zones、`knownDeckCounts`、hand / counters 数据 |
| `Sources/FirestoneUIPrototype/LiveFeed.swift` | 读 Power.log / 场景与阶段；`.ended` → `Result` |
| `Sources/FirestoneUIPrototype/ConstructedTrackerView.swift` | `TrackerColumnView`、zone、传送门排序、identity rows |
| `Sources/FirestoneUIPrototype/ReplaysViews.swift` | `LocalReplayView.name`、Replays UI |
| `Sources/FirestoneUIPrototype/ReplayCardNames.swift` | 17 个缺失英雄技能/英雄牌的中文 fallback |
| `Sources/FirestoneUIPrototype/PrototypeStore.swift` | 启动默认 `constructed`/`decks`；`--section`/`--tab` |
| `Sources/FirestoneUIPrototype/LiveChecks.swift` | `--live-check` 回归（含 resize / 莱恩国王 / replay） |
| `Info.plist` | 版本号（截至本文件为 `0.3.40` / build 43） |

## 7. v0.3.40 结算阶段实机验收（2026-12-21 13:16）

- 13:16:15 本局 COMPLETE，watcher 自动把 0.3.39 换成 0.3.40 后进入结算画面。
- 结算 overlay：**250×588 @ (1254,126)**，只有 slot0；由 phase-entry auto-fit 从战斗高度重新 fit 到结算牌表高度。
- 头部显示：**自定义 德鲁伊2 / 标准 · 钻石 5 · 1★ / 33.3% / 1/2**。
- 下方 20 行完整牌表（0 费「激活」→ 10 费「火光之龙菲莱克」）；顶部正常，底边正好贴最后一张牌。
- DB 对照一致：
  - 最新 `constructed_games`：`won=true`
  - `ladder_lobby`：`Diamond 5 1★`，`afterKey=Hearthstone_2026_12_21_07_32_05-13:08:40.9442020`
  - `deck_mode_stats` 汇总 1 胜 / 2 负 → 33.3%（modeTotals 跨段位累计）
- 结论：**结算阶段显示未发现问题**。

---

## 8. v0.3.41 → v0.3.45 · 竞技场 Arena Live

详细规格/数据接口/验证范围见 **[85-ARENA-LIVE.md](85-ARENA-LIVE.md)**（每个版本都同步更新）。此段是只写给迭代文档的摘要。

- 新文件：`ArenaDraft.swift`、`ArenaVision.swift`、`ArenaDraftViews.swift`、`ArenaOverlay.swift`、`ArenaLocalStats.swift`、`ArenaChecks.swift`、`Resources/ReferenceLibrary/arena_heroes.json`、`docs/85-ARENA-LIVE.md`。
- 开关：Live Tracker → Constructed & Arena overlays。用 macOS 屏幕录制权限识别选牌画面（只在本地处理、读完即删）；`--arena-check` 做竞技场测试，另跑 `--live-check` / `--integration-check` / `--backend-self-test`。

### v0.3.41 · Arena 选牌叠层 + 本地轮次/评分 + Season Recap
- 从 Arena.log 读取英雄、牌组 ID、选择记录、牌组快照；候选由三选一逐次补到五张；移除牌表由后续日志或开局手牌/牌库校正。
- 画面识别显示选牌叠层：首选 Impact / Pick rate / PR 6+，普通选牌/补选两行四项，连带牌按列表行定位；牌表按费排序、同卡合并，移除阶段可点击表头排序。
- 竞技场起手及战斗复用构筑记牌器；胜负、对手职业、首选传说牌、评分进入本地竞技场历史（不写构筑胜率/段位）；客户端 Arena → Runs。
- Season Recap 按 12/11/10/9/6–8/3–5/0–2 胜分组；上部只统计已结束轮次，下部可看当前轮；season/all time 切换；客户端 New season；可选数据文件 season 覆盖。
- 本地 `arena-runs.json`；可选 `arena-stats.json` 接口。评分用职业基准 + 平均 Deck Impact（按每张实际副本计权），缺输入留空。

### v0.3.42 · 英雄选取率 / PR6 + 本地统计与 Impact 渐变
- 选择英雄时在三位英雄名字下各显示 Pick rate / PR 6+（按职业、切皮肤不影响）；此阶段隐藏其它选牌面板，数据条允许点击穿透。
- `arena-runs.json` 记录本赛季选项/对局：英雄与卡牌 pick rate 以完整识别组为分母，仅确认选中后计；同画面连续识别不重复累计；相对包入手不算主动选取。
- 每场非平局保存己方牌组/抽牌记录；仅完整 30 张牌表计入职业基准；Drawn/Deck Impact = 带/抽到该牌的胜率 − 职业基准（百分点，仅相关非因果）。
- 六胜率：英雄按该职业 Six-win 已结束 Underground 轮次占比；卡牌按每轮至多一次；普通/进行中/无法确认结束的轮次不计。
- 颜色梯度：pick rate/pr6 ≥50% 绿色，<50% 黄→红；Impact 正=绿、零=黄、负=绝对值向红；无样本蓝灰短横线（区别于 0%）。
- 数据接口扩展：`heroes`、`aliases`、`classes`、`cards`、`scopes`；支持 games/wins/decksWithCard/decksWithCardThenWin、drawn/drawnThenWin/drawnWinRate、deckWinRate 等。

### v0.3.43 · 传说团队居中 + 首选/补选区分
- “传说团队”单独识别为首选。按牌名横幅确定条高，再用每张牌橙色宝石校准水平中心；宝石不清楚时回退牌名定位。
- 旧版误记的补选标记仅在当前轮还没有首选/牌表/对局/补选记录时清除。

### v0.3.44 · 隐藏奖励页选牌数据 / 等可见再显示
- “最佳奖励”页不显示底部三块选牌数据；进入选牌时等画面识别出位置后直接在目标处显示。
- 只保留日志候选牌或尚未识别到画面时不再预先绘制三块占位；赛季回顾/牌表仍按原条件显示。

### v0.3.45 · 缺帧稳定性 / 减少重绘
- 传说团队首次识别缺牌名时再读一次；已显示数据条时偶发空帧先复查一次；同一组牌小幅定位波动沿用原位置。
- 识别到奖励页立即隐藏数据条；内容与位置都未变化时跳过视图更新，避免闪动/冗余重绘。

### v0.3.46 · 选好套牌后仍显示带评分的竞技场记牌器
- 反馈：“选好套牌这个阶段应该也能显示记牌器才对，沿用选牌阶段带评分的记牌器。”
- 根因：选完30张后仍处于 DRAFT 场景、`state.drafting=true`（area 已传入），但 `ArenaOverlay.display` 的
  `visible` 里 `drafting = cards.count < 30` 已为 false，`choices` 又空 → 隐藏所有面板。
- 修复：加 `readyAfterDraft = stage == .idle && !book.redrafting && !run.finished && cards.count >= 30` →
  该状态 visible。只显示右侧 `ArenaDeckPanel`（与选牌阶段同组件，顶部 ☆ 分数 + 牌表）；该状态隐藏 Season Recap。
  开始对局时 `state.drafting=false` → area nil → hide；轮次 finished 后不显示。
- 实机：0.3.46 安装后「做好准备 0-0」界面右侧已出现 30 张牌表 + `☆ –`（本地 score 无可用输入时为 –，与选牌阶段一致）。
- 回归：`--arena-check`、`--live-check`、`--backend-self-test` 全通过。

### v0.3.47 → v0.3.49 · 可拖动 / 职业头 / hover 溢出

**用户**：“选牌阶段和当前阶段记牌器都应该能移动”；“两种情形下默认位置往左一点”；“顶部评分左侧可以记录职业，用职业头像加名称”；“鼠标放到一张牌上别的牌也会闪动”；“悬停行的高亮边框要能超出边框（和构筑对战记牌器一样）”。

- v0.3.47：`ArenaDeckPanel` 加拖拽（`ArenaOverlay` 的 `deckOffset`，同 run 跨选牌→准备阶段共享，clamp 在 area 内，新 run 清零）；默认 x 比原先 `maxX-w-9` 左移 40pt。
  - **失败尝试**：SwiftUI `.simultaneousGesture(DragGesture)` 在这个 nonactivating NSPanel 里不触发（log 没有 BEGIN）。
- v0.3.48：
  - 改成 **NSEvent local monitor**（leftMouseDown/Dragged/Up，event.window === panels[2]）→ `beginDeckDrag` / `moveDeckDrag`(NSEvent.mouseLocation 差值) / `endDeckDrag`；实测 1306→1186、130 跟手。
  - **职业头像+名称**：`ArenaDeckPanel` 非 discard header 改 `ZStack{中间☆分; leading HStack{HeroPortraitStore.image(run.heroClass) 17pt圆 + arenaClassZh(中文名)}}`（死亡骑士…战士）。
  - **尺寸回弹根因**：`scaleEffect(scale)` 只缩渲染不缩 layout → NSHostingView 把窗口撑回未缩放 196×574；display 每0.5s 又 setFrame 到 157 → 死循环设 frame，hover 时行抖动/多行闪。修复：`.scaleEffect(scale)` 后再加 `.frame(width:w,height:h)` 外层 layout frame（Recap 同样）。默认左移终于可视化。
  - `renderedDeckSig`：非 editing 且 run/counts/score 没变、panel 可见时跳过 `show(2)`（不再每个 poll 重设 rootView，稳定 hover）。
  - 验证：`--arena-check` / `--live-check` / `--backend-self-test`。
- v0.3.49：
  - 用户澄清“要超出边框”的 = **悬停行的高亮边框**（构筑对战用的同款 FirestoneDeckCardRow 高亮）。
  - 原因：Secret helper 在 `ScrollView` 里（默认 clip）+ slot6 窗口仅217/227宽 → 1.10 scale 描边被裁。
  - 修复：Secret helper ScrollView `.scrollClipDisabledIfAvailable()` + 内容 `.padding(.horizontal,18)`；slot6 window width 227→263、x−18（边框原位）。悬停高亮（含阴影）可越出边框。

---

### v0.3.50 · 战斗左右列悬停高亮出框
- 用户：“左右侧鼠标移上去要能超出边框（和构筑对战记牌器一样）”。0.3.40 给 `liveColumn` 加了 ScrollView（顶对齐）但没关 clip → hover 1.10 scale + glow 被列边框裁。
- 修复：`liveColumn` 的 ScrollView 加 `.scrollClipDisabledIfAvailable()`（左右两列共用此函数，一起修好）。
- 回归：`--arena-check` / `--live-check` / `--backend-self-test`。

---

### v0.3.51 · 回合进度线按回合方向镜像
- 用户：屏幕上“Turn 14 / 17:02 / 00:16 / 09:01 / 08:01”回合计时器的黄色进度条，“做成左右交替的：对手回合黄色从右往左变长，和我方回合对称”。
- `TrackerTimerPanel.timerProgressLine(progress, trailing:)`：对手调用 `trailing:true` → ZStack `.trailing` 对齐/满宽 frame trailing；我仍 `.leading`，空槽时另一边不画。
- 验证：`--arena-check` / `--live-check` / `--backend-self-test`，并直接安装到刚结束的这局后屏幕。

---

### v0.3.52 · Counters/global-effect 图标用大图
- 用户发来 44×74 的小圆截图：“这个最好对应克苏恩的大图”。
- 该图是 `TrackerGlobalEffectPanel.effectRow` 的 28×28 圆形：原先用 `DeckbuilderTileBanner(cardID:)`（256×59 的牌库横幅图截圆，Be_013 的裁块看起来是橙糊）。
- 改为 `CardArtView(cardID:e.cardID,height:28).frame(28×28).clipShape(Circle())`（256x 卡 art，本地 MetaCardArtStore 或 zero-to-heroes 256x 回退）；保留圆形描边。`克苏恩，帝国之眼` = BE_013（10费古神，属 global effect）。
- 回归：`--arena-check` / `--live-check` / `--backend-self-test`。

---

### v0.3.53 · Season Recap 面板可拖动
- 用户：“左侧这个也要能移动”（截图是选牌阶段的 Season Recap 面板）。
- `ArenaOverlay` 的 NSEvent monitor 增加 panel1 命中：`draggingRecap`、独立 `recapOffset`、`recapDragStartOffset/MouseStart` → `moveRecapDrag` 用 mouseLocation 差值 → `recapFrame(area:w:h)`（原固定 `area.minX+8` + clamp），`show(1, frame:)` 使用；`deckIdentity` 变时和 deck offset 一起清零。
- 回归：`--arena-check` / `--live-check` / `--backend-self-test`。

---

### v0.3.54 · 留牌阶段两侧默认显示全
- 用户截图：mulligan 时左侧 ArenaDeckPanel(discard:true) 只到「7 羁押装置」、右侧 own column 的 Deck(26) 只显示4行。
- 根因：phase-entry auto-fit 只做一次；进入 mulligan 时首帧数据未齐（hand/deck entities 尚未 parse）→ 锁定了过小高度。
- 修复：`present` 里 slot<2 的 fit 条件加 `mulliganShould = state.scene=="GAMEPLAY" && state.match.phase == .mulligan`（每次 present都测 fittingSize，变了才改 heights），左右两侧（slot0/1）都是。其它 phase 仍按「切阶段 fit 一次，阶段内固定」。
- 另：留牌第4张 克苏恩的子嗣(BE_014) 的 Impact 为 – 是本地无样本（上一局 deck 没带它），不是识别失败。
- 回归：`--arena-check` / `--live-check` / `--backend-self-test`。

---

### v0.3.55 · 去掉战斗左右记牌器滚轮滚动
- 用户：“左右两侧记牌器鼠标滚轮能使其上下滑动不需要这个功能”。
- 0.3.40 为顶对齐给 liveColumn 加 ScrollView 带来滚轮滚动副作用。修：该 ScrollView 加 `.scrollDisabled(true)`（仍保留 `scrollClipDisabled` 给 hover 高亮出框、顶对齐）。
- 回归：`--arena-check` / `--live-check` / `--backend-self-test`。

---

### v0.3.56 · 重选新卡位置 + 第三张卡识别
- 用户截图：重选「为你的套牌选择新卡牌（1/5）」时 3 块（Drawn/Deck Impact + Pick rate/PR 6+）叠在卡面中间；要求“调整到卡牌正下方”。
- 原 formula redraft：gap=b.height*10/aspect, y=b.midY+gap*aspect*1.595（靠标题高度猜→会落在卡中）。
- 改：用该槽 OCR 卡名框 `anchorY = nameBox.midY + gap*aspect*0.62`，再取 3 个 y 的 median 统一（本次 .7704）；redraft only（普通 pick 不动）。
- 没识别：第三张 OCR 读成「3 ：蜿变幼龙」(*3蜿变幼龙*)，`lookup` 不过。修 lookup：去 leading digits，唯一 suffix match → `END_033 先觉蜿变幼龙`。arena-check 对截图现在 candidates ["CORE_DMF_067","WW_334","END_033"]，三 anchor y 一致 .7704。
- 回归：arena-check（合成 + 真实截图）、live-check、backend-self-test。

---

### v0.3.57 · 留牌显示全 / 牌库识别 / 滚轮 / 礼物标志
- “左右两侧记牌器鼠标滚轮…不需要” → `ArenaDeckPanel` 的 ScrollView 加 `.scrollDisabled(true)`。
- “留牌阶段两侧仍显示不全” → 0.3.54 的 `fitProbes` 对 mulligan 的 GeometryReader/ScrollView 只量到极小值→clamp120。改为 mulligan 阶段直接把 slot0/1 height = area.height−12（全高显示）。
- “右侧牌库无法识别 Unknown27” → redraft 后 `run.cards` 32 vs game deck27；`remaining` 的 `<=` 检查返回 nil。放宽：计数不一致也返回 best-effort counts（zone unknown=max(0,..)）。
- “火焰试炼的礼物标志上下交替” → `trackerCardDisplayOrder` 同 cost/name 返回相等（Swift sort不稳定 + Dict顺序变化 → 两条同名牌swap）。加 marker/count 的 tie-break（nil<"gift"）→ 顺序稳定。
- 回归：arena-check / live-check / backend-self-test。

---

### v0.3.58 · 右侧记牌器不可拉长拉短
- 用户：“我不希望右侧记牌器能拉长拉短”。
- `TrackerWindowContainer` 只在 `slot == 1` 加底部 `TrackerResizeGripView`；slot0 无 grip。
- `setTrackerHeight` 加 `guard slot != 0 else { return }`（no-op）。
- `checkWindows`：slot0 断言 grip==nil、调 setTrackerHeight(0) 高度不变；battle 时断言 slot1 仍有 grip。
- 回归：live-check（含 checkWindows）/ arena-check / backend-self-test；直接安装。

---

### v0.3.59 · 左右记牌器自由移动
- 0.3.57 mulligan 全高（h≈880）后，`present` 的 `rect.origin.y` clamp 在 `area.minY…area.maxY−h` → 只有 ~13pt 垂直空间 → 用户“无法移动”。
- 修：`if slot < 2 { rect.origin.x = rect.minX + anchor.x; rect.origin.y = rect.minY + anchor.y }`（完全去掉 area clamp），左右两列都能拖到任意位置（含部分出界；重启 app positions 归零恢复默认）。其它 slot 仍 clamp。
- 回归：live-check / arena-check / backend-self-test。

---

### v0.3.60 · 荒芜之地乱斗打手不算 Counters 全局效果
- 截图 Counters→Player 中「克苏恩，帝国之眼」正常，但多出「荒芜之地乱斗打手」。
- 根因：`isGlobalEffect` 的启发式 `text.contains("战吼") && text.contains("两次")` 把 WW_349（“战吼：…如果你已经发掘过两次…”）误判为全局效果。
- 修：删除该 `战吼+两次` 启发式（真正的 DEEP_020 深岩矿工布莱恩已在 effectSubtitles 白名单）。
- 回归：live-check / arena-check / backend-self-test。

---

### v0.3.61 · redraft 锚点（2x 真实输入）/ 结算单记牌器 / 图标
- 真实运行 `screencapture -l` 是 3024×1786(2x)，OCR 把顶部小字「选择新卡牌」当 heading → gap太小→candidates nil→回退 y .305（盖卡）。
- 改：redraft 选最长文字标题；x 容差 .70gap、候选score排序并跳过 pickrate/impact/PR 标签；anchor x=卡名框 midX，y=nameMid+gap*aspect*.78，median统一。蒸汽守卫 OCR→唯一1字差 lookup→TTN_468。
- Arena ended: hide LiveOverlay settlementColumn（带胜率）当 isArena&&!run.finished&&cards>=30；只留 ArenaDeckPanel（战士☆–）。

### v0.3.62 · 重选评分条闪动 + 克苏恩圆形 0/4 计数
- “位置基本对了，但是会闪动” → ArenaScan.stabilized 原仅 .legendary；扩展 .redraft（5px内沿用上次 scan → ArenaMetricLayer 不重建）。
- “克苏恩要用圆形计数插件且计数、盛满圆圈不要留白，类似构筑模式” → LiveMatch.counters 收 CTHUN_ABILITY1..4_USED；counterItems 当套牌含 BE_013/已打/场上有 → TrackerKnownCounterWidget value "used/4"；widget 的 cardID 图由 DeckbuilderTileBanner → CardArtView(height:58).frame(58).clipShape(Circle()) scaledToFill；isGlobalEffect 排除 BE_013。

---

### v0.3.63 · 留牌左侧 Pick rate 插件贴合内容底
- 用户：“选择起手牌阶段显示选取率的左侧插件底部要贴在卡牌底部” — 指屏幕左侧的 ArenaDeckPanel(discard:true)（不是中间三张牌）。
- 0.3.57 mulligan 把 slot0/slot1 都设成全高 → 左侧列表下方大片空白。改：slot1 = 20*N+24（N=run.counts.count，h≤19+1间距+25头），clamp [120, area.height−12]；slot0 仍全高。
- **自测**：`--live-check` 增 `checkArenaMulligan`：构造 GAMEPLAY + GT_UNDERGROUND_ARENA + .mulligan → 断言 slot1.frame.height == 20N+24 且 slot0 == height−12。PASS。

---

### v0.3.64 · 留牌阶段去掉上方 Pick rate/Impact 小框
- 用户：“另外检查选取起始手牌…展示起始手牌的上方有没有 pick and impacts 的叠层” → 确实有：LiveOverlay slot3 markers 用 ArenaMetricPanel(stage:.pick)（Impact/Pick rate/PR6+）画在起手牌上方。
- 修：present 的 slot3 条件加 `&& !state.match.isArena` → arena mulligan 不显示 marker；左 Pick rate 面板(slot1)保留；构筑 mulligan 的 Kept%/Impact 不动。
- 自测：checkArenaMulligan 加断言 `panels[3]?.isVisible != true`。live-check / arena-check / backend-self-test PASS。

---

### v0.3.65 · 右侧记牌器被拖出屏幕 → 至少80pt可见
- 用户：“右侧我的记牌器插件不见了”。`CGWindowList(.optionAll)` 查到 slot0 窗口 18628 在 (1254, −908) 251×881 → 完全在屏幕上方外面。0.3.59 按"自由移动"去掉 clamp 后，一次拖拽把右列丢出屏。
- 修：slot0/1 保留自由移动，但 clamp 到「至少80pt在 area 内」x/y 两轴；重启(新实例 positions=0) 恢复默认。
- 安装0.3.65后窗口回屏内：18783 (1254,127) 250×885、左侧 18784 (8,127) 250×885，均 isOnscreen。
- 回归：live-check / arena-check / backend-self-test。

---

### v0.3.68 · 战棋选英雄 Top4 标签对齐
- 用户截图：“选择英雄下边的 overlay 没有对齐”。OCR 量：卡片中心 .12/.365/.61/.85（步长 .243w），标签中心 .14/.37/.595/.82（步长 .227w）。
- 根因：`BGHeadsUp` 选英雄标签 x = cx + (idx−1.5)×h×0.30，spread 偏小；中心没问题（标题中心 .485）。
- 修：spread → h×0.322（×1.072）→ 新标签中心 .12/.365/.607/.85。
- 回归：live-check / arena-check / backend-self-test。

---

### v0.3.69 · 畸变怪（Aberrations）种族图标
- 用户：“畸变怪没做对应图像” — v0.3.67 的 BGTribeBadge 在无图的 Aberrations 上用 `eye.fill` 占位。
- Firestone 上游 `getReferenceTribeCardId`：Aberration → `CardIds.Zoatroid_BG36_098` → `cardart/256x/BG36_098.jpg`。下载后放入 `Resources/BGTribeIcons/Aberrations.jpg`（256×256，11,142 bytes）。
- BGTribeBadge.tribeImage("Aberrations") 现在命中；`--bg-check` → Tribe badges OK。
- 回归：--bg-check / --live-check / --arena-check / --backend-self-test。

---

### v0.3.70 · 多模式卡牌数据接入中文官方自动更新
- 用户：“帮我把酒馆战棋里英雄和战棋的数据重新配置好” + “每个模式都能自动接入官方最新的数据 从中文官方介入”。
- 现状：`ReferenceLibraryUpdater` 用 Firestone `cards_enUS` → 更新后卡名英文、无中文；bundled 中文库被覆盖。BG 英雄/战棋卡也随 RefLibrary（heroes/minions/trinkets）走同一源。
- 官方中文接口：`https://webapi.blizzard.cn/hs-cards-api-server/api`（来自 https://hs.blizzard.cn/cards 页面 JS）。
  - constructed POST `{page,page_size:200,set:"standard"|"wild",class:"all",...}` → 1323 / 6502
  - tavern POST 默认 → 877（hero 125, minion281, trinket242, anomaly81, quest75, reward38, spell35）
  - 官方卡片 `id` = **dbfId**（69521= CORE_CS2_072 背刺）→ 可 join Firestone raw。
  - `/constructed/set` 提供中文 set 名（name_en slug 归一化匹配，40/64 set 中文）
- 实现：`OfficialChineseCardSource`（分页 fetch），`ReferencePoolBuilder.build(chinese:)` 覆盖 cards/heroes/heroPower/trinkets/minions 的 name/text（nameEN 保留英文）；结构与 ID 仍来自 reference-data。
- 官方 API 不足：旧池/Timewarped minions（当前 isBaconPool 453, 官方只281）、heroPower 无 → 用 `cards_zhCN.gz.json` 按 dbfId 补缺口（官方优先）。
- 结果：cards 6469/6470 中文（唯一非中文是 `SCV` 本身名），heroes125/125，minions1913/1913，trinkets420/420，heroPower124/125（BGDUO_HERO_100 技能名官方占位 [x]）。
- 仍自动：启动 + 每24h `ReferenceLibraryAutoUpdater`；失败保留旧快照；UI source 文案更新。
- 回归：backend-self-test / arena-check / bg-check / live-check PASS。

---

### v0.3.71 · 真实 Firestone overlay 对照 + 首批对齐
- 用户发 12 张 Firestone 实机（18:12–18:40）截图要求逐项对照；逐屏对照写 `docs/87-REAL-FIRESTONE-OVERLAY-AUDIT.md`。
- 首批实现（BG）：`BGTimeline` 左侧回合线（game.rounds -> rival hero 头像 + 回合号）；BGPool 三 tab Cards/Mechanics/Comps（Mechanics 汇总当前池 keyword counts）；招募阶段 60s 倒计时 TimelineView。
- 仍 gap：Hero selection 大窗、Mulligan guide、APM、Recommended curves、BGOdds 精确格式、Session Recap 可拖。
- 与 craft/REA：craft 新 brief/plan/unknown；REA 当前为旧 FireBox target，不适用；对照依据=用户实机截图+Firestone 上游源码。

---

### v0.3.72 · Firestone overlay 第二轮对齐（六项 gap）
- Hero selection 大窗 `BGHeroSelectionWindow`（4 英雄卡 + tier list，默认 on）。
- battlegrounds.json 117 heroes（Firestone hero-stats，含 average/distribution/pickRate/tribeStats）。
- APM 面板（NUM_CARDS_PLAYED_THIS_TURN + 4s 窗口）；BGOddsView damage range + lethal；Session Recap 可拖；Mulligan guide header；strategy tips。
- 仍缺 hero-specific Recommended curves 数据（OSS 无）。
- 自测：backend/arena/bg/live PASS。

---

### v0.3.73 · Recommended curves 数据接口
- BGHeroCurveStore：本地对局自动推导（$games 触发）、hero_curves.json 覆盖热加载（3s）、API URL 缓存（hero_curves.api.json）。
- 优先级 local > api > derived；Hero selection 卡片显示 Best/Popular/T4 分布；Settings 加 API URL；CLI --bg-curves-check / --bg-curves-api；docs/88。
- 自动推导当前 2 heroes（BG23_HERO_303: 2-5-6, BG30_HERO_304: 2-5-7）。
- 自测全 PASS。

---

### v0.4.0 · ui1.pdf 设置窗口 + 构筑入口首轮
- 新 SettingsCenterView/SettingsCenterBackend + Resources/SettingsCatalog/settings_catalog.json（35 页，197 控件）。
- ShellView .general 改为整屏设置窗口；settings catalog 本地热加载 + settingsCatalogURL API；查询/持久化 settings_center.json。
- Constructed tabs 中文化+顺序，新增「卡牌」tab(ReferenceCardLibraryView)；ConstructedMetaBackend cache + API 刷新。
- 逐页对照 docs/89；后端审查 docs/90；仍是首版，未到像素级完全一致（PDF 逐项 gap 记录）。
- 自测 PASS。

---

### v0.4.1 · ui1.pdf 全量设置树 + 真实交互
- esbuild bundle Firestone settingsDefinition + zhCN i18n → 全量 settings_catalog.json（40页/449项）。
- data 页「本机浮层开关（立即生效）」接真实 UserDefaults/BGStore/ReferenceLibraryAutoUpdater。
- Constructed filters 中文；ConstructedMetaBackend 24h 自动刷新。
- 自测 PASS。

---

### v0.4.2 · Constructed 对齐 step 1
- My Decks 两行筛选（所有地区/所有模式/所有时段/所有分段/所有职业/按最近使用排序/搜索/所有回放 + 使用职业图标）。
- 空态：flask + 暂无记录 + 提示句；去掉记牌器 tab；解锁环境套牌类型；Meta 表头中文。
- 自测 PASS。未完成：环境套牌/类型/统计/排名/构筑页面本体重做。

---

### v0.4.3 · My Decks 三轮位置核验
- pass1 发现 All ranks/宽 16% vs 12.4%/空态多余内容/__no_such_deck__；pass2 修 rank 中文化+比例+清空态; pass3 按参考实测修回 0.124/0.117/0.136/0.087。
- 截图 /tmp/firestone-045-now{,2,3}.png，对照 P45_1。
- 自测 PASS。

---

### v0.4.4 · 环境套牌对齐
- meta 筛选/默认值中文化 + 两行布局; 列序改对; 卡图从 coreCards.id 后缀取 id。
- 自测 PASS。

---

### v0.4.5 · Constructed UX
- Constructed 全页右侧「无回放」sidebar (300pt)；环境套牌表头可点击排序；行 hover。
- 自测 / 构建通过。

---

### v0.4.6 · Constructed UX 跑通
- all My Decks view-only filters now wired (heroClass mapping, sort, replay filter, class icon toggle).
- shared applyMyDeckFilters + --constructed-ux-check passed on real data.
- 自测 PASS.

---

### v0.4.7 · 环境套牌类型 + 全屏
- archetypes 从 Premium 锁屏改为 PDF 表（聚合/筛选/核心卡）。
- 启动最大化到 visibleFrame 修小窗裁切。
- 自测 PASS。
---

### v0.4.8 · 统计页 + 下拉交互
- stats filters 中文化 + P63 布局；FSFilterMenu coordinator (only one open) / opaque / Esc dismiss.
- 自测 PASS。
---

### v0.4.9 · 小窗一致
- WindowSizeGuard 监听 didResize，<1200×760 回 visibleFrame; cua 实测 FSFilterMenu 互斥。
- 自测 PASS。
---

### v0.5.0 · 等比缩放
- 删除强制回满屏的 WindowSizeGuard；GeometryReader scaleEffect 窄窗等比。
- 自测 PASS。
---

### v0.5.1 · 最小尺寸
- NSWindow minSize/contentMinSize 被 SwiftUI 种成 980×712 → 手动设 480×360。
- 自测 PASS。
---

### v0.5.2 · 下拉真不透明
- ZStack Rectangle(menuBackground)+ScrollView；cua 验证前后对比。
- 自测 PASS。
---

### v0.5.3 · 行级 zIndex
- row1=3 row2=2；菜单不再被下一行 filter 文字覆盖。
- 自测 PASS。
---

### v0.6.0 · 构筑卡牌
- 拼装 vs 发现；使用次数后端 recordUsage/ingestAllLocal；JSON 持久化。
- 自测 PASS。
---

### v0.6.1 · 发现卡图
- 自建 loader + cache；discover 截图确认出图。
- 自测 PASS。
---

### v0.6.2 · 工具栏 + 发现页行
- 与记牌器同款 FirestoneDeckCardRow + hover detail；右上栏按截图。
- 自测 PASS。
---

### v0.6.3 · 发现行详情/宽度
- width 210; per-row overlay detail centered; click-outside dismiss; pinned toggling.
- 自测 PASS。
---

### v0.6.4 · 行右移/溢出
- leading 8; vertical padding 4; spacing 0.
- 自测 PASS。
---

### v0.6.5 · 详情溢出
- scrollClipDisabled 允许 hover detail 溢出；cua 实测。
---

### v0.6.6 · 全局详情
- row rect preference + outer overlay `.position`；clamp y；forceHover active。
- 自测 PASS。
---

### v0.6.7 · toolbar 贴顶
- overlay topTrailing + padding top2/trailing24。
---

### v0.6.8 · 拼装无详情
- 拼装卡牌纯展示，点击不弹详情；发现保持。
---

### v0.6.9 · 构筑套牌
- 职业徽章进分类框；首次空卡组。
---

### v0.7.0 · 多选过滤
- MetaMultiFilterMenu + heroClasses/archetypes sets。
---

### v0.7.1 · 对齐
- menuWidth 180 = box width。
---

### v0.7.2 · 类型页多选
- archetypes view same multi menus; hero width180=box.
---

### v0.7.3 · toolbar 缩小/贴顶
- scale .9; trailing 12; offset -38。
---

*本文件由 v0.7.3 的竞技场迭代后整理并提交到 GitHub。*


## v0.3.66

[酒馆战棋阶段版](86-BATTLEGROUNDS.md) 接入本地战棋对局、独立数据库、战斗模拟和首批浮窗。文档记录图库编号、可选依赖和未完成项。

## v0.3.67

战棋种族图标统一居中裁切，清除原图两侧白边。英雄列表使用深紫色底环与浅粉色名次改善弧线，行背景延伸到右边缘。战棋页面与随从池隐藏系统滚动条，保留滚动操作。详见[种族数据说明](86-BATTLEGROUNDS.md#v0367)。
