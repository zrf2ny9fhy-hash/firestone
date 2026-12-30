# Firestone 本地训练实验

[卖后出牌与手牌选择](HAND-PLAY.md) 用 50 个连续出售片段练习卖前预判和卖后重读，并在 303 个双选局面比较时机与选牌。仅用于本地复盘。

[主播学习范围](STREAMER-ROSTER.md) 覆盖 13 位候选与单独的赛事频道。按选手隔离训练与评测，分别核对授权、视角和实际对局。目录数量与可训练样本量分开统计。

[连续运营共训](SHOP-COACH.md) 对照什么时候卖、卖谁、卖完买谁和要不要继续刷新。可直接指导动作及目标，揭晓后检查后续选择，指导支持本机导出和读回。

[站位共训与残血复盘](POSITION-LAB.md) 在同一阵容里试换两个位置，用旧对手复核，再揭晓当轮模拟。练习页支持点选、文字指导和撤销，偏好仅本页有效。

[转型后的两回合](HORIZON.md) 按战斗开场追踪血甲和阵容成长。先看一步、两步预测，再揭晓真实阵容、金币和核心随从的买入与打出时机。

[买哪张，怎么站](PIVOT-LAB.md) 单独评估购买目标，比较保留、单卡替换和双卡组合的即时战力。支持对同一阵容换位后复测，另列早期历史对手压力对照。

[郭枫荷、墨衣等选手的转型案例](STREAMER-PLAY.md) · [十六种流派与站位手册](FORMATION.md) · [血甲与核心牌对照实验](ROUTE-POLICY.md)。复盘页可筛选商店核心、补强或试转、低血甲、站位和买错的随从。

[连续运营训练与逐步复盘](CHAIN-POLICY.md) 分别评估要不要卖、卖哪张、接着做什么和是否继续刷新。支持按同一张卡在前后两次商店中的位置核对购买目标。

[逐局跟练与本机决策对照](VIDEO-SHADOW.md) 支持正式版样本标注导出的清单。模型先猜完整一局，核对答案后更新参数，固定留出局始终隔离。

[赛事、主播与精彩片段](VIDEO-SOURCES.md) 介绍黄金棋坛候选、来源核对、重复对局排查和独立挑战集。多来源示范使用 `video_shadow.py`。下方旧版 `train.py train video` 只适用于自有的单来源实验，不读取来源表或区分高光。

[模型架构与版本隔离](ARCHITECTURE.md) · [打开 AI 与人机共训](COACHING.md) · [操作手册与代码说明](GUIDE.md) · [分阶段训练清单](TRAINING-CHECKLIST.md) · [第七阶段强化学习与自我对弈](SELF-PLAY.md)

[八人训练、网络规模对照与 TavernAgent 同题评测](TAVERN.md) 全部离线运行，模型和数据留在本机。

本实验分支基于 v0.10.25，沿用 feature/live-learning-v1 的 Python 模型。直播学习窗口仍保留在原分支。实验分支的「酒馆战棋 → 模拟器 → 战棋 AI 实验」可以手动训练本地 Swift 轻量模型，关闭面板即释放。它只学习对称的战力差和回合特征，不能判断站位，也不影响实战模拟器。

| 任务 | 输入与模型 | 训练目标 |
| --- | --- | --- |
| combat | 回合和伤害上限作为全局 token，双方各一个英雄与七个按站位排列的随从槽。卡牌嵌入与数值 MLP 相加，经过四层 Transformer | 拟合 Firestone 模拟器的胜、平、负概率分布 |
| video | 决策前连续三张图片，缩略至 224×128。共享 CNN 提取画面特征，GRU 汇总变化，两层 Transformer 整合时间信息 | 模仿已审核的下一步动作类别 |

两个模型分别使用 128 维、4 头注意力和独立的权重。两者训练目标不同，不能互换模型文件。第一版不建模手牌、附魔脚本和所有特殊效果，不能代替完整战斗模拟。视频模型没有卡牌 OCR、动作目标、合法性判断或长期奖励。

## 1. 准备环境

使用 Python 3.11 或 3.12。以下命令从仓库根目录开始，后续命令均在 AITrainer 下执行。Apple Silicon 建议使用原生 arm64 Python。

```sh
cd AITrainer
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python -m unittest -v
```

测试用合成数据运行 CPU 训练、验证和推理，不需要游戏或登录。正式训练自动检测 MPS，默认批量为 16。显存紧张时可添加 `--batch 4`，遇到算子不兼容可改用 `--device cpu`。

## 2. 战斗对照实验

从仓库根目录运行以下命令。先在大厅运行，实战前等待完成。带换位实验的命令需要本机已安装完整的战斗引擎。输出目录应为空，默认保存到本机应用支持目录。

```sh
AITrainer/experiment.sh
AITrainer/experiment.sh "$HOME/Library/Application Support/FirestoneUIPrototype/AITrainer/$(date +%Y%m%d-%H%M%S)-positions" --positions
```

脚本只读本机战绩，要求已结束的单人对局、双方各 1 至 7 个随从、有双方英雄信息和至少 100 次完整引擎模拟。过滤已标记的云端恢复记录和合并前的重连片段。每批按对局序号分组。不要拼接不同批次。至少需要 5 局有效记录。

按时间整局划分训练、验证、测试，最新约五分之一用于测试，之前约五分之一用于验证。Transformer 使用三组随机种子各训练五轮，只按验证交叉熵选轮次。轻量模型使用固定参数设置。模型训练目标是本机模拟胜平负分布。真实战果根据英雄伤害方向推断，单独保存，仅在最终评分使用。日志缺失和模拟器偏差都可能影响结论。

带 --positions 时，对验证局中最可能结果低于 95% 且己方至少有两名随从的局面，枚举单次换位并重新复算。生成的 report.html 可离线展开查看。若两次运行样本完全一致，可用下列命令把复测结果附在首份报告内。

```sh
python3 AITrainer/report.py "$FIRST" "$HOME/Library/Application Support/FirestoneUIPrototype/cards-zhCN-v1.json" "$SECOND"
```

FIRST 和 SECOND 分别为第一次与第二次输出目录。日志、样本、权重、报告均只在本地保留。换位实验使用当时对手的完整战斗快照，只适用于复盘。

## 3. 直播动作模型

以下命令从 AITrainer 目录运行。用手机分支的直播学习窗口将获授权的多批 JPEG 放进同一目录。保留原文件名。不要提交视频帧或个人数据。示例目录为 ~/Movies/FirestoneSamples。

```sh
python train.py prepare ~/Movies/FirestoneSamples
```

命令在该目录新建 clips.jsonl，不覆盖旧标注。清单每行只包含同一批的连续三帧，默认不参加训练。请对照原视频判断第三帧之后的第一个动作。

1. 把 game 从默认批次号改成对局编号，例如 match-01。同一局的多批截图必须填写同一个编号。若同一批跨局，只保留其中一局的有效片段。
2. 把 action 填为以下之一：购买、出售、打出、刷新、冻结、解冻、升级、移位、发现、技能。
3. 确认第三帧尚未展示动作结果，再将 reviewed 改为 true。采样约每两秒一帧，编号相邻也可能有停顿。跳过跨回合、广告、遮挡、快速连招和无法判断先后关系的片段。不允许用模型自己的预测代替审核。

```sh
python train.py train video actions-v1.pt ~/Movies/FirestoneSamples/clips.jsonl --epochs 5
python train.py predict actions-v1.pt ~/Movies/FirestoneSamples/clips.jsonl
```

训练过滤未审核片段，预测可以直接使用未标注清单。输出每行给出对局编号、帧名和分类概率。只加载可信的本地权重。

## 4. 验证与限制

原版 train.py 的两种任务均要求至少两局独立数据。按对局分组后留出约五分之一验证，固定随机种子为 42，按验证交叉熵最低保存模型。重复运行请换新模型文件名。验证集用来挑选权重，评估实际效果还需另外留出完整新对局，最好覆盖不同主播。小样本跑通流程不能说明预测准确。客户端暂不加载 .pt 文件，自动标注和对手联赛仍在开发计划中。独立 Python 环境已有八人强化学习试验，见[训练迭代复盘](ITERATION.md)。
