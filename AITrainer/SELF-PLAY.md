# 第七阶段：强化学习与自我对弈

[返回训练清单](TRAINING-CHECKLIST.md) · [前置步骤与工具](GUIDE.md)

**已跑通单个学习席位对七个规则对手的完整模拟与 PPO。** 另在[买卖估值实验](TRADE-LEAGUE.md)中让第一代固定策略加入第二代训练桌，并完成两个对手池的整局评测。估值实验采用终局名次回归。自动晋级联赛、独立随机流、截断回报与完整训练断点仍是方案。早期命令见[八人训练手册](TAVERN.md)。

## 7.1 先建四类对手

| 对手 | 怎么得到 | 用途 |
| --- | --- | --- |
| 随机机器人 | 每步从合法动作抽样，超过动作预算就结束招募 | 查找非法动作、卡死和奖励漏洞 |
| 规则机器人 | 分别写保血、快速升本、追核心牌策略，固定优先级与同分处理 | 建立稳定的运营基准 |
| 主播模仿机器人 | 在多人、多补丁演示中学习候选动作排序。先保留混合模型，样本足够再按打法训练不同版本 | 提供人类操作先验与可比较的对手 |
| 历史机器人 | 保存稳定版和若干不同打法的检查点，关闭梯度和随机失活 | 检测遗忘和互相克制 |

先把主播策略复制两份。一份冻结，另一份允许更新。视频网络当前只会输出十类动作，还缺“买商店第几张”“对谁使用”“打到哪个位置”。必须先把这些目标与合法动作关联，才能把它当作独立机器人。一个主播有多种打法，分组时优先看实际决策。

## 7.2 第一桌怎么组

建议从 **1 个学习者 + 3 个规则对手 + 2 个模仿对手 + 2 个冻结副本** 开始。历史版本不足时可用初始策略副本，给不同席位独立的动作采样随机源。随机机器人主要用来测试环境。历史池扩大后，引入较早的稳定模型和容易克制学习者的对手。评测池与训练对手池分开维护。

同一局中冻结所有参数。八个席位共享一套牌池、配对规则和结算逻辑，各自只能看到本席位合法信息。轮换学习者座位。对手上次交手的公开阵容可以作为带回合数的记忆，本轮未揭晓的阵容、手牌、商店和随机数不能送给策略或价值网络。

## 7.3 每局数据怎么走

现行入口为 `tavern_train.py`，模型为 `tavern_models.py`，分支续局为 `tavern_branches.py`，配对评测为 `tavern_large.py` 与 `tavern_results.py`。下表为将来拆分职责的设计，目录和文件尚未创建。

| 文件 | 核心函数 | 责任 |
| --- | --- | --- |
| env.py | reset(seed), observe(seat), legal_actions(seat), step(seat, action) | 维护共享卡池、金币、时间与阶段，执行动作，所有存活席位结束招募后才结算 |
| policy.py | score(observation, candidates), value(observation) | 编码己方、商店、手牌和可见对手信息，给每个完整动作打分并估算长期价值 |
| league.py | sample_opponents(snapshot_ids, seed), freeze(checkpoint) | 固定一桌七个对手和策略版本 |
| rollout.py | collect(lobby, learner_seat) | 只存学习者自己的轨迹，等待其下一决策或淘汰，不能把其他席位下一步当作自己的下一状态 |
| rewards.py | placement_reward(place), advantages(trajectory) | 计算名次回报与优势估计，分清真正终局和采样截断 |
| ppo.py | update(batch) | 用本批生成轨迹时的旧概率、合法动作和价值更新策略 |
| evaluate.py | paired(candidate, incumbent, fixtures) | 独立评测，对照相同初始条件，不更新参数 |
| replay.py | branch(snapshot, action, seeds) | 在独立副本上比较分支，不能污染正式轨迹 |

每一步至少保存 `episode_id, seat, policy_version, step, obs, legal_actions, chosen_index, old_logp, value, reward, terminated, truncated`。动作必须能唯一定位对象，例如 `BUY(shop_slot=3, entity=17)`。两个同名随从也要区分。策略更新时恢复原候选顺序和掩码，不能用更新后的商店重新生成旧动作列表。

训练循环伪代码如下。

```python
for iteration in range(num_iterations):
    old = freeze(policy)
    trajectories = []
    for seed in training_seeds(iteration):
        seat = rotate_seat(seed)
        lobby = env.reset(seed, learner=seat, opponents=league.sample_opponents(seed))
        # collect 负责推进所有席位和自动战斗，只返回学习者本局的决策。
        path = collect(lobby, seat, old)
        check_trajectory(path)
        trajectories.append(advantages(path))
    update_ppo(policy, trajectories)
    save_candidate(policy, optimizer, iteration)
    if evaluation_due(iteration):
        compare_on_development_pool(policy, incumbent)
```

实际采样时，先屏蔽非法动作，再对剩余分数做 softmax。遇到空动作集先检查阶段。如果当前仅能等待结算，环境自行推进。如果按规则应该能操作却没有候选，保存异常并停止该局。要统计异常比例，不能把崩溃当成正常失败或平局。

## 7.4 奖励怎样传回早期选择

首版以平均名次为目标。第 p 名奖励为 `(4.5 - p) / 3.5`。

| 第 1 | 第 2 | 第 3 | 第 4 | 第 5 | 第 6 | 第 7 | 第 8 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| +1.000 | +0.714 | +0.429 | +0.143 | −0.143 | −0.429 | −0.714 | −1.000 |

当前直接采用引擎给出的 1 至 8 的整数名次。若未来对齐的环境能识别并列，拟按占用名次取平均。例如并列占第 3、4 名，按 3.5 计分。学习者被淘汰且名次已确定时只给一次奖励。未完成的采样批次保留下一状态价值，不能假装淘汰。主动拖延由回合时间和动作预算约束。

首版中间奖励取 0。不为单次买牌、刷新、升本或赢一场战斗单独发分。每次决策数随流派变化，建议先用有限局长下的 γ=1，避免操作多的流派仅因动作多而多次折扣。价值网络估算从当前可见状态出发的预期终局分数。

```python
# 单局反向遍历。批次尾部若仅为截断，next_value 由下一可见状态计算。
gae = 0.0
for t in reversed(path):
    v_next = 0.0 if t.terminated else t.next_value
    delta = t.reward + gamma * v_next - t.value
    carry = 0.0 if (t.terminated or t.truncated) else gae
    gae = delta + gamma * lam * carry
    t.advantage = gae
    t.return_target = gae + t.value
```

例如第 8 回合选择升本，后来掉血却拿到第 2 名，终局奖励是 +0.714。不能因此断言当时升本一定正确。模型要在大量相近局面中比较原先估计和后续回报，另用分支复盘检查具体决策。

## 7.5 更新和保存

当前实测每批 24 局，共 4 批，γ 和 λ 均为 1，学习率 0.00015，裁剪宽度 0.2，每批训练两遍，梯度上限 0.5，无熵奖励。仅保存权重与环境信息，不能从中间的优化器状态恢复。下面列出待验证的替代配置，不能用于复现已有报告。

- 每批先收集约 32 桌完整轨迹。只有学习席位产生训练数据。对手可来自旧模型，旧模型录制的历史轨迹不直接用于新的 PPO 更新。
- 起步用 λ=0.95、裁剪宽度 0.2、学习率 0.0003、每批 3 轮小批量更新。先记录原始优势再做批内标准化。
- 记录策略损失、价值误差、动作熵、近似 KL 和梯度范数。出现非有限值立即停止并回到最近正常检查点。

```python
ratio = (new_logp - old_logp.detach()).exp()
objective = torch.minimum(ratio * adv, ratio.clamp(0.8, 1.2) * adv)
loss = -objective.mean() + 0.5 * mse(value, returns) - 0.01 * entropy.mean()
optimizer.zero_grad(set_to_none=True)
loss.backward()
torch.nn.utils.clip_grad_norm_(policy.parameters(), 1.0)
optimizer.step()
```

这里假设策略和值共享模型，`adv` 和 `returns` 均已脱离梯度图。保存权重、优化器状态、随机源状态、对手清单、卡池和规则版本、数据版本与训练步数。只允许同一规则和动作编码的检查点恢复训练。

## 7.6 怎样复盘一个错误

以第 8 回合“升本还是买两张”为例。

1. 在做决定前保存整个沙盒快照。策略仍只接收可见信息。
2. 枚举合法的第一步。要比较两步组合，必须检查第一步之后第二步还合法。
3. 当前 copy 只能复现同一条随机流，重复相同操作不能算多次独立试验。支持独立随机源后，各路线使用同一批配对随机种子，分别恢复副本。后续都交给同一冻结策略打到终局。用独立的商店、配对和战斗随机源，防止一次刷新改变所有后续随机事件。
4. 比较平均名次、前四率、出局风险和置信区间。结果不稳定就标记为不确定。
5. 对真实对局，不能凭一张战斗截图还原完整隐藏状态。改用多种符合当时可见信息的对手和牌池假设。战后已知阵容只用于解释当场战斗。

## 7.7 怎么验收与晋级

先在开发池挑选模型，再在保留池做一次独立比较。建议第一轮准备 1,000 组配对开局，每组新旧策略各打一桌，共 2,000 桌。相同初始种子、学习席位、英雄选项、七个对手和补丁，允许不同决策自然导致后续分叉。

每组计算“新模型名次减旧模型名次”，负数表示新模型更好，与报告脚本保持一致。按配对开局而非招募动作重采样计算 95% 置信区间。多次重复同一开局时按开局分组。另报前四率、第一率、末位率、异常率、超时率和推理延迟，按打法、英雄与卡池分层。

建议仅在平均名次差的区间上界小于 0、稳定性未退步、无非法动作和规则漏洞时晋级。保留池一旦用于调参，就应改作开发池并另建保留池。达标后保存不可变版本进入历史池。再按清单第八至十阶段做跨主播评测、Firestone 接入和补丁回归。
