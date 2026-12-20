# Constructed Stats slice + 中文优先本地化

## Constructed Stats (screenshots 025/026)

- `ConstructedStatsBackend` with mode `总览` / `对局矩阵`, filters 全部格式/最近 30 天/全部段位/全部套牌.
- Overview: 7 metric boxes (对局总数 24, 总时长 3 小时 02 分, 获胜回合数 7.6, 落败回合数 8.1, 胜率 58.3%, 先手胜率 45.5%, 后手胜率 69.2%), 己方职业分布 and 对手职业分布 pies + legends.
- Matchups: 11×11 class matrix with row/column 合计 (grand total 147-95). Toggles 显示为 % / 仅先手 / 仅后手 change cell labels; 11 unique Chinese short labels (死骑/德/猎/法/骑/牧/贼/萨/术/战/瞎).
- CLI hooks: `--stats-matchups`, `--stats-percent`.
- Screens: `13-zh-stats-overview.png`, `16-zh-stats-matchups.png`.
- Fixed during screenshot review: duplicated two-letter abbreviations and empty Druid/Rogue rows in the first mock matrix, then localized abbreviations.

## 中文优先

User said 优先做成中文. Localized all visible chrome in the implemented app shell + slices:

- AppSection titles: 构筑模式 / 酒馆战棋 / 竞技场 / 对决模式 / 乱斗模式 / 佣兵战纪 / 对局回放 / 成就 / 收藏 / 个人档案 / 社区 / 直播 / 实时 / 会员 / 账号 / 设置.
- PageTab titles for every module (e.g. 我的套牌 / 环境套牌 / 环境流派 / 统计 / 排行 / 套牌构筑器; 我的统计/英雄/任务/饰品/评分/破纪录/完美对局/排行榜/模拟器).
- Constructed My Decks and Deck Detail: filters, status, buttons, headers, empty states, replay 胜/负, class names and dates (e.g. 2023年11月7日).
- Meta Decks + Meta detail: filters, headers, class/archetype, locked tabs 卡牌统计/对阵数据, card column titles.
- Stats: mode labels, metrics, pie titles/legends, matrix short names, toggles, 合计.
- Profile Match stats / Settings / placeholder descriptions / toast / command menu (导航/返回) are Chinese.
- Backend filter values were changed to Chinese together with comparisons and `--backend-self-test`; tests PASS.
- Internal PageTab ids and code identifiers are unchanged for routing. Sample deck names and card proper nouns stay as data (not chrome), so they may remain English until an official zh-CN dataset is wired.
- Screens: `12-zh-my-decks.png`, `14-zh-meta-decks.png`, `15-zh-meta-detail.png`, `17-zh-profile-match-stats.png`.
- Fixed Chinese date wrapping on My Decks grid cards (shorter 使用： label + lineLimit 1 + minScale 0.68).
