# Firestone 战棋 AI 操作与开发手册

[模型架构与版本隔离](ARCHITECTURE.md) · [打开 AI 与人机共训](COACHING.md) · [训练清单](TRAINING-CHECKLIST.md) · [第七阶段详解](SELF-PLAY.md) · [现有工具](README.md)

## 从哪里开始

本机实验分支为 `experiment/bg-combat-v1`，基于 v0.10.25。手机分支为 `feature/live-learning-v1`。正式版与实验分支分开发布。当前能执行三个模式的本地选择练习、文字与语音指导、战斗概率训练、已标注视频动作分类和战后站位复盘。[八人模拟与 PPO](TAVERN.md)已独立跑通，尚未形成历史对手联赛。先阅读[训练迭代复盘](ITERATION.md)。

在 Mac 终端执行以下命令。后文默认工作目录为仓库根目录。本机已有 Python、PyTorch、NumPy 和 Pillow，可先测试。若缺少依赖，按 [README](README.md) 的虚拟环境步骤安装，再返回仓库根目录。

```bash
cd "$HOME/Documents/炉石传说插件开发/Firestone-战棋AI实验"
git branch --show-current
python3 -c 'import torch, numpy, PIL; print(torch.__version__)'
(cd AITrainer && python3 -m unittest -v)
swift build -j 3
.build/debug/FirestoneUIPrototype --ui-check --integration-check --bg-check
```

Python 合成测试包含视频训练、预测和样本过滤。Swift 检查中应有 `PASS AI split`。不要在打炉石时编译或批量训练。做离线实验不需要退出已安装的正式版。需要看实验分支的图形界面时，先在空闲时退出正式版 Firestone，避免两个实例同时跟踪本机战绩，再从实验仓库执行 `swift run FirestoneUIPrototype`。退出开发版后可重新打开原来的应用。

## 第一阶段 · 战斗预测基线

**怎么用**　实验客户端进入「酒馆战棋 → 模拟器 → 战棋 AI 实验 → 开始本机训练」。双方各放置一至七个随从可查看轻量模型估计。训练需要至少五局满足条件的单人对局。面板关闭后不保留模型。需要同时比较 Transformer、原模拟器和轻量模型时另用终端。

```bash
RUN="$HOME/Library/Application Support/FirestoneUIPrototype/AITrainer/$(date +%Y%m%d-%H%M%S)"
AITrainer/experiment.sh "$RUN" --positions
open "$RUN/report.html"
```

如果没有安装完整战斗引擎，去掉 `--positions` 后查看 `scores.json`。历史数据库里仍须有符合条件的完整模拟结果。脚本不会安装引擎。每次换一个新目录。输出的提取样本和权重属于私人数据。

**代码**　[export.swift](export.swift) 只读 SQLite → [CombatTrainingExport.swift](../Sources/FirestoneUIPrototype/CombatTrainingExport.swift) 过滤、分组和脱敏 → [BGCombatLearner.swift](../Sources/FirestoneUIPrototype/BGCombatLearner.swift) 按时间切分整局并拟合轻量模型 → [benchmark.py](benchmark.py) 在相同切分下训练三个随机种子的 Transformer → [report.py](report.py) 生成报告。

轻量模型由八个双方差值特征与四个平局特征构成。对局双方互换时胜负概率也应互换。它不识别随从顺序。Transformer 使用双方英雄及有顺序的随从槽，词表仅从训练集建立。训练只拟合模拟次数归一化后的概率。实际战果单独保存在 results.jsonl，预测完成后才进入评分。越低的三分类 Brier 分数表示概率与观测结果越接近。

## 第二阶段 · 收集玩家真正做决定前的信息

**现在能做**　查看实验报告，抽取五局手动对照日志和视频。先记录一百步并统计有多少步能确定商店、金币、对象、动作和顺序。现有战斗快照无法反推所有买卖选择。不能把未选择的商店牌自动标成坏牌。

**已接入买牌子集**　[招募提取器](../Sources/FirestoneUIPrototype/AIRecruit.swift) 会离线核验购买前商店与购买后手牌归属，完整动作记录仍待实现。

**其他动作的扩展计划**　[LiveFeed.poll](../Sources/FirestoneUIPrototype/LiveFeed.swift) 读取增量日志，[BGPower.consume](../Sources/FirestoneUIPrototype/BGPower.swift) 处理选择、资源、位置和区域变化。[BGFrame](../Sources/FirestoneUIPrototype/BGMatch.swift) 有当前场面和商店。需要在事件发生前复制可见快照，事件确认后才写动作。只在界面刷新时采样可能漏掉快速连招。

拟增加 `BGDecisionRecorder.swift` 与 `AITrainer/decisions.py`。前者用对局、回合、动作序号合并多条日志，后者验证合法动作和去重。以下为拟议格式的删减示例，不能直接交给现有 train.py。

```json
{"game":"g01","step":17,"turn":6,"before":{"gold":3,"shop":[{"slot":1,"entity":81,"cost":3}]},"legal":[["buy",81],["end"]],"chosen":["buy",81],"after":{"gold":0},"confirmed":true}
```

实际快照还要保存各区有序实例、英雄技能、费用修正、冻结、三连、发现、种族池和对手记忆。模型只能读取 before 和当时的 legal。after 用来验证动作，结果按对局关联到独立表。点击后拖回原位、断线重放和证据不足的记录单独隔离。

## 第三阶段 · 实现合法动作和招募环境

拟增加 `AITrainer/rl/env.py` 和 `rules.py`。先写买入、出售、打出、刷新、冻结、升本、结束回合，再增加技能、法术、发现和三连。每个动作都要定位具体对象并检查前置条件。可见状态必须和完整环境内部状态分开。

```python
# 接口设计示例，当前还没有 env.py
obs = env.observe(seat)
choices = env.legal_actions(seat)
action = policy.choose(obs, choices)
assert action in choices
event = env.step(seat, action)
check_invariants(env, event)
```

先固定随机种子，逐步与已审核回放比对。检查金币、手牌上限、场面容量、卡池回收、冻结和回合结束。随机走一万步查找卡死与越界。若无法处理特殊效果，明确报告不支持的机制，不能跳过后把这局记为成功。

## 第四阶段 · 从多位主播的直播中学习操作

### 4.1 已有的采样和训练入口

只使用获准采集并用于训练的内容。保存授权范围、删除期限和对应的匿名主播号。不要采集登录界面、聊天、无关人像和个人信息。原有采样器不会自动遮挡这些区域，含此类内容的样本应先剔除或在本地处理。素材、清单和模型放在仓库外。

手机分支的直播窗口和当前实验客户端是两份代码。若需试用原采样窗口，确保没有另一个 Firestone 实例在写数据，在仓库根目录另建独立工作树。只需首次执行 worktree add。启动前核对分支，原采样窗口的实际播放、登录、跨域视频和后台兼容性尚未在本次实验中验证。

```bash
git worktree add --detach ../Firestone-直播采样 origin/feature/live-learning-v1
(cd ../Firestone-直播采样 && swift run FirestoneUIPrototype)
```

1. 菜单「直播学习 → 打开直播学习中心」，输入已授权的斗鱼或虎牙官方 HTTPS 房间地址。检查画面推进及清晰度。先确认是主播本人正在操作的战棋招募画面。
2. 选择采样下限，点「采样到文件夹…」。每个主播、场次和补丁建立独立目录。建议先用一个根目录下的 `S01/session01`。每约两秒一帧，最多三十帧自动停止。切换房间重新开始。没有画面时直接跳过。
3. 在原视频旁人工核对每个片段。保证三帧都在同一局同一招募阶段，第三帧位于动作开始之前。第三帧后的第一个明确动作才是标签。若看不清对象、已有结果动画或无法区分先后，保持未审核。
4. 保存原始文件名。准备清单时只扫描当前目录，不递归。脚本不能直接读取视频链接、MP4 或直播音频。

```bash
CLIPS="$HOME/Movies/FirestoneSamples/S01/session01"
python3 AITrainer/train.py prepare "$CLIPS"
open -e "$CLIPS/clips.jsonl"
```

每行是一个独立 JSON 对象。保留脚本产生的三个 frames 文件名，填入全局唯一的 game、action 和布尔值 reviewed。同一局的多批图必须用相同 game。以下仅为格式示例。

```json
{"version":1,"game":"S01-match003","frames":["firestone-00000000-0000-0000-0000-000000000001-01.jpg","firestone-00000000-0000-0000-0000-000000000001-02.jpg","firestone-00000000-0000-0000-0000-000000000001-03.jpg"],"action":"购买","reviewed":true}
```

支持购买、出售、打出、刷新、冻结、解冻、升级、移位、发现、技能。结束回合、跳过、目标和位置没有独立输出。至少审核两局不同的对局，再运行以下小规模检查。只有一个主播时不能据此宣称对新主播有效。

```bash
MODEL="$CLIPS/actions-$(date +%Y%m%d-%H%M%S).pt"
nice -n 15 python3 AITrainer/train.py train video "$MODEL" "$CLIPS/clips.jsonl" --epochs 5 --batch 4 --device cpu
python3 AITrainer/train.py predict "$MODEL" "$CLIPS/clips.jsonl" --device cpu
```

预测命令会包含未标注片段，适合检查输出格式。对训练文件重新预测不算独立测试。遇到清单已存在应继续编辑，不能用新清单覆盖标注。出现没有合格样本时检查 reviewed 是否为 true、game 是否已改、动作名称和三个文件是否符合要求。

### 4.2 怎样扩展到大量主播

**现在就能执行的数据组织方式**　先试三至五位获得授权的主播。采样前把完整主播分入开发组和保留组。相同主播的小号、同局剪辑、不同平台转载和重播归到同组。在仓库外保留来源台账。可为每场记录 `creator_id, source_id, game_id, patch, split, start_ms, end_ms, rights_ref, reviewer`。不要把真实姓名和登录信息写入训练样本。

1. 为一次实验新建两个空目录 develop 和 holdout。将开发组全部入选 JPEG 按原名放入 develop，保留组放入 holdout。逐份合并对应的已审核 JSONL，每行独立，以换行分隔。文件冲突先核对来源，不覆盖。禁止同一局或重复视频跨组。原始样本保持只读。
2. 把上段训练命令里的 CLIPS 指向 develop。原 train.py 只在开发组内部按 game 留出验证数据。它不识别主播号，开发组内仍可能出现同一主播不同局。最终用 holdout 清单独立预测，不能用其成绩挑选训练轮数。
3. 用 game 和三个 frames 联合定位预测。按主播分别统计首选命中率、各动作召回率及混淆矩阵，再对主播等权平均。单独报告刷新、发现、技能和换位等少见动作的记录数。单个主播大量重复刷新不能主导评分。
4. 每隔一批抽取两位标注者重复审核。记录意见不合的原因。允许不确定，不猜动作。每次扩充后重新检查样本重复、各主播比例、补丁和保留组隔离。

**后续批量管线设计**　现有两秒采样容易跨过多次操作。更适合大规模学习的输入为授权原始录播和带时间戳的事件表。拟在 `AITrainer/video/` 增加 ingest、detect、review、align、split 五个模块。先对齐画面与时间，裁掉非游戏区域，按镜头、对局及招募阶段切段。用金币、手牌、商店和场面变化提出候选时刻。检测可看动作后的帧，训练输入只用动作前的帧。人工核对首个动作起点、对象、位置和目标，再导出。

例如在录像 83.000 秒开始拖动商店第三号位。取 82.250、82.550、82.850 秒的实际解码帧，确认都早于起点，且没有被另一动作打断。用后续金币和手牌变化确认购买。标签保存购买、商店第三槽、卡牌和实例。若出售后立刻买入，分成两个决策点。切镜、遮挡、延迟、主播观战他人对局和混剪都要单独标记。大规模抽帧、识别和目标标注仍待实现。

### 4.3 模型如何进化到能选目标

[dataset.py](dataset.py) 检查 JPEG、连续序号、审核和分组。每个样本缩放为三个 224×128 RGB 帧。[models.py](models.py) 的 VideoPolicy 使用共享 CNN、GRU、两层 Transformer 和十分类输出。[train.py](train.py) 用交叉熵和 AdamW 训练。当前只知道“可能要购买”，不知道买谁。

下一版把视频识别结果与第二阶段的可见快照对齐，按第三阶段的合法动作逐个打分。输入包含动作类型、来源区、对象、目标和插入位置。损失为示范动作在该时刻合法候选中的负对数概率。目标不明确的样本只能辅助训练动作类别。按主播、补丁、英雄和打法分层采样，保留独立新主播测试集。胜局和失利局都包含有价值的决策，不能只复制吃鸡局。主播操作提供起点，长期优劣交由第七阶段验证。

## 第五阶段 · 站位训练

[BGSimulationSetup.candidates](../Sources/FirestoneUIPrototype/BGSimulationSetup.swift) 生成原阵容与所有单次两两交换，七个随从有 22 种候选。[position.swift](position.swift) 只在验证局选择双方信息齐全且有不确定性的战斗，初筛预算每个候选 256 次，原位和选出的候选各重新模拟最多 2,048 次。报告用实际完成次数作分母。在报告中展开案例，检查换位是否稳定、胜率提升是否以更高败率为代价。

未来新增位置编码和相对收益排序。已知对手快照用于复盘。实战策略只能依据上次交手、公开种族和可见状态推断可能对手。对多个可能阵容分别测试。对不稳定的建议保留原位，避免照搬事后最优解。

## 第 5.5 阶段 · 人机共训

按[共训手册](COACHING.md)操作。AI 排序并解释候选，你可以让它自主选择，或通过文字、语音、点选指导它。先比较未经指导的模型，再用新的整局评估指导后的表现。

## 第六阶段 · 独立完成一局

当前用固定构建的 TavernGym 完成八人模拟。后续若改用客户端内置引擎，需要把第三阶段招募环境和 [BGEngine.run](../Sources/FirestoneUIPrototype/BGEngine.swift) 连接。八个席位独立行动，共享卡池，按回合配对。每轮查询所有存活席位的可见状态与合法动作，执行至各自结束，结算战斗、生命护甲、淘汰和下一轮资源。

客户端战斗引擎主要返回汇总概率。模拟一局时必须从一致的单次战斗结果获得胜负和实际伤害，不能把平均伤害当成该次伤害。需先补齐单次结算与可复现随机源，再验证规则。先用脚本对手跑一百局，检查无人工干预、无非法状态、无漏结算，保存所有异常轨迹。通过后进入[第七阶段强化学习与自我对弈](SELF-PLAY.md)。

## 第八至十阶段 · 验收、接入和更新

| 阶段 | 你要做什么 | 拟增加的代码 | 通过条件 |
| --- | --- | --- | --- |
| 8 独立评测 | 冻结新主播、全新开局和对手组合。分别看模仿与排名 | evaluate.py、replay.py 按开局配对，按补丁输出分组结果 | 可信的名次改善，无规则漏洞，异常局完整报告 |
| 9 接入软件 | 回放模式验证，再只记录后台选择，最后只展示通过验证的建议 | BGPolicyRunner 独立任务接收快照，按对局与步号丢弃过期结果 | 同画质跑关闭、开启、关闭对照，记录帧率、1% 低帧、延迟、内存，性能不合格时关闭 |
| 10 版本迭代 | 新补丁先跑卡牌和经济规则回归，再用新数据训练并保留旧版 | 模型清单绑定特征、动作字典、规则、数据和权重版本 | 可以加载、复测、回退。旧版机制不兼容时停用建议 |

自主执行以本地模拟环境为验收范围。实验不控制真实客户端。发布到正式版前单独复核性能和适用规则。

### 金币预算复盘

打开实验版「酒馆战棋 → 连续运营复盘」。先选「卖前计划」，查看模型拟卖目标与真实卖牌，标注当时的意图。再选「卖后复核」观察实际出售后模型有没有改变选择。「刷新判断」只判断下一步是否继续刷。勾选「只看分歧」优先复盘错例。完整对照还可以只看本轮新增的卖买提议。标注保存在当前训练批次，不上传，不改变留出集权重。构建与运行命令见[开发文档](ARCHITECTURE.md)第 13 节。

## 训练路线修订后的入口

先读[迭代复盘](ITERATION.md)，本节只列已存在的工具。以下均属实验分支，尚未在正式客户端启用。

### 历史动作片段

`./AITrainer/recruit.sh 37.2.258741 --archives` 在本机读取旧归档中的 Power 事件，按创建时间戳保留最长的单段，核对单人模式和 BuildNumber。只接受早于现有数据库最早一局的归档。事件经进程管道送到 Swift，按服务器选项和操作结果核验，不另存原始日志。缺少完整结算的片段只做动作监督。相同时间戳可能碰撞，无法证明归档覆盖了整局。省略该参数仍走原来的导出路径。

### 主播学习入口与限制

打开实验应用的「酒馆战棋 → 主播学习」。输入房间号或平台官方链接，按钮用系统浏览器打开页面。没有内嵌平台账号、录制网页或抓取视频流。[斗鱼开放平台](https://open.douyu.com/source/doc/faq)和[虎牙开放平台](https://open.huya.com/)的访问与素材训练范围要分别核实。旧分支的直播采样器未并入此路径。

有权用于模型训练的纯游戏 MP4 或 MOV 可以从本地打开。暂停在动作开始时，选择样本目录。系统尝试向前取 750、450、150 毫秒的三帧，核对解码时间并默认标为未审核。需预先去掉人像、聊天与账号，当前工具没有自动遮挡。采样文件不进入仓库。

先看[主播录播观察与核对](OBSERVATION.md)。人工核对每个 review-*.jsonl 的三帧及紧接其后的动作。确认由主播本人操作并观察到结果后，填入 `view="self"` 和 `outcome_confirmed=true`。观战、剪辑切换或触发来源不明时保持未审核。creator、game、source 使用匿名且全局唯一的分组编号，rights_ref 记录授权台账编号，build 为完整客户端版本，split 为 train、validation 或 test。legal 只填人工确认的动作前合法编号，target 为实际执行的编号，reviewed 初始为 false。以 37.0.2 模拟器为例，购买商店第一个槽位为 8，第二个为 9，出售己方第一个位置为 16。不能把模拟器编号直接当真实屏幕坐标。其他补丁必须逐项核实动作意义。目标不确定时保持未审核。

`nice -n 15 python3 AITrainer/stream_policy.py 样本目录 --build 37.2.258741` 是单独的视觉实验入口。使用 CNN、GRU 和两层 Transformer，按已审核的候选掩码输出动作及位置编号。按主播、场次、来源和帧摘要检查集合交叉，至少要有互不重叠的训练、验证和测试组。它不能自动读取整场直播的候选，也没有把视觉权重接入八人策略。当前只核验了合成视频取帧、标签检查和掩码前向计算。

### 正式版样本初筛和实验分支跟练

在正式版 v0.10.34 的「AI 训练 → 酒馆战棋 → 样本标注」中点「初筛本批」。初筛帮助核对结果，跟练只使用人工确认后的动作。按游戏构建号导出后，在实验分支运行[逐局跟练](VIDEO-SHADOW.md)。此路径使用三张图和动作类别。带来源、候选位置等额外字段的旧实验样本请继续使用上面的独立入口。
