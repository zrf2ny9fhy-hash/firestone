# 从黄金棋坛、主播和精彩对局中学习

训练问题是「选手只看到当前局面，下一步会做什么」。优先收录同一构建号下连续的第一视角对局，保留低名次、没有转型成功和提前出局的样本。比赛积分、赛点规则可能改变风险偏好，先整站隔离做对照。赛事、天梯和主播样本使用同一动作词表。来源标签只用于审核、分组和复盘。

## 候选目录

[13 位主播与赛事的分组计划](STREAMER-ROSTER.md)列出各自房间、观察题目和留出安排。客户端 v0.10.38 对已识别的批次导出 `sourceCode`。生成模板会预填目录编号、来源类型和分组建议。权限仍为 pending，选手、比赛视角和版本需要逐局确认。

下面仅登记公开的目录或公告。尚未核实训练权限、准确构建号和连续视角，没有下载或用于训练。

| 候选 | 已核实的范围 | 还需要什么 |
| --- | --- | --- |
| [黄金棋坛重庆站公告](https://hs.blizzard.cn/news/20260402/40864_1294452.html) · [暴雪游戏频道 Day 2](https://www.bilibili.com/video/BV1nwoFB3E4E/) | 2026 年 4 月酒馆战棋。目录含晋级阶段和决赛，另有表演赛 | 优先找晋级阶段选手全程录像，与决赛对照。排除表演赛 |
| [黄金棋坛杭州站公告](https://hs.blizzard.cn/news/20260807/40864_1310488.html) · [暴雪游戏频道 Day 1](https://www.bilibili.com/video/BV1ur826dEqR/) | 2026 年 8 月酒馆战棋，含早期淘汰赛 | 核实有无连续选手视角，不能依据赛事时间推定补丁号 |
| [黄金棋坛厦门站公告](https://hs.blizzard.cn/news/20261204/41122_1322050.html) | 2026 年 12 月，公告说明战棋第 15 赛季 | 优先查完整录像、使用许可和游戏构建号。只有赛程不能生成样本 |
| [全民石力赛全国总决赛](https://www.bilibili.com/video/BV1YacweXEVK/) | 混合赛事，目录中第四部分是战棋决赛 | 单独核实战棋部分，不能混入构筑对局 |
| [原版 Firestone 回放功能](https://www.firestoneapp.com/premium) | [本项目现有许可](https://github.com/zrf2ny9fhy-hash/firestone/blob/8074ba66e38a0071048be2e1b4a1ba4944956bbf/Sources/FirestoneUIPrototype/FirestoneAccess.swift)仅含部分汇总展示。[已有解析](https://github.com/zrf2ny9fhy-hash/firestone/blob/8074ba66e38a0071048be2e1b4a1ba4944956bbf/Sources/FirestoneUIPrototype/BGCommunity.swift)只提取摘要和最后阵容 | 待另行核实数据使用范围、版本、操作前完整状态和动作时序。本工具拒绝此来源，不请求接口、不读缓存 |

核对赛事时，优先询问主办方或权利人能否提供匿名、无导播切镜的个人录像，是否允许本地抽帧、人工标注、评测、更新模型和保留权重，分别记录使用期限和撤回要求。只允许观赛的材料留在目录。与授权有关的文件、账号、视频、网址和解说内容都不放进训练清单。

## 如何分组

1. 只用能确认使用范围的素材。排除转播切镜、全知观战信息、遮挡、快进和跨回合窗口。剪辑里的连续一段，只有能核实同一选手、同一局和没有提前展示答案时才可列入独立挑战集。最终阵容截图无法还原操作次序。
2. 在正式版完成[三帧审核和导出](VIDEO-SHADOW.md)。按游戏构建号分别处理。输入三帧均早于动作结果，事后核对帧不得作为输入。
3. 在实验分支根目录，将 CLIPS 设为导出的本机清单路径，SOURCES 设为仓库外一个新文件的路径。每局只填一行来源信息，同局不同采样批次共用这一行。下面命令只生成模板，不能凭模板证明许可。

```sh
python3 AITrainer/video_sources.py "$CLIPS" "$SOURCES"
```

模板起初全部待确认。下面展示虚构的记录。M01 是学习局，M02 是普通留出局，M03 是额外的挑战局。

```json
[
  {"game":"M01","build":"37.2.258741","kind":"stream","mode":"bg-solo","match":"L1","origin":"S1","scope":"full","permission":"train","perspective":"player","continuous":true},
  {"game":"M02","build":"37.2.258741","kind":"tournament","mode":"bg-solo","match":"L2","origin":"S2","scope":"full","permission":"evaluate","perspective":"player","continuous":true},
  {"game":"M03","build":"37.2.258741","kind":"personal","mode":"bg-solo","match":"L3","origin":"S3","scope":"highlight","permission":"evaluate","perspective":"player","continuous":true}
]
```

- `game` 和 `build` 与客户端导出逐局对应。`kind` 允许 personal、stream、tournament，分别表示本人对局、主播、赛事。只接收 bg-solo 单人战棋。
- `sourceCode` 与客户端记录一致，未知留空。`player` 标记匿名选手，跨赛事、跨平台同一人使用相同编号。只要使用了目录编号或选手分组，就要补齐同批所有主播和赛事记录的选手编号，含未在目录中的选手。旧清单两项都没有时仍按原分组检查。
- `match` 标记该桌的那一局。相同对局的多个视角、剪辑、转播和跨平台转载共用编号，每次只取一个版本。不同轮次另编号。`origin` 按同一赛事站点、同一主播或同一次本机录制分组，不得跨学习、留出和挑战三类。跨平台的同一人或同场比赛需先人工合并分组。三个编号只用 1 至 48 个英文字母、数字、下划线或短横线。
- `perspective` 为 player、`continuous` 为 true 表示核实了本人视角且保留的窗口连续。完整录像可标 full，经过精选的片段标 highlight。只评测的资料填 evaluate，同时允许本地学习和相应评测的填 train。未知项保持 pending，使用前先排除相应素材或补齐核实。
- 这些字段是人工声明，程序无法自动识别谎报、误标、改名重编码、画面内字幕剧透或跨次实验的编号变化。保留本机分组记录，撤回素材时删除相关导出与衍生权重后重训。不要将模板与私有记录提交到仓库。

指定普通留出局。下面的 NEW_OUTPUT 指向仓库外尚不存在的目录。精选片段自动隔离，无需写进 holdout。需至少一局学习和一局普通留出。

```sh
python3 AITrainer/video_shadow.py "$CLIPS" "$NEW_OUTPUT" \
  --source reviewed --sources "$SOURCES" --build 37.2.258741 --holdout M02
```

`video_sources.partition_sources` 在读取图片内容之前验证来源。整局的学习顺序由样本清单第一次出现的顺序决定。先在一局所有决策上预测，再揭晓、更新，最后独立评测普通留出局和高光。选取哪个来源做留出应提前固定。报告只保留数字编号和粗分类，不写来源分组和同桌编号。高光成绩只反映这些挑选出来的局面。

## 测试记录

将 60 条合成窗口按 4 组学习、1 组完整留出、1 组模拟精选分开，种子 42、43、44 各运行一次，每组训练两轮。普通留出和精选各有 10 条，三个种子末轮各自首选命中都是 1 条，前三分别为 3、3、4 条。合成数据只用于验证软件。测试还单独改动挑战集的答案，比对每个参数张量和普通留出的每轮预测，确认两者完全相同。

在 AITrainer 目录执行 `python3 -m unittest -v test_video_sources test_video_shadow test_price_walkforward`。查看[真实本机操作的独立复盘](VIDEO-SHADOW.md)可对比卖出与刷新后模型的选择。该实验使用自有结构化历史数据，和视频训练分开。
