# 设置窗口 / 构筑数据后端审查（v0.4.0）

## 接口一览
| 后端 | 本地文件 | 自动机制 | 远程接口 |
|---|---|---|---|
| SettingsCenterBackend（新） | `settings_center.json`（bools/numbers/choices） | 写入即保存 | `settingsCatalogURL` GET SettingsCatalog JSON → `settings_catalog.json`，3s mtime 热加载 |
| settings catalog | 内置 `Resources/SettingsCatalog/settings_catalog.json`（35 页/197 控件） | 文件夹改动自动重读 | 同上；成功写本地 |
| ReferenceLibraryAutoUpdater | `reference_library.json` | 启动 + 每 24h；官方 API | 官方中文 `webapi.blizzard.cn/hs-cards-api-server`（constructed standard/wild + tavern，按 dbfId），缺项 zhCN 客户端补全 |
| ConstructedMetaBackend（改） | bundled `meta_decks_live.json` + `constructed_meta_cache.json` | cache-first；API 可手动刷新 | `constructedMetaAPIURL` GET MetaDeckSnapshot JSON |
| BGStore / BGHeroCurveStore / BGStrategyStore | battlegrounds.sqlite, battlegrounds.json, hero_curves.json, bgs-hero-strategies.json | BG $games 自动重算等 | `bgHeroCurvesURL`、之前已建 |

**卡牌信息**：只从中文官方数据接口取 name/text（webapi.blizzard.cn，官方；缺失用 zhCN 客户端卡牌数据补）。其它源仅提供结构/统计（参考 reference-data）。

## 数据审查结果
- settings_catalog.json JSON 可解码：35 pages / 41 sections / 197 items。
- 控件类型：toggle 132、slider 24、picker 10、button 17、note 14。无重复 id。
- 检查：picker 默认必须在 options、slider min<max 且 default 在范围内；发现并修复 `zoomLevel` 默认 100 不在 [200,400]。
- 设置值写入 `settings_center.json`，每次 toggle/slider/picker 变更调用 save() 原子写。
- 新加载：`SettingsCenterView` 截屏确认显示 本地化/账号/...侧栏、本地化标题、语言 picker、AI 翻译 toggle、版本 v0.3.73→(0.4.0)。
- 参考库自测/arena/bg/live 全部 PASS（build 后）。

## 尚未闭环的 backend 风险
1. 设置目录 API URL 只经 UserDefaults，未做鉴权/重试；网络错误仅显示 lastError。
2. ConstructedMetaBackend API 无定时自动刷新（只在用户点刷新时拉）；以后要加 24h 调度。
3. 大量设置 toggle 仅是 UI 状态持久化，没有逐一接到真实行为（比如“高亮相关卡牌”等 Firestone 实际功能我们尚未实现）。
4. 逐页 UI 未像素一致（见 docs/89 底部差距）。

## v0.4.1 更新
- 设置目录来源：GitHub Firestone 源码 `settingsDefinition()` + zhCN i18n 自动导出（Node + esbuild bundle，7 个 stub 依赖）；`settings_catalog.json` 40 页 449 控件（362 toggle/54 slider/15 button/15 note/3 picker）；无重复 id（重复 field 加 page:: 前缀和 #序号）。
- 设置值 mirror：`SettingsCenterBackend.mirrors` 8 个 id → 真实 UserDefaults key；`bgHUD` 写 BGStore.shared.overlays，`referenceAutoUpdate.enabled` 写 ReferenceLibraryAutoUpdater.shared.enabled，其余写 UserDefaults。
- ConstructedMetaBackend: 注入 `constructedMetaAPIURL` 时 loadIfNeeded 立即 refresh 并建 24h Timer；无 URL 不建。
- 全量 JSON 审计：slider default 全在 range、picker default 在 options；`zoomLevel` 之前修复。
- 自测 backend/arena/bg/live PASS。
