# Firestone 0.9.2 · 酒馆战棋

[评分、回放、阵容与手动重连](93-BG-REPLAYS-0.9.2.md) · [浮窗操作、推演与数据库](92-OVERLAYS-0.7.12.md)

打开 Battlegrounds，齿轮控制浮窗，也可补录本地名次、地区、种族和前后评分。选牌时需允许屏幕录制以读取种族。游戏窗口位于前台且启用 Live Tracker 时显示浮窗。开启鼠标穿透后，战棋重连按钮仍可单击。

## 采集与数据

- LiveFeed 从 GameState 获取对局数据，另用 PowerTaskList 的战斗标签同步动画。每局以日志目录和创建时间为键，区分真实玩家、酒馆老板、英雄实体和战斗复制体。招募和战斗分别处理，优先在对手场面复制完成时记录阵容。日志常早于动画结束，因此赔率短时保留。切换到其他模式后隐藏。
- 本地 Application Support/FirestoneUIPrototype/battlegrounds.sqlite 的 bg_games 保存时间、模式、英雄、名次、前后评分以及包含各轮场面、攻防顺序和玩家状态的 JSON 快照。重复读取同一局覆盖写入。尚未结算或没有名次的局不纳入个人统计。数据库与构筑、竞技场分开。已有本地记录可通过设置补齐缺失数据。
- 点击导入可以读取可信的 UTF-8 JSON。外部统计按全时段单人模式读取，缺数据时展示本地样本或空值。示例字段见 BGImport 和 BGGame，日期用 ISO 8601。统计导入保存在同目录 battlegrounds.json，重新导入会替换外部统计。不要上传本地记录。
- 可选数组有 heroes、cards、quests、rewards、comps、leaderboard 和 games。各统计行以 id 匹配，可选 name、games、average、distribution、tribes、impact、tier、strategy、cards、achievements、rating。distribution 按 1 至 8 名顺序，数值单位为百分比。opponents 是本局英雄 ID 到评分的本地映射，不提供全球实时查询。示例使用虚构标识。

```json
{"heroes":[{"id":"example","name":"Example","games":2,"average":2.5,"distribution":[50,0,0,50,0,0,0,0]}],"comps":[{"id":"example","name":"Example","cards":["example-minion"]}]}
```

个人英雄页按已完成对局计算。Cards 的本地 Impact 为总体平均名次减该随从参战局的平均名次，同一局只计一次。Perfect Games 当前采用第一名且所有已记录回合都获胜的严格口径。Watch 提供战斗记录和阵容浏览。模拟结果与实测结果独立。

## 模拟器

Apple Silicon 上运行 tools/bg-engine/install.sh 可单独安装锁定版本的 npm 依赖和卡库，需要 npm。第三方模拟器不随安装包再分发。运行时通过 JavaScriptCore 调用本机 @firestone-hs/simulate-bgs-battle 2.1.7，实时推演每轮最多 49,999 次，按耗时提前停止。未安装或运行失败时使用基础估算，支持嘲讽、圣盾、风怒、毒性、剧毒、简化复生和伤害上限，缺少特殊卡牌脚本。Simulator 显示引擎和实际次数。播放示例使用基础算法。模拟器可从本地记录导入阵容、添加或修改随从、右键移动、复制与粘贴单回合 JSON。

## 图库映射和后续验收

| 编号 | 现有实现 | 仍需验证或补齐 |
|---|---|---|
| 032–036 | 英雄、详情、按回合图、历史阵容 | 分段、异常、全服级别与提示气泡，背景与间距 |
| 037–043 | 任务与奖励、卡牌、个人统计、评分、完美对局、模拟器 | 外部统计源、自动读分、完整逐帧回放、全局效果编辑 |
| 044–050 | 战斗概率、阵容池、阵容导入、对手悬停、会话战绩 | 自动阵容推荐、原版逐步动画、各比例定位 |
| 051–057 | 日志标签计数、手动标记商店随从、种族、英雄、评分与成就导入 | 专项计数器、成就图章、可靠实时对手身份和评分 |
| 058–063 | Live stats 选英雄、对手、血量、阵容、战后与模拟入口 | 独立多窗口行为和双打完整队友数据 |

选英雄、招募与战斗期间可手动断开炉石进程的现有网络连接，由游戏尝试重连。支持按同局信息合并跨会话记录。未读取游戏进程内存。模拟器输入缺少隐藏手牌、部分附魔、异变、队友及技能状态，结果仅供参考。旧版 Profile 等外围页面仍有原型数据。页面尚未完成逐像素验收。

## 测试

运行 swift build，再执行 .build/debug/FirestoneUIPrototype --bg-check，可追加选英雄 PNG 和包含 Power.log、LoadingScreen.log 的炉石会话目录。默认在临时目录验证数据库恢复和模式隔离。仅显式追加 --save-bg-result 才将最后一局已完成结果写入正式战棋库。也需要运行 --integration-check、--backend-self-test、--arena-check 以及带构筑会话目录的 --live-check。

## v0.3.67

英雄列表的 Best tribes 栏最多显示三个种族。浅粉色弧线从顶部顺时针延伸，长度表示该英雄在含此种族的对局中的平均名次改善量，相对于当前英雄列表中的最大改善量。搜索英雄不会改变弧长。

本地估计以该英雄在已知种族且已结算的对局中取得的平均名次为基准。某种族出现时的平均名次减去基准为负值时，说明名次有所改善。只有一局或种族组合没有变化时，仅显示已记录种族的深紫色底环。该统计应结合样本量解读。

导入英雄统计可增加可选的 `tribeStats` 数组。每项使用种族名称 `tribe` 及名次差值 `impactAveragePosition`，例如 `{"tribe":"Demons","impactAveragePosition":-0.18}`。旧版 `tribes` 名称数组仍可使用，只显示图标。

客户端和浮窗的种族图标共用圆形裁切。畸变怪使用 Firestone 参考卡 Zoatroid（BG36_098）的 cardart/256x 原画（Resources/BGTribeIcons/Aberrations.jpg）。运行 `--bg-check` 可检查单局、多个种族、导入数据、缺少基准和旧格式兼容性。
