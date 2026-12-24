# Firestone 0.9.30 · 构筑与竞技场浮窗

从换牌进入对战后，构筑沿用同一套紧凑牌表、计时器和中文计数器。起手保留率、影响和调度总览随换牌结束关闭。此版更新了 0.9.29 中场攻的实现。

## 操作

| 部件 | 行为 |
| --- | --- |
| 场攻 | 剑标圆盘中显示当前场攻。上方对应对手，下方对应自己。直接拖动任意一个，双击该圆盘恢复默认位置。每侧独立保存，构筑与竞技场分开记忆。全局锁定位置或鼠标穿透开启时，普通拖动受限。 |
| 出场顺序 | 双方的随从和地标都显示在卡框上方的正中央。图标缩放时按半径留空，嘲讽外框额外留空。顺序沿用当前场上实体的入场先后，和手牌抽到的回合分别计算。卡位变动时自动重排，忽略旧的手动卡位偏移。 |
| 牌表 | 我方高度跟随实际内容，保留卡行尺寸和顶边。展开 Other、手牌、场上和发现分区时自动延长，超过可用高度后滚动。同名合并时标题显示总张数。 |
| 顶栏 | 反馈打开项目问题页面，不会代为发送。齿轮直达对应一侧的设置。减号收为图标，点击图标展开。关闭需先确认，仅本局隐藏该侧。通过 Live Tracker 菜单的 Reset windows 可恢复全部默认位置和可见状态。 |
| 名称与统计 | 有套牌代码时复制代码，否则复制当前牌表中可识别且未标为衍生的卡牌清单。无内容时禁用。手牌和牌库总数有提示。两种胜率均启用且有对局样本时，指向胜率行可查看对战当前职业的数据，移开恢复套牌胜率。 |
| 发现区 | 在你的套牌设置开启。按本地日志中我方公开的选项顺序显示，选择结束自动收起。不补全未知选项或对手卡牌。 |
| 死亡骑士符文 | 每侧独立开关。我方读取已识别套牌，对手仅根据公开、未标为生成或变形的场上和墓地卡牌推断最低需求。空位表示未知。 |

## 验证与边界

- 在五种窗口尺寸测试默认场攻与牌表、计时器和计数器的位置。用离屏窗口发送普通鼠标按下、移动、松开和双击事件，检查每侧独立移动、跨阶段保留及复位。
- 回放一局构筑的 16 个行动回合，检查 Other 增减、折叠、可用高度和滚动。对照另一局随从、嘲讽和地标同排的游戏画面检查标记。用真实选择事件检查三张卡的显示与清除。
- 运行 `--live-check`，以及 `--settings-check --integration-check --feeds-check --settings-audit`。位置测试覆盖双方每排 1 至 7 个单位及四档缩放。未在新开的在线对局中逐项对照全部交互。卡位以当前窗口与游戏区域比例定位，动画、特效和特殊边框可能造成短暂偏差。
- 设置审计中的 active 表示有功能接入，不保证所有场景经过实战验证。以下项目仍仅保存设置。发现选项列表和发现时的统计建议是不同的功能。

### 三类模式仍待接入的设置

| 页面 | 设置 |
| --- | --- |
| decktracker-global | 交易后重置位置 |
| decktracker-global | 显示卡牌数值变化 |
| decktracker-overlays | “发现”建议 |
| decktracker-overlays | 发现时的卡牌数据 |
| decktracker-your-deck | 显示牌库顶 |
| decktracker-your-deck | 显示牌库底 |
| decktracker-opponent-deck | 加载已知卡牌列表 |
| decktracker-opponent-deck | 加载AI套牌 |
| decktracker-opponent-deck | 显示牌库顶 |
| decktracker-opponent-deck | 显示牌库底 |
| decktracker-opponent-deck | 当好友列表展开时隐藏 |
| decktracker-opponent-deck | 猜到的卡牌 |
| decktracker-opponent-deck | 手牌增益 |
| decktracker-opponent-deck | 顺序信息 |
| decktracker-mulligan | 当好友列表展开时隐藏 |
| battlegrounds-overlay | 显示饰品提示 |
| battlegrounds-overlay | 显示饰品数据 |
| battlegrounds-overlay | 显示时空扭曲统计数据 |
| battlegrounds-overlay | 显示任务统计数据 |
| battlegrounds-overlay | 小组件尺寸 |
| battlegrounds-battle-odds | 使用云端战斗模拟器 |
| battlegrounds-minions-list | 显示伙伴 |
| battlegrounds-minions-list | 包括随从类型专属饰品 |
| battlegrounds-session-widget | 当好友列表展开时隐藏 |
| arena-general | 当好友列表展开时隐藏 |
| arena-general | 发现时的卡牌数据 |
