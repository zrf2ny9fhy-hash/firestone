# Hero Recommended Curves · 数据接口

`BGHeroCurveStore.swift` 提供 hero-specific「Recommended curves」数据接口。UI 入口是 Hero selection 大窗里每个英雄卡的 `Recommended curves` 区。

## 数据来源与合并优先级（高 → 低）
1. **本地覆盖文件** `~/Library/Application Support/FirestoneUIPrototype/hero_curves.json`
   - 编辑/覆盖后 3 秒内自动热加载（mtime 轮询），无需重启。
   - 可用于手工录入数据。
2. **API 缓存** `.../hero_curves.api.json`
   - BG 设置弹窗里的 `Hero curves API URL (optional)` 填 URL → 点 `Refresh`。
   - `GET <url>` 必须返回与下方相同 schema 的 JSON；成功后写缓存并立即生效。
   - 保存的 URL 在 `UserDefaults` key `bgHeroCurvesURL`。
   - CLI：`--bg-curves-api <url>` 可测试一次拉取。
3. **本地对局自动推导**（默认，无需文件）
   - 每次 `BGStore.shared.$games` 变更（新对局结束/导入）自动重算。
   - 数据来自 `~/Library/Application Support/FirestoneUIPrototype/battlegrounds.sqlite` 的 `rounds[].players[].tier`。
   - 每个英雄：Tier 2/3/4 的首次到达回合；`best` = 平均名次最好的路径；`mostPlayed` = 出现最多的路径；`reaches` = 首次到达 Tier 4 的回合分布。
   - source = `local-derived`。

同一 hero 多层都有数据时，`guide(for:)` 取最高优先级来源的第一条 guide。当前 UI 每英雄展示 1 条（数组可存多条，接口已支持）。

## JSON schema（local 文件与 API 共用）

```json
{
  "schemaVersion": 1,
  "updatedAt": "2026-12-22T22:00:00Z",
  "source": "local",
  "guides": [
    {
      "heroId": "BG24_HERO_100",
      "fromTier": 3,
      "toTier": 4,
      "best": { "turns": [2, 3, 4], "vsAverage": -0.23, "playedPercent": 6 },
      "mostPlayed": { "turns": [2, 4, 5], "vsAverage": -0.02, "playedPercent": 40 },
      "reaches": { "4": 3, "5": 37, "6": 50, "7": 7, "8": 1, "9": 1 },
      "notes": "any note",
      "source": "local"
    }
  ]
}
```

字段：
- `heroId`（必填）：卡牌 id，例如 `BG24_HERO_100`
- `fromTier` / `toTier`：展示的升级段（可选，默认 3 / 4）
- `best` / `mostPlayed`（可选）：
  - `turns`: `[首次到 Tier2 的回合, 首次到 Tier3 的回合, 首次到 Tier4 的回合]`
  - `vsAverage`：平均名次相对英雄平均的差值（负值更好）
  - `playedPercent`：该路径占比（0–100）
- `reaches`（可选）：`{ "回合": 百分比 }`，首次到达 `toTier` 的分布
- `notes` / `source`：可选展示/溯源文字
- 未知字段会被忽略；`schemaVersion` 当前为 1。

## 自动推导示例（当前本地 2 局）
```
BG23_HERO_303: best=2-5-6 most=2-5-6 reaches={"6":100.0} notes=1 local games
BG30_HERO_304: best=2-5-7 most=2-5-7 reaches={"7":100.0} notes=1 local games
```
`--bg-curves-check` 会打印当前 derived/localOverride/api 数量。
