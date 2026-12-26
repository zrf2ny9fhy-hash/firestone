# Firestone 个人统计工具

本地开发分支提供独立的离线统计工具。它不改变 v0.9.37 安装包、游戏设置或云端同步，也不向外部发送数据。它只读取本机个人战绩，不导入第三方胜率、社区缓存和模拟结果。卡牌中文名取自随项目附带的卡牌目录。

## 运行和查看

在本机双击项目根目录的「刷新个人统计.command」即可重新计算并打开报告。也可以用 Python 3.9 或更高版本执行下面的测试和生成命令。无需安装第三方依赖。

```sh
python3 -B tools/test_personal_statistics.py -v
python3 -B tools/personal_statistics.py
```

结果写入 `~/Library/Application Support/Firestone Personal Statistics/` 中的 `个人统计.md` 和 `personal.sqlite`，不在 Git 工作区内。运行一次生成一份快照。每次从原始记录重新计算，替换上次结果。无可用记录、解析失败时保留原数据库。结果只供本机个人使用，仍可能反映个人活动，请勿当成匿名社区数据发布。

## 口径

| 模式 | 统计与限制 |
| --- | --- |
| 构筑 | 使用 tracker_stats.sqlite 中有对应对局快照的胜负记录。起手决策按对局和卡牌计，每张牌每局至多一次。同套牌、分段和模式内分别计算留牌和换牌后的胜率，两个分母都存在才显示差值。套牌编号仅用于本次快照，按本机套牌 ID 分组，同 ID 的历史改牌可能合并。 |
| 战棋 | 使用 battlegrounds.sqlite 中已结束的记录，去掉被合并的断线片段。投降无名次时不推断名次。单人以八人局前四、双人以四队前二计算。已选英雄必须出现在候选中才统计选将率。只有已知赛前积分才按每 1000 分分组。 |
| 竞技场 | 使用 arena-runs.json，按轮次起始日和已记录的赛季、补丁、模式、职业分组。剔除重复对局、无结果对局和无有效三选一的选择。携带和抽到的分母均要求完整牌表，同一卡牌每局计一次。抽到以记录中的卡牌 ID 与牌表的交集为准，无法区分同 ID 的生成牌。六胜档选取率仅在已达六胜的地下竞技场轮次内统计。 |

日期按 UTC 保存，时间范围相同的记录按分子和分母分别求和。空补丁或分段表示未知。报告显示历史汇总，不据此推断当前补丁表现。数据源和刷新时间在 metadata 表中。metrics 表保留逐日分子 successes 与分母 samples。opening_impact 视图中的 impact_pp 单位为百分点，缺任一组时为 NULL。以下查询示范如何单独检查各分段的留牌样本。

```sql
SELECT mode, patch, rank_band, hero_class, deck_or_season, item,
       sum(successes) AS kept, sum(samples) AS offered
FROM metrics
WHERE category = '构筑' AND metric = '留牌率'
GROUP BY mode, patch, rank_band, hero_class, deck_or_season, item;
```

## 数据源边界

个人统计工具没有联网、自动上传、社群聚合和覆盖客户端统计的入口。后续接入客户端时，应独立展示个人、获准使用的第三方和自建社区三类数据。用户同意私人备份不等于同意贡献社区数据。第三方许可待核实，申请草稿和用户实测结果不进入源码仓库。
