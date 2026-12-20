# Constructed · 排行（排名走势）垂直切片

参考：`Constructed_App_window/027_65ffd13a.png`；源码 `DeckRankingCategoryType = 'leagues' | 'legend'`、`MmrGroupFilterType = per-match | per-day`。

## Backend (`ConstructedRankingBackend.swift`)

- 2 种曲线数据：联赛（青铜10 → 钻石5 10 个等级）、传说（第1名 → 前10000）。
- 标准模拟数据 92 天（2023-08-01 → 2023-10-31），`--ranking-legend`、`--ranking-30days` 用于截图组合。
- 过滤：标准/狂野/幻变、铜–钻石/传说、按天/每场、全部时间/最近30天/最近7天。
- 时间过滤先取 suffix；`每场` 分组再把相邻日期间插一点（92→183），与时间范围一致。
- self-test: 92 points, 30-day=30, legend=92, per-match=183 → PASS。

## UI (`ConstructedRankingViews.swift`)

- 中文筛选条 + 帮助 ? + 摘要（起止日期/起始/当前段位）。
- SwiftUI Canvas 自绘：10 条段位横网格、Y 轴中文段位标签、X 轴日期（每周/相应步长）、紫色面积+折线+24个点。
- 截图：`18-zh-ranking.png`（标准 铜–钻石 全部时间）；`19-zh-ranking-legend-30d.png`（传说 最近30天）。

## 已知

- 格式切换目前保持同一份模拟曲线（UI control 已存在）；其它排行榜相关的额外数据尚未 mock。
- `按天` 固定取对应时间 suffix；`每场` 是 UI-only 模拟插值。
