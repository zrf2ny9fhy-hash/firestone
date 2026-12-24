# 设置接入清单

按内置设置页核对。接入数由客户端的功能登记表决定，包含共用同一偏好的多个入口。说明行单列。登记只能确认有对应实现，还需要结合场景测试验证实际效果。

| 页面 | 接入 | 说明 | 仅保存 |
| --- | ---: | ---: | ---: |
| 本地化 （general-localization） | 2 | 0 | 0 |
| 管理员 （general-admin） | 2 | 0 | 0 |
| 加载选项 （general-launch） | 2 | 0 | 4 |
| 通知 （general-notifications） | 3 | 0 | 1 |
| 数据 （general-data） | 15 | 0 | 2 |
| 辅助功能 （general-accessibility） | 0 | 0 | 3 |
| 任务 （general-quests） | 0 | 0 | 8 |
| 抽奖 （general-lottery） | 0 | 0 | 4 |
| 小组件 （global-widgets） | 10 | 0 | 0 |
| 外观 （general-appearance） | 0 | 0 | 2 |
| 主播 （global-streamer） | 1 | 0 | 2 |
| 全局选项 （decktracker-global） | 16 | 0 | 6 |
| 浮窗 （decktracker-overlays） | 5 | 0 | 3 |
| 启动选项 （decktracker-launch） | 6 | 0 | 0 |
| 你的套牌 （decktracker-your-deck） | 96 | 0 | 8 |
| 对手的套牌 （decktracker-opponent-deck） | 73 | 0 | 13 |
| 大厅 （decktracker-lobby） | 2 | 0 | 0 |
| 起手换牌 （decktracker-mulligan） | 3 | 0 | 1 |
| 回合计时器 （decktracker-turn-timer） | 5 | 0 | 0 |
| 通用 （battlegrounds-global） | 8 | 0 | 0 |
| 浮窗 （battlegrounds-overlay） | 31 | 0 | 6 |
| 对战胜率 （battlegrounds-battle-odds） | 9 | 0 | 1 |
| 随从列表 （battlegrounds-minions-list） | 12 | 0 | 8 |
| 随从类型 （battlegrounds-tribes） | 6 | 0 | 0 |
| 战绩记录小组件 （battlegrounds-session-widget） | 6 | 0 | 1 |
| 排行榜 （battlegrounds-leaderboard） | 3 | 0 | 0 |
| 通用 （arena-general） | 11 | 0 | 2 |
| 赛季回顾 （arena-session-widget） | 6 | 0 | 3 |
| 通用 （mercenaries-general） | 0 | 0 | 12 |
| 通用 （replay-general） | 1 | 0 | 0 |
| 通用 （collection-general） | 0 | 0 | 6 |
| 通用 （achievements-general） | 0 | 0 | 4 |
| 账号 （manual-account） | 1 | 0 | 0 |
| 快捷键 （manual-shortcuts） | 1 | 0 | 0 |
| 附加组件 （manual-addons） | 0 | 1 | 1 |
| Twitch （general-twitch） | 0 | 0 | 2 |
| Discord （general-discord） | 0 | 0 | 2 |
| 提交错误 （general-bug） | 1 | 1 | 0 |
| 模组 （mods-general） | 1 | 1 | 1 |
| 第三方 （general-third-parties） | 0 | 3 | 0 |
| 重接器 （global-reconnect） | 3 | 0 | 0 |

## 设置按钮（15）

| 页面 | 控件 | 标识 |
| --- | --- | --- |
| 管理员 | 重置偏好设置 | `btn00` |
| 管理员 | 重启应用 | `btn01` |
| 数据 | 打开本地缓存 | `btn11` |
| 数据 | 清理可重新下载的缓存 | `btn12` |
| 数据 | 刷新本机记录 | `btn21` |
| 数据 | 重置回放筛选并重载 | `btn22` |
| 数据 | 导出设置 | `btn30` |
| 数据 | 导入设置 | `btn31` |
| 小组件 | 恢复默认位置 | `btn09` |
| 你的套牌 | 我的计数器 | `btn20` |
| 对手的套牌 | 对手计数器 | `btn40` |
| 账号 | 管理 Cloudflare 连接 | `login` |
| 快捷键 | 显示/隐藏主窗口、酒馆战棋窗口、显示实时信息、滚动卡池、全部浮窗 | `editShortcuts` |
| 提交错误 | 发送反馈 / 报告错误 | `sendFeedback` |
| 模组 | 刷新 | `refreshMods` |

## 仅保存的选项（106）

| 页面 | 控件 | 标识 |
| --- | --- | --- |
| 加载选项 | 游戏开始时启动 Firestone | `launchAppOnGameStart` |
| 加载选项 | 整合模式 | `collectionUseOverlay` |
| 加载选项 | 关闭到系统托盘 | `closeToTray` |
| 加载选项 | 在应用启动时隐藏版本说明 | `dontShowNewVersionNotif` |
| 通知 | 对战结束时显示经验回顾 | `showXpRecapAtGameEnd` |
| 数据 | 同意分享游戏信息 | `allowGamesShare` |
| 数据 | 禁用并清理缓存 | `disableLocalCache` |
| 辅助功能 | 使炉石窗口闪烁 | `flashWindowOnYourTurn` |
| 辅助功能 | 显示 Windows 系统通知 | `showNotificationOnYourTurn` |
| 辅助功能 | 缩放等级 | `globalZoomLevel` |
| 任务 | 启用任务小组件 | `enableQuestsWidget` |
| 任务 | 任务栏为空时也显示 | `showQuestsWidgetWhenEmpty` |
| 任务 | 在对战中显示 | `showQuestsInGame` |
| 任务 | 传统对战 | `hsShowQuestsWidget` |
| 任务 | 主界面 - 原生任务 | `hsShowQuestsWidgetOnHub` |
| 任务 | 酒馆战棋 - 原生任务 | `hsShowQuestsWidgetOnBg` |
| 任务 | 酒馆战棋 | `bgsShowQuestsWidget` |
| 任务 | 佣兵战纪 | `mercsShowQuestsWidget` |
| 抽奖 | 启用抽奖 | `general-lottery::showLottery` |
| 抽奖 | 设置浮窗 | `lotteryOverlay` |
| 抽奖 | 抽奖小组件透明度 | `lotteryOpacity` |
| 抽奖 | 抽奖小组件尺寸 | `lotteryScale` |
| 外观 | 高分辨率图片 | `collectionUseHighResImages` |
| 外观 | 新版卡牌砖块 | `useNewCardTileStyle` |
| 主播 | 显示完整的畸变浮窗 | `bgsShowAnomalyFullOverlay` |
| 主播 | 全局小组件尺寸 | `bgsAnomalyFullOverlayScale` |
| 全局选项 | 显示变形后的卡牌 | `overlayShowTransformedInto` |
| 全局选项 | 分别显示创建的卡牌 | `overlayShowGiftedCardsInSeparateLine` |
| 全局选项 | 在单独分区显示衍生（非初始牌库中的）卡牌 | `overlayShowGiftedCardsSeparateZone` |
| 全局选项 | 将相同卡牌合并列出 | `overlayGroupSameCardsTogether` |
| 全局选项 | 交易后重置位置 | `overlayResetDeckPositionAfterTrade2` |
| 全局选项 | 显示卡牌数值变化 | `overlayShowStatsChange` |
| 浮窗 | “发现”建议 | `overlayEnableDiscoverHelp` |
| 浮窗 | 发现时的卡牌数据 | `constructedShowCardStatDuringDiscovers` |
| 浮窗 | 武器使用顺序 | `decktrackerShowWeaponPlayOrderOnBoard` |
| 你的套牌 | 新式记牌器 | `overlayGroupByZone` |
| 你的套牌 | 已使用的卡牌在底端 | `overlayCardsGoToBottom` |
| 你的套牌 | 显示当前效果 | `overlayShowCurrentEffects` |
| 你的套牌 | 使用强化效果名称 | `decktracker-your-deck::overlayShowCurrentEffectsUseEnchantmentName` |
| 你的套牌 | 发现区 | `overlayShowDiscoveryZone` |
| 你的套牌 | 显示牌库顶 | `overlayShowTopCardsSeparately` |
| 你的套牌 | 显示牌库底 | `overlayShowBottomCardsSeparately` |
| 你的套牌 | 显示死亡骑士符文 | `overlayShowDkRunes` |
| 对手的套牌 | 加载已知卡牌列表 | `opponentLoadKnownDecklist` |
| 对手的套牌 | 加载AI套牌 | `opponentLoadAiDecklist` |
| 对手的套牌 | 新式记牌器 | `opponentOverlayGroupByZone` |
| 对手的套牌 | 已使用的卡牌在底端 | `opponentOverlayCardsGoToBottom` |
| 对手的套牌 | 显示当前效果 | `opponentOverlayShowCurrentEffects` |
| 对手的套牌 | 使用强化效果名称 | `decktracker-opponent-deck::overlayShowCurrentEffectsUseEnchantmentName` |
| 对手的套牌 | 显示牌库顶 | `opponentOverlayShowTopCardsSeparately` |
| 对手的套牌 | 显示牌库底 | `opponentOverlayShowBottomCardsSeparately` |
| 对手的套牌 | 显示死亡骑士符文 | `opponentOverlayShowDkRunes` |
| 对手的套牌 | 当好友列表展开时隐藏 | `hideOpponentDecktrackerWhenFriendsListIsOpen` |
| 对手的套牌 | 猜到的卡牌 | `dectrackerShowOpponentGuess` |
| 对手的套牌 | 手牌增益 | `dectrackerShowOpponentBuffInHand` |
| 对手的套牌 | 顺序信息 | `dectrackerShowOpponentSequenceInfo` |
| 起手换牌 | 当好友列表展开时隐藏 | `decktracker-mulligan::hideMulliganWhenFriendsListIsOpen` |
| 浮窗 | 显示饰品提示 | `bgsShowTrinketTipsOverlay` |
| 浮窗 | 显示饰品数据 | `bgsShowTrinketStatsOverlay` |
| 浮窗 | 显示时空扭曲统计数据 | `bgsShowTimewarpedStatsOverlay` |
| 浮窗 | 显示任务统计数据 | `bgsShowQuestStatsOverlay` |
| 浮窗 | 自动高亮随从类型 | `bgsEnableTribeAutoHighlight` |
| 浮窗 | 小组件尺寸 | `bgsQuestsOverlayScale` |
| 对战胜率 | 使用云端战斗模拟器 | `bgsUseRemoteSimulator` |
| 随从列表 | 高亮显示随从类型 | `bgsShowTribesHighlight` |
| 随从列表 | 显示伙伴 | `bgsShowBuddies` |
| 随从列表 | 显示饰品 | `bgsShowTrinkets` |
| 随从列表 | 显示所有关键词 | `bgsShowAllMechanics` |
| 随从列表 | 包括随从类型专属饰品 | `bgsIncludeTrinketsInTribeGroups` |
| 随从列表 | 显示金卡 | `bgsMinionListShowGoldenCard` |
| 随从列表 | 保持在范围内 | `bgsMinionsListKeepInBounds` |
| 随从列表 | 淡化显示更高级等级卡牌 | `bgsMinionsListCompositionsFadeHigherTierCards` |
| 战绩记录小组件 | 当好友列表展开时隐藏 | `hideCurrentSessionWidgetWhenFriendsListIsOpen` |
| 通用 | 当好友列表展开时隐藏 | `arena-general::hideMulliganWhenFriendsListIsOpen` |
| 通用 | 发现时的卡牌数据 | `arenaShowCardStatDuringDiscovers` |
| 赛季回顾 | 在游戏中显示 | `arenaShowCurrentSessionWidgetInGame` |
| 赛季回顾 | 在游戏中显示分组 | `arenaSessionWidgetShowGroupInGame` |
| 赛季回顾 | 在游戏中显示轮次 | `arenaSessionWidgetShowMatchesInGame` |
| 通用 | 启用佣兵战纪 | `mercenariesEnabled` |
| 通用 | 己方队伍小组件 | `mercenariesEnablePlayerTeamWidget` |
| 通用 | 对手队伍小组件 | `mercenariesEnableOpponentTeamWidget` |
| 通用 | 队伍小组件：悬赏地图 | `mercenariesEnableOutOfCombatPlayerTeamWidget` |
| 通用 | 队伍小组件：村庄 | `mercenariesEnableOutOfCombatPlayerTeamWidgetOnVillage` |
| 通用 | 行动顺序小组件（PvE） | `mercenariesEnableActionsQueueWidgetPvE` |
| 通用 | 行动顺序小组件（PvP） | `mercenariesEnableActionsQueueWidgetPvP` |
| 通用 | 高亮协同 | `mercenariesHighlightSynergies` |
| 通用 | 对战回合计数器 | `mercenariesShowTurnCounterInBattle` |
| 通用 | 小组件尺寸 - 你的队伍 | `mercenariesPlayerTeamOverlayScale` |
| 通用 | 小组件尺寸 - 对手队伍 | `mercenariesOpponentTeamOverlayScale` |
| 通用 | 小组件尺寸 - 行动顺序 | `mercenariesActionsQueueOverlayScale` |
| 通用 | 显示相关卡牌 | `collectionShowRelatedCards` |
| 通用 | 我的收藏中的卡牌尺寸 | `collectionCardScale` |
| 通用 | 启用通知 | `collectionEnableNotifications` |
| 通用 | 奥术之尘回顾 | `showDust` |
| 通用 | 非金色普通 | `showCommon` |
| 通用 | 奖励 | `showCardsOutsideOfPacks` |
| 通用 | 启用成就系统 | `achievementsFullEnabled` |
| 通用 | 实时追踪 | `achievements-general::showLottery` |
| 通用 | 启用Firestone 专属成就 | `achievementsEnabled2` |
| 通用 | 显示通知 | `achievementsDisplayNotifications2` |
| 附加组件 | 启用附加组件 | `enableAddons` |
| Twitch | 启用 Twitch 集成 | `enableTwitch` |
| Twitch | 显示聊天提醒 | `twitchChat` |
| Discord | Discord个性状态 | `enableDiscord` |
| Discord | 显示当前状态 | `discordRichPresence` |
| 模组 | 启用模组 | `enableMods` |

## 控件源码扫描

按文件统计控件声明，包含旧版页面和测试视图。动态生成的多个按钮可能共用一处声明。此表用于定位需继续核对的代码，不代表逐个点击通过。

| 源文件 | Button | Menu | Picker | Toggle | Slider | TextField |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [AccountProgress](../Sources/FirestoneUIPrototype/AccountProgress.swift) | 7 | 0 | 0 | 0 | 0 | 1 |
| [AchievementsViews](../Sources/FirestoneUIPrototype/AchievementsViews.swift) | 4 | 0 | 0 | 0 | 0 | 0 |
| [ArenaCardStatsViews](../Sources/FirestoneUIPrototype/ArenaCardStatsViews.swift) | 6 | 0 | 0 | 3 | 0 | 2 |
| [ArenaDraftViews](../Sources/FirestoneUIPrototype/ArenaDraftViews.swift) | 3 | 0 | 0 | 0 | 0 | 0 |
| [ArenaHighWinsViews](../Sources/FirestoneUIPrototype/ArenaHighWinsViews.swift) | 4 | 0 | 0 | 0 | 0 | 0 |
| [ArenaRunsViews](../Sources/FirestoneUIPrototype/ArenaRunsViews.swift) | 3 | 0 | 0 | 1 | 0 | 0 |
| [ArenaStatsViews](../Sources/FirestoneUIPrototype/ArenaStatsViews.swift) | 0 | 0 | 0 | 2 | 0 | 0 |
| [ArenaTierListViews](../Sources/FirestoneUIPrototype/ArenaTierListViews.swift) | 0 | 0 | 0 | 1 | 0 | 0 |
| [BGComponents](../Sources/FirestoneUIPrototype/BGComponents.swift) | 3 | 0 | 0 | 0 | 0 | 0 |
| [BGCounterWidget](../Sources/FirestoneUIPrototype/BGCounterWidget.swift) | 1 | 0 | 0 | 0 | 0 | 0 |
| [BGDetails](../Sources/FirestoneUIPrototype/BGDetails.swift) | 2 | 0 | 0 | 0 | 0 | 0 |
| [BGHeroRecommendation](../Sources/FirestoneUIPrototype/BGHeroRecommendation.swift) | 1 | 0 | 0 | 0 | 0 | 0 |
| [BGMonitor](../Sources/FirestoneUIPrototype/BGMonitor.swift) | 21 | 0 | 2 | 5 | 0 | 1 |
| [BGOverlay](../Sources/FirestoneUIPrototype/BGOverlay.swift) | 8 | 0 | 0 | 2 | 0 | 0 |
| [BGPool](../Sources/FirestoneUIPrototype/BGPool.swift) | 9 | 0 | 0 | 0 | 0 | 1 |
| [BGReconnect](../Sources/FirestoneUIPrototype/BGReconnect.swift) | 1 | 0 | 0 | 1 | 0 | 0 |
| [BGStatsFeed](../Sources/FirestoneUIPrototype/BGStatsFeed.swift) | 1 | 0 | 1 | 0 | 0 | 1 |
| [BGTable](../Sources/FirestoneUIPrototype/BGTable.swift) | 9 | 0 | 3 | 10 | 0 | 3 |
| [BGWindows](../Sources/FirestoneUIPrototype/BGWindows.swift) | 2 | 0 | 0 | 0 | 0 | 0 |
| [BGWorkspace](../Sources/FirestoneUIPrototype/BGWorkspace.swift) | 12 | 0 | 0 | 1 | 0 | 2 |
| [BattlegroundsCardsViews](../Sources/FirestoneUIPrototype/BattlegroundsCardsViews.swift) | 0 | 0 | 0 | 0 | 0 | 1 |
| [BattlegroundsHeroesViews](../Sources/FirestoneUIPrototype/BattlegroundsHeroesViews.swift) | 2 | 0 | 0 | 1 | 0 | 0 |
| [BattlegroundsPerfectGamesViews](../Sources/FirestoneUIPrototype/BattlegroundsPerfectGamesViews.swift) | 2 | 0 | 0 | 0 | 0 | 0 |
| [BattlegroundsQuestsViews](../Sources/FirestoneUIPrototype/BattlegroundsQuestsViews.swift) | 0 | 0 | 0 | 0 | 0 | 1 |
| [BattlegroundsSimulatorViews](../Sources/FirestoneUIPrototype/BattlegroundsSimulatorViews.swift) | 6 | 0 | 0 | 0 | 0 | 1 |
| [CloudHistoryView](../Sources/FirestoneUIPrototype/CloudHistoryView.swift) | 6 | 0 | 1 | 1 | 0 | 2 |
| [CollectionCardsViews](../Sources/FirestoneUIPrototype/CollectionCardsViews.swift) | 5 | 0 | 0 | 0 | 0 | 2 |
| [CollectionExtrasViews](../Sources/FirestoneUIPrototype/CollectionExtrasViews.swift) | 1 | 0 | 0 | 0 | 0 | 0 |
| [CollectionExtrasViews2](../Sources/FirestoneUIPrototype/CollectionExtrasViews2.swift) | 4 | 0 | 0 | 1 | 0 | 0 |
| [ConstructedCardLibraryView](../Sources/FirestoneUIPrototype/ConstructedCardLibraryView.swift) | 8 | 0 | 0 | 0 | 0 | 1 |
| [ConstructedDeckbuilderViews](../Sources/FirestoneUIPrototype/ConstructedDeckbuilderViews.swift) | 10 | 0 | 0 | 0 | 0 | 2 |
| [ConstructedMetaMultiFilter](../Sources/FirestoneUIPrototype/ConstructedMetaMultiFilter.swift) | 4 | 0 | 0 | 0 | 0 | 0 |
| [ConstructedMetaViews](../Sources/FirestoneUIPrototype/ConstructedMetaViews.swift) | 6 | 0 | 0 | 1 | 0 | 0 |
| [ConstructedStatsViews](../Sources/FirestoneUIPrototype/ConstructedStatsViews.swift) | 1 | 0 | 0 | 1 | 0 | 0 |
| [ConstructedTrackerLivePanel](../Sources/FirestoneUIPrototype/ConstructedTrackerLivePanel.swift) | 2 | 0 | 0 | 1 | 0 | 0 |
| [ConstructedTrackerView](../Sources/FirestoneUIPrototype/ConstructedTrackerView.swift) | 15 | 0 | 0 | 0 | 0 | 1 |
| [ConstructedViews](../Sources/FirestoneUIPrototype/ConstructedViews.swift) | 10 | 1 | 1 | 4 | 0 | 1 |
| [DuelsBucketsViews](../Sources/FirestoneUIPrototype/DuelsBucketsViews.swift) | 1 | 0 | 0 | 0 | 0 | 1 |
| [DuelsDeckbuilderViews](../Sources/FirestoneUIPrototype/DuelsDeckbuilderViews.swift) | 2 | 0 | 0 | 1 | 0 | 2 |
| [DuelsHighWinsViews](../Sources/FirestoneUIPrototype/DuelsHighWinsViews.swift) | 4 | 0 | 0 | 0 | 0 | 1 |
| [DuelsPersonalViews](../Sources/FirestoneUIPrototype/DuelsPersonalViews.swift) | 7 | 0 | 0 | 0 | 0 | 0 |
| [DuelsViews](../Sources/FirestoneUIPrototype/DuelsViews.swift) | 0 | 0 | 0 | 2 | 0 | 0 |
| [FSFilterMenu](../Sources/FirestoneUIPrototype/FSFilterMenu.swift) | 3 | 0 | 0 | 0 | 0 | 0 |
| [FirestoneUIPrototypeApp](../Sources/FirestoneUIPrototype/FirestoneUIPrototypeApp.swift) | 5 | 0 | 0 | 2 | 0 | 0 |
| [LiveOverlay](../Sources/FirestoneUIPrototype/LiveOverlay.swift) | 5 | 1 | 0 | 0 | 0 | 0 |
| [MatchSimulationView](../Sources/FirestoneUIPrototype/MatchSimulationView.swift) | 5 | 0 | 2 | 0 | 0 | 0 |
| [MercenariesViews](../Sources/FirestoneUIPrototype/MercenariesViews.swift) | 1 | 0 | 0 | 0 | 0 | 1 |
| [MetaArtStores](../Sources/FirestoneUIPrototype/MetaArtStores.swift) | 1 | 0 | 0 | 0 | 0 | 0 |
| [OpeningGuide](../Sources/FirestoneUIPrototype/OpeningGuide.swift) | 13 | 6 | 0 | 0 | 0 | 0 |
| [ReferenceLibraryViews](../Sources/FirestoneUIPrototype/ReferenceLibraryViews.swift) | 3 | 0 | 0 | 0 | 0 | 4 |
| [ReplaysViews](../Sources/FirestoneUIPrototype/ReplaysViews.swift) | 16 | 0 | 0 | 1 | 0 | 1 |
| [ResidualViews](../Sources/FirestoneUIPrototype/ResidualViews.swift) | 8 | 0 | 0 | 2 | 0 | 1 |
| [SecretHelperView](../Sources/FirestoneUIPrototype/SecretHelperView.swift) | 1 | 0 | 0 | 0 | 0 | 0 |
| [SettingsCenterView](../Sources/FirestoneUIPrototype/SettingsCenterView.swift) | 28 | 1 | 0 | 2 | 0 | 3 |
| [SettingsControls](../Sources/FirestoneUIPrototype/SettingsControls.swift) | 4 | 0 | 0 | 0 | 1 | 1 |
| [SettingsShortcuts](../Sources/FirestoneUIPrototype/SettingsShortcuts.swift) | 3 | 0 | 0 | 0 | 0 | 0 |
| [ShellView](../Sources/FirestoneUIPrototype/ShellView.swift) | 10 | 0 | 0 | 0 | 0 | 0 |
| [StreamsViews](../Sources/FirestoneUIPrototype/StreamsViews.swift) | 2 | 0 | 0 | 0 | 0 | 0 |
| [TavernBrawlViews](../Sources/FirestoneUIPrototype/TavernBrawlViews.swift) | 4 | 0 | 0 | 0 | 0 | 0 |
| [TrackerDeckSelectView](../Sources/FirestoneUIPrototype/TrackerDeckSelectView.swift) | 2 | 0 | 0 | 0 | 0 | 0 |
