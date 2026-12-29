# Firestone 本地训练实验

首次采集请看[直播学习中心](../docs/115-STREAM-LEARNING.md)。关于三帧动作标注、模型结构、评测和存储预算，请看[直播学习与本地训练指南](../docs/116-LIVE-TRAINING.md)。

在仓库根目录运行 `swift run FirestoneUIPrototype` 打开客户端。训练程序与客户端分开运行，不会在开播、导出或启动客户端时自动训练，也不会上传数据或控制游戏。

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

## 2. 战斗模型

在菜单「直播学习 → 导出战棋训练样本…」中保存为本目录下的 combat.jsonl。只读本地已加载的战绩。要求已结束、单人、双方各 1～7 个随从、英雄可定位、Firestone 引擎至少模拟 100 次。简化估算和合并前的重连片段会被排除。如果导出为空，请检查是否开启战棋推演、安装完整引擎以及历史记录中是否保存了预测。

```sh
python train.py train combat battle-v1.pt combat.jsonl --epochs 5
python train.py predict battle-v1.pt combat.jsonl
```

每行一个 JSON 对象，字段见 CombatTrainingExport.swift。预测时可省略 engine 和 counts。战斗输入保留随从的卡牌 ID、攻击、生命、星级、八类关键词和站位。预测时未知卡牌与空位分别编码。回合实际伤害和最终排名不进入模型。输出仅用于离线复盘。请按游戏补丁和模拟器版本检查数据一致性。

## 3. 直播动作模型

用直播学习窗口将获授权的多批 JPEG 放进同一目录。保留原文件名。不要提交视频帧或个人数据。示例目录为 ~/Movies/FirestoneSamples。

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

两种任务均要求至少两局独立数据。按对局分组后留出约五分之一验证，固定随机种子为 42，按验证交叉熵最低保存模型。重复运行请换新模型文件名。验证集用来挑选权重，评估实际效果还需另外留出完整新对局，最好覆盖不同主播。小样本跑通流程不能说明预测准确。客户端暂不加载 .pt 文件，尚无自动标注、强化学习、自我对弈或云端部署。
