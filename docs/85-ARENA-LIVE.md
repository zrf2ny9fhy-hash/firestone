# Firestone 0.3.43 · 竞技场实战浮窗

打开 Live Tracker → Constructed & Arena overlays。在炉石前台的选牌画面使用 macOS 屏幕录制权限识别中英文提示与牌名。截图只在本地处理，读完即删除。数据条始终允许鼠标穿透。关闭 Click through 后可以点击赛季切换、关闭回顾和排序表头。

- 选择英雄时在三位英雄的名字下方各显示 Pick rate 和 PR 6+，按职业取数，切换皮肤不影响统计。此阶段隐藏其他选牌面板，数据条允许点击穿透。
- “传说团队”单独识别为首选。按牌名横幅确定数据条的高度，再用每张牌的橙色宝石校准水平中心。宝石不清晰时沿用牌名定位。旧版误记的补选标记仅在当前轮还没有首选、牌表、对局或补选记录时清除。
- 首选显示 Impact、Pick rate、PR 6+。普通选牌和补选显示两行四项，展开连带牌时按列表行定位。
- 选牌牌表按费用排序，同卡合并。右上金色星号后是评分，保留一位小数。移除阶段显示 Pick rate、Card、Impact，点击表头可切换升降序。缺数据的项目排在末尾。
- 读取 Arena.log 的英雄、牌组 ID、选择记录和牌组快照。补选 ID 沿用原轮战绩，候选由三选一逐次补到五张。移除后的牌表由后续日志快照或开局完整的己方手牌与牌库校正。画面识别只切换叠层，不操作游戏。
- 竞技场起手及战斗复用构筑记牌器。胜负、对手职业、首选传说牌和评分进入本地竞技场历史，不写入构筑胜率或段位。客户端 Arena → Runs 展示本地记录。其他原型统计页独立。
- Season Recap 按 12、11、10、9、6–8、3–5、0–2 胜分组。上部平均值只统计已结束的轮次，下部可以查看当前轮。默认从安装后的本地记录开始，点击 season/all time 切换。客户端 New season 可手动开始本地赛季，旧轮次保留。如果提供了 season 字段，改由数据文件指定赛季。没有自动下载官方赛季边界。

## 本地对局统计

程序把本赛季的选项和对局写入 arena-runs.json。英雄和卡牌的选取率以完整识别的候选组为分母，仅在确认选中项后计数。连续识别同一画面不会反复累计。单张卡牌的分母只包含它实际出现的候选组。没有可靠选择记录的连带牌不会把随包入手计成主动选取。

每场非平局分别保存己方牌组和抽牌记录。仅用有完整 30 张牌表的游戏计算职业基准。每局每种牌计一次，不因重复携带、回手或重复抽到而加权。抽牌取战斗期间己方从牌库进入手牌且可识别的 Draw 事件，限开局牌表中的卡牌 ID。Drawn Impact 等于抽到该牌的胜率减职业基准，Deck Impact 等于携带该牌的胜率减职业基准，单位为百分点。单列 Impact 优先用传入的单列值，缺省用 Deck Impact。差值描述关联，不能推断因果。

初选尚未确认模式时，个人样本按职业汇总。确认模式后影响值按模式和职业分组。英雄六胜率按该职业达到至少六胜的已结束地下竞技场轮次占比计算。卡牌六胜率统计已选中或曾出现在有效牌表中的卡牌，每轮至多计一次。普通竞技场、进行中的轮次和无法确认结束的轮次不计入六胜率。切换赛季后保留历史，重新累计。

选取率与六胜率在 50% 及以上为绿色，低于 50% 从黄色向红色渐变。Impact 正数为绿色，零为黄色，负值按绝对值连续向红色渐变。无样本以蓝灰色短横线表示，区别于有样本的 0%。

## 本地数据接口

文件均位于 `~/Library/Application Support/FirestoneUIPrototype/`。程序写入 `arena-runs.json`。统计提供者还可读取可选文件 `arena-stats.json`，选牌期间检测文件变动。文件中提供的指标优先，缺少的指标由本地对局补齐，均无样本时显示短横线。下列数据仅说明格式，不随应用写入。

```json
{
  "season": "example",
  "heroes": {
    "Warrior": {"pickRate": 39.4, "pr6": 20.6},
    "Priest": {"pickRate": 33.5, "pr6": 15.0}
  },
  "aliases": {"EXAMPLE_ALT": "EXAMPLE"},
  "classes": {"Underground/Mage": 50.0},
  "cards": {
    "EXAMPLE": {"games": 200, "wins": 110, "drawn": 100, "drawnThenWin": 52, "impact": 5.0, "pickRate": 48.0, "pr6": 17.5},
    "OTHER": {"deckWinRate": 51.5}
  },
  "scopes": {
    "Underground/Mage": {"OTHER": {"deckImpact": 1.5}}
  }
}
```

可单独提供 heroes。键为职业英文名，例如 Warrior、Death Knight、Demon Hunter。pickRate 为该职业出现时被选取的百分比，pr6 为选择后达到至少六胜的百分比，缺失或超出 0 到 100 范围的值显示短横线。英雄与卡牌数据分别读取。

卡牌键使用游戏卡牌 ID。模式取 Arena 或 Underground，职业用英文名。scopes 按模式与职业覆盖通用卡牌记录。所有率为百分数，影响为百分点。games 与 wins 是携带该卡的对局数和胜场，也可使用 decksWithCard 和 decksWithCardThenWin。drawn、drawnThenWin 为抽到该牌的对局数和胜场，也可直接填 drawnWinRate。已提供职业胜率和有效原始记录时，程序会重算 deckImpact 和 drawnImpact，缺少原始数据时可直接填差值。pr6 表示达到至少六胜的概率。Firestone 同名列的高胜场选取率另存为 highWinPickRate，不与 pr6 混算。后续适配器可以实现 ArenaStatsProviding，无需修改评分展示组件。

评分沿用 Firestone 的职业基准加平均 Deck Impact，按每张实际副本计权。等价于携带各卡的套牌胜率按张数平均。依次采用有效胜场与场次、deckWinRate、职业胜率加 deckImpact。缺任意一张的有效输入就留空，避免将缺失当零胜。抽到时影响、选取率和六胜概率不计入星级。评分不代表本轮实际战绩。

首选可能出现的可收藏英雄牌名称、费用等补充数据来自 [HearthstoneJSON](https://hearthstonejson.com/docs/cards.html)。选牌规则参见[暴雪 32.4 更新说明](https://hearthstone.blizzard.com/en-us/news/24205006)。

## 验证范围

运行 `swift build` 后执行 `.build/debug/FirestoneUIPrototype --arena-check`。可追加四张本地测试图路径，按首选、补选、连带、移除顺序检查 OCR。还应运行 --live-check、--integration-check 和 --backend-self-test。

已使用四张英文选牌图、中文选英雄裁剪图、完整中文炉石窗口和合成日志测试。未在完整真实竞技场轮次验证动态位置、中文美术字、重选撤销和新日志格式。图像遮挡、同名卡或本机缺少 Arena.log 时可能无法识别。不会读取隐藏手牌或代替玩家操作。图标依赖已有资源及远程图片服务，不可用时使用占位。
