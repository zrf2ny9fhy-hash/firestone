# Firestone UI Prototype v0.1 · 从零壳层 + Profile Match stats

日期：2026-12-20

## 已编码

- 新 SwiftPM macOS 13 可执行 app：`FirestoneUIPrototype`（独立于旧 HDTracker，无日志、无真实数据）。
- 原版 SVG 资源复制到 `Resources/Icons`（15 个，含 firestone_logo_no_text）；logo CSS 变量 fill 在本地副本固定为 #FFB948 才能在 NSImage 显示。无公开分发。
- 左侧 rail 按 16.12.8 截图顺序：constructed / battlegrounds / arena / duels / tavern brawl / mercenaries → replay / achievements / collection → profile / streams(LIVE) → premium heart → login avatar。communities 与 live 仍可通过 Navigate 菜单到达。
- 顶部 tabs（各模块 PageTab），右上 share/settings，mock toast。
- Profile / Match stats 高保真第一屏：4 模式卡、职业统计表、参考截图 mock 数字；XP Graph mock 柱状图。
- 其他一级模块/所有二级 tab 有可切换的 mock 生成页；`--section`、`--tab` 启动参数用于截图/验证；`Navigate` 菜单含 Back ⌘[ 与全部 AppSection。
- 截图：`01-profile-match-stats.png` sha `37f05dd2...`（修了百分比后重拍）、`02-constructed-decks.png` sha `5333d8ff...`。
- 文案：所有页面标注 UI-only mock。

## 未完成

- 除 profile/match-stats 外，其余模块页还是通用骨架，未逐屏对照截图制作内容。
- 尚未带动画/hover 全量 UX 交互、上下文菜单、过滤下拉展开、详情层级路由。
- 还没有把 149 张图逐张匹配到具体页面；目前 22 模块、路由矩阵已列。
- 没有 unit tests；只有 swift build + 启动截图验证。
- 未接 GitHub（新原型未发布）。

## 运行

```bash
cd FirestoneUIPrototype
swift run FirestoneUIPrototype
# 或
swift run FirestoneUIPrototype --section profile --tab match-stats
```

## 修复记录（用户反馈：战棋界面有问题）

- 13 个 Battlegrounds category 全塞顶部 tabs → 1280 窗口右侧被撑出、share/settings 和内容被裁。
- 修复 1：TopTabs 改为水平 ScrollView + 右侧固定 share/settings。
- 修复 2：按 16.12.8 截图把顶部 tabs 收敛为 9 个（Your stats / Heroes / Quests / Trinkets / Rating / Records Broken / Perfect Games / Leaderboards / Simulator）；额外源码类目留在 route matrix。
- 结果：`03-battlegrounds-fixed.png` 里 9 tabs、右侧按钮、badge、列表均可见；`swift build` 通过。

## Firestone 命名与图标

- Window 标题从 “Firestone UI Prototype” 改为 **Firestone**。
- 新增真实 app bundle：`dist/Firestone.app`（`build-app.sh` 构建），`CFBundleName` / `CFBundleDisplayName` = **Firestone**，`CFBundleIdentifier` = `com.firestone.ui-prototype`，short version 0.1.0 / build 1。
- AppIcon：用原版 `firestone_logo_no_text.svg` 火焰（fill 固定 #FFB948）生成 1024 暖底圆角图标 → `AppIcon.icns`。
- 资源加载：.app 中优先从 `Bundle.main.resourceURL` 找 SVG，找不到才回退 `Bundle.module`；资源 bundle 仅放 `Contents/Resources`（放 app 根目录会破坏 codesign）。
- 验证：`codesign --verify --deep --strict` 通过；运行进程名 Firestone；菜单栏应用名 Firestone；原版 SVG 图标在 bundle 中仍加载。截图 `04-Firestone-app-profile.png`。
- 如何运行：`./build-app.sh` 然后 `open dist/Firestone.app`。

## AppIcon 居中/放大修正

用户反馈 logo 不够居中、应适当放大。实测原图标的火焰金色像素包围盒仅 365×508，中心 y=409.5（偏上约 102px）。将火焰放大到 475×660（约 1.3×）并按真实 alpha/金色包围盒居中到 (512,512)。新 1024 图标预览 `docs/screenshots/05-Firestone-app-icon.png`。ICNS 与 Firestone.app 重新生成、codesign 验证通过。

## AppIcon 再上移

用户再要求“图标略往上移动一点”：将火焰 logo 上移 20px，包围盒中心从 (512,511.5) 变为 (512,491.5)，b(275,162,749,821) 保留充足留白。重新生成 AppIcon.icns、签名 Firestone.app，并重开。

## AppIcon 回退修复（用户反馈）

反馈 Firestone 图标变回最早样式。检查确认 `dist/Firestone.app` 的 AppIcon.icns 与最新居中版 hash 一致（5171b497…），没有回退；真正原因是后续 UI 测试用 `.build/debug/FirestoneUIPrototype`（SwiftPM debug 可执行文件）启动，绕过了 .app bundle，Dock 显示默认开发图标。

修复：App 启动时从资源中显式读取 AppIcon.icns 并设置 `NSApplication.shared.applicationIconImage`；重新 `./build-app.sh`，终止 debug 进程，仅 `open dist/Firestone.app`。Dock 验证截图 `docs/screenshots/09-firestone-dock-icon.png`。之后不要再从 debug 可执行文件长期展示应用，开发截图用完即关。

## AppIcon 再次上移

用户要求再“略上移一点点”：火焰再上移 10px，包围盒中心由 (512,491.5) → (512,481.5)，bbox (275,152)-(749,811)。重生成 AppIcon.icns、重签 Firestone.app、重新打开。
