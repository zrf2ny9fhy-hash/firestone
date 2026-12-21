# Firestone 0.3.41 · 竞技场实战浮窗

打开 Live Tracker → Constructed & Arena overlays。在炉石前台的选牌画面使用 macOS 屏幕录制权限识别中英文提示与牌名。截图只在本地处理，读完即删除。数据条始终允许鼠标穿透。关闭 Click through 后可以点击赛季切换、关闭回顾和排序表头。

- 首选显示 Impact、Pick rate、PR 6+。普通选牌和补选显示两行四项，展开连带牌时按列表行定位。
- 选牌牌表按费用排序，同卡合并。右上金色星号后是评分，保留一位小数。移除阶段显示 Pick rate、Card、Impact，点击表头可切换升降序。缺数据的项目排在末尾。
- 读取 Arena.log 的英雄、牌组 ID、选择记录和牌组快照。补选 ID 沿用原轮战绩，候选由三选一逐次补到五张。移除后的牌表由后续日志快照或开局完整的己方手牌与牌库校正。画面识别只切换叠层，不操作游戏。
- 竞技场起手及战斗复用构筑记牌器。胜负、对手职业、首选传说牌和评分进入本地竞技场历史，不写入构筑胜率或段位。客户端 Arena → Runs 展示本地记录。其他原型统计页独立。
- Season Recap 按 12、11、10、9、6–8、3–5、0–2 胜分组。上部平均值只统计已结束的轮次，下部可以查看当前轮。默认从安装后的本地记录开始，点击 season/all time 切换。客户端 New season 可手动开始本地赛季，旧轮次保留。如果提供了 season 字段，改由数据文件指定赛季。没有自动下载官方赛季边界。

## 本地数据接口

文件均位于 `~/Library/Application Support/FirestoneUIPrototype/`。程序写入 `arena-runs.json`。统计提供者只读取可选文件 `arena-stats.json`，选牌期间检测文件变动。未提供样本时显示短横线。下列数据仅说明格式，不随应用写入。

```json
{
  "season": "example",
  "aliases": {"EXAMPLE_ALT": "EXAMPLE"},
  "classes": {"Underground/Mage": 50.0},
  "cards": {
    "EXAMPLE": {"games": 200, "wins": 110, "impact": 5.0, "drawnImpact": 1.8, "pickRate": 48.0, "pr6": 17.5},
    "OTHER": {"deckWinRate": 51.5}
  },
  "scopes": {
    "Underground/Mage": {"OTHER": {"deckImpact": 1.5}}
  }
}
```

卡牌键使用游戏卡牌 ID。模式取 Arena 或 Underground，职业用英文名。scopes 按模式与职业覆盖通用卡牌记录。所有率为百分数，影响为百分点。games 与 wins 是携带该卡的对局数和胜场。pr6 表示达到至少六胜的概率。Firestone 同名列的高胜场选取率另存为 highWinPickRate，不与 pr6 混算。后续适配器可以实现 ArenaStatsProviding，无需修改评分展示组件。

评分沿用 Firestone 的职业基准加平均 Deck Impact，按每张实际副本计权。等价于携带各卡的套牌胜率按张数平均。依次采用有效胜场与场次、deckWinRate、职业胜率加 deckImpact。缺任意一张的有效输入就留空，避免将缺失当零胜。抽到时影响、选取率和六胜概率不计入星级。评分不代表本轮实际战绩。

首选可能出现的可收藏英雄牌名称、费用等补充数据来自 [HearthstoneJSON](https://hearthstonejson.com/docs/cards.html)。选牌规则参见[暴雪 32.4 更新说明](https://hearthstone.blizzard.com/en-us/news/24205006)。

## 验证范围

运行 `swift build` 后执行 `.build/debug/FirestoneUIPrototype --arena-check`。可追加四张本地测试图路径，按首选、补选、连带、移除顺序检查 OCR。还应运行 --live-check、--integration-check 和 --backend-self-test。

已使用四张英文裁剪图和合成中英文日志测试。未在完整真实竞技场轮次验证动态位置、中文美术字、重选撤销和新日志格式。图像遮挡、同名卡或本机缺少 Arena.log 时可能无法识别。不会读取隐藏手牌或代替玩家操作。图标依赖已有资源及远程图片服务，不可用时使用占位。
