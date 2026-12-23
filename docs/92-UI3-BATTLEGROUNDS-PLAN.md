# ui3.pdf 酒馆战棋 UI — 逐页交互逻辑审查（v0.7.12 起点）

来源：`/Users/wanghan/Documents/ui3.pdf`，19 页，595×842pt 纵向，每页上下 2 张 16:9 截图 → 共 38 屏。
渲染：`/tmp/ui3/hp001..019.png`（2395×3390）；半屏 OCR：`/tmp/ui3-ocr/pNNN_{1,2}.txt`。
页码 #1 = 上半屏，#2 = 下半屏。

## 0. 结论（先读）

- 原软件酒馆战棋 **只有 8 个中文 tab**（从左到右）：
  `你的统计概况` `英雄` `流派` `卡牌` `等级` `精彩对局` `排行榜` `模拟器`
  当前 v0.7.12 是 13 个英文旧 tab（Heroes/Live stats/Hero Library/Quests/Trinkets/Cards/Minions/Rating/Records Broken/Perfect Games/Leaderboards/Simulator），需替换。
- 顶部一排筛选（随 tab 不同）：mode、patch、time、tribes、ranks、turns、heroes、comps、region。
- 下拉分三类：
  - 单选：mode / patch / time / ranks / turns / hero-type / region（选中行左侧勾 ✓，点击即选中并收起）。
  - 复选：tribes、comps、turns（方框 checkbox，底部粉色 `清除` / `应用`，应用后才过滤）。
  - 开关/toggle：`True rank`（英雄页）、`Show each match`（等级页）、`Group per day`。
- 所有过滤均联动当前 tab 的列表/图表。无数值时显示空态（盾牌 + 暂无记录 + 引导文案）。
- PDF 有一张乱入的非 BG 截图：**P2 上 = 构筑 天梯排名**，审查时忽略，不作为 BG 目标。
- 页面底色沿用当前；报表头右上角时间 `Last updated N hours ago · Total games 886,707`。
- 无 `Live stats` / `Hero Library` / `Quests` / `Minions` 独立 tab：原版没有这些入口。

## 1. 19 页/38 屏 映射

| 页 | 上屏 | 下屏 |
|---|---|---|
| P1 | 你的统计概况 · 英雄 · 酒馆战棋 · 补丁37.2.2 · 空态（Highest Rating – / Matches 0 / Time played 0h0m） | 同页，第一个筛选改成「饰品」，空态 |
| P2 | **非 BG**：构筑天梯排名（忽略） | 你的统计概况 · 有数据（Highest Rating 2508 / Matches 1 / Time played 0h5m；Hero 行 Ambassador Faelin 7.00 / 1 / Net Rating -49） |
| P3 | 你的统计概况 · 第一个筛选（Hero/Trinket）下拉展开 | 你的统计概况 · 饰品 variant（有数据） |
| P4 | 你的统计概况 · mode 下拉展开（Battlegrounds / Battlegrounds Duos） | 同页 · patch 下拉展开 |
| P5 | 你的统计概况 · time 下拉展开（All time / Past 30 days / Past 7 days / Past 3 days） | **英雄** 页 · 有数据默认态 |
| P6 | 英雄 · mode 下拉展开 | 英雄 · time 下拉展开 |
| P7 | 英雄 · tribes 复选下拉展开（All tribes, Aberrations, Beasts, Demons, Dragons, Elementals, Mechs, Murlocs, Naga, Pirates, Quilboar, Undead; 清除/应用） | 英雄 · ranks 下拉展开 |
| P8 | **流派** 页 · 默认（补丁37.2.2 / All ranks；Powered by Experts / Slyders 两宣传卡；Composition / Rating / Difficulty / Core cards / Add-ons 表） | 流派 · time 下拉展开 |
| P9 | 流派 · ranks 下拉展开（Top 500/5700+、Top 2500/6700+、Top 10%/7800+ 等） | 流派（筛选后的状态） |
| P10 | **卡牌** 页 · 默认（补丁37.2.2 / Minions / All tribes / 等级 / All turns / All ranks / Search card；按 Tavern Tier 分组；列 Card · Impact） | 卡牌 · 类型下拉展开（Minions / Spells / Timewarped cards） |
| P11 | 卡牌 · tribes 复选下拉 | 卡牌 · Tavern Tier 下拉展开 |
| P12 | 卡牌 · turns 复选下拉（All turns / Turn 1…Turn 10） | 卡牌 · ranks 下拉展开 |
| P13 | **等级** 页 · 默认（Battlegrounds / Patch 37.2.2 / Show each match；Rating 面积图；右栏 Last 1 replays + Watch/Copy link） | 等级 · mode 下拉展开 |
| P14 | 等级 · time 下拉展开 | 等级 · Show each match 下拉展开（Show each match / Group per day） |
| P15 | 等级 · patch 下拉展开 | **精彩对局** 页 · 默认（All heroes / All tribes / All cards / All comps；日期分组 Perfect! 行；Watch / Copy link） |
| P16 | 精彩对局 · heroes 下拉展开（列表含英雄名+头像、搜索） | 精彩对局 · tribes 复选下拉 |
| P17 | 精彩对局 · cards 下拉展开 | 精彩对局 · comps 复选下拉（大列表，清除/应用） |
| P18 | **排行榜** 页 · 默认（Battlegrounds / Europe / Search player；Rank / Rating / Name；Last updated 3 hours ago） | 排行榜 · mode 下拉 |
| P19 | 排行榜 · region 下拉（Europe / Americas / Asia-Pacific） | **模拟器** 页 · 棋盘/Add teammate/win-tie-loss/Import/Copy/Reset/Clear |

## 2. 每个 tab 的交互逻辑

### 2.1 你的统计概况 your-stats（P1–P5）
- 顶部 picker：**类型筛选 = Hero / Trinket**（两个 variant 布局一致，仅第一筛选文字与列不同）。
- 通用筛选：mode（Battlegrounds / Battlegrounds Duos）、patch（37.2.2 等）。
- 3 张统计卡：`Highest Rating`、`Matches`、`Time played`（空 -> `–` / `0` / `0h 0m`）。
- 记录表：`Hero | Placement | Games played | Net Rating | Placement Distribution`（分布为 8 条小竖条）。
- 空态（P1）：中央盾牌 art + `暂无记录` + 「当前筛选条件下没有数据。如果你试图获取饰品数据，请进入“设置-通用-数据”删除缓存以刷新数据。」
- 筛选改变 -> 重算 cards/table；无数据 -> 空态。time 下拉显示 `Last updated` 旁边时间。
- 数据：BGGame（hero, placement, ratingChange, duration/start）；trinket variant 用 trinket 数据（本地缺失时展示空态）。

### 2.2 英雄 personal-heroes（P5–P7）
- 顶部：mode / patch / tribes(复选) / ranks / `Search hero...` text field；右侧 `True rank` toggle 和 `Last updated N hours ago · Total games 886,897`。
- 表格：按 Tier 分组（Tier A / Tier B ...）；列 `Hero | Placement | Pick rate | Placement Distribution | Strongest when in Lobby | Net Rating? | Games played`。
- 每行：英雄头像+名字，放置/选取率，分布条，阵容小圆头像，Games。
- tribes 下拉：All tribes 常量 + 11 个 tribes；checkbox + 底部 清除/应用；应用后过滤表格并关闭。
- ranks 选项：All ranks / Top 500 (5700+) / Top 2500 (6700+) / Top 10% (7800+)。
- Search 只在输入时缩窄表；tier 标题隐藏空的 tier。

### 2.3 流派 compositions（P8–P9）
- 顶部：patch / time（All time / Past 30 days / Past 7 days / Past 3 days）/ ranks。
- 头部两宣传块（Powered by Experts / Slyders）固定。
- 表列：`Composition | Rating | Difficulty | Core cards | Add-ons`；组合名+小图标；Rating 用 S/A/B 徽章；Difficulty= Medium/Hard；Core cards/Add-ons 用圆头像行。
- 右上 `Last updated N hours ago`。
- 点击行 -> 组合详情（未在 PDF 中展开，可先不做）。
- ranks 同 2.2；time 下拉与 2.1 一致。

### 2.4 卡牌 meta-cards（P10–P12）
- 顶部：patch / type(Minions, Spells, Timewarped cards) / tribes(复选) / 星级(tavern tier) / turns / ranks / Search card。
- 表头：`Card | Impact`；按 `Tavern Tier 1..7` + 类型（Aberration、Beast、Demon、Dragon...）分组；每行 `Joyous 155,321 games` 等，右侧 Impact 值。
- 类型是单选，tribes/turns 复选（复选框 + 清除/应用）；turns 选项 All turns / Turn 1 … Turn 10。
- 右上 `Last updated 2 hours ago · Total games 886,707`。
- 搜索即时过滤卡牌名。
- 改动任意筛选 -> 重算 group list；无匹配 -> 无行。

### 2.5 等级 personal-rating（P13–P15 top）
- 顶部：mode（Battlegrounds / Battlegrounds Duos）/ time / patch / `Show each match` 下拉：Show each match 与 Group per day。
- 主体：左 Rating 面积折线（Y 2500–2560，当前最新 ~2560；底部时间轴）；右 `Last 1 replays` 列表（Watch / Copy link 小按钮）。
- 切换 time -> 图与 replays 同步；空数据 -> 空图/空列表。
- `Show each match` 选 Group per day -> 点合并按天。
- region？以截图为准本页未见 region（旧代码有）。

### 2.6 精彩对局 perfect-games（P15–P17）
- 顶部：All heroes / All tribes / All cards / All comps / ranks 的筛选；日期分组（Dec 23, 2026）。
- 每行：日期空，小英雄头像、`Perfect!`、英雄、core cards 圆头像、阵容组合名、Watch / Copy link。
- All heroes 下拉（可搜索、头像+名）；tribes 复选；All cards 下拉；All comps 复选（长列表 checkbox + 清除/应用）。
- 顶部日期按对局日期倒序分组；完全复制/观看触发本地事件（可先 flash）。
- 右上 `Last updated`。

### 2.7 排行榜 leaderboard（P18–P19 top）
- 顶部：mode（Battlegrounds / Battlegrounds Duos）/ region（Europe / Americas / Asia-Pacific）/ Search player text。
- 列表：`Rank | Rating | Name`，Rank 1..14 可见，行高交替背景；右上 `Last updated 3 hours ago`。
- 改 mode / region 重新加载；搜索按 Name 过滤；空搜索无结果 -> 空态。

### 2.8 模拟器 simulator（P19 bottom）
- 左侧/中央棋盘：Add teammate（上下两份 board）；hero portrait 圆、tavern tier、life、board minions 小圆、teammate 行。
- 中部：Simulate / win / Tie / Loss 概率条；`-`/`+`、dice、锁等小按钮。
- 底部：Import / Copy / Reset / Clear。
- 顶部没有 filters；顶部显示 "Simulator" 标题。
- 交互：Add teammate 增加/移除；点击 minion 可改；Import 打开 file importer；Copy -> 剪贴板；Reset -> 清空；Clear -> 清空结果；Simulate -> 用本地 BGSimulator 后端概率。

## 3. 共享组件 / 设计约束
- 过滤条 y ~96；tab 行是中文。
- 当前 `BGWorkspace` 的 controls 顺序：region -> mode -> tribes -> time -> sort…，与 ui3 顺序相反；需按每 tab 重排。
- `FSFilterMenu` 是单选，ui3 的 tribes/turns/comps 需要 checkbox 多选菜单（参考已做的 `MetaMultiFilterMenu` 样式，但底部按钮/列表宽度可变）。
- `FSFilterMenu` 菜单宽度=控件宽（所有职业已对齐）；ui3 下拉可更宽（tribes/comps 宽度约 200–300）。
- 各 tab 顶部统计文案：`Last updated ... · Total games ...` 右边对齐。
- 空数据组件：盾牌 + `暂无记录` + 说明文字。
- 切 tab 时保留自己的 filter 状态？按 ui3：新 tab 复原默认（只共享 patch）——先按各 tab 独立 @State 实现，不跨 tab 保留。

## 4. 实现顺序（先做 P0，再逐 tab）
1. tab 集换成 8 中文；`compositions` 加新 route/id；不用的旧 tab 从 tabs 移除（页面代码可留）。
2. 你的统计概况（P1–P5）：最高优先，空态/数据态 + 3 卡 + 表。
3. 英雄（P5–P7）：现有 heroes 表复用，筛选/下拉/中文。
4. 流派（P8–P9）：新页面。
5. 卡牌（P10–P12）：复用 cards 列表，补下拉。
6. 等级（P13–P15）：复用 rating 图。
7. 精彩对局（P15–P17）：复用 perfect-games。
8. 排行榜（P18–P19）：复用 leaderboard。
9. 模拟器（P19）：复用 BGSimulator。
10. 三自测 + docs/89/84 + version bump (v0.7.13) + release/install.
