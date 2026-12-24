import AppKit
import SwiftUI

enum SettingsText {
  static let codes = ["Deutsch":"deDE","English":"enUS","Español (EU)":"esES","Español (AL)":"esMX",
    "Français":"frFR","Italiano":"itIT","日本語":"jaJP","한국어":"koKR","Polski":"plPL","Português (BR)":"ptBR",
    "Русский":"ruRU","ไทย":"thTH","简体中文":"zhCN","繁體中文":"zhTW"]
  static func load(_ code:String,ai:Bool = false) async throws -> [String:String] {
    guard codes.values.contains(code) else { throw URLError(.badURL) }
    let cache = ReferenceLibraryCache.directoryURL.appendingPathComponent((ai ? "settings-labels-ai-" : "settings-labels-")+code+".json")
    if let bytes = try? Data(contentsOf:cache),
       let data = try? JSONDecoder().decode([String:String].self,from:bytes), !data.isEmpty { return data }
    let decoder = JSONDecoder()
    guard let keys = FSResources.roots.compactMap({ root -> [String:String]? in
      guard let bytes = try? Data(contentsOf:root.appendingPathComponent("SettingsCatalog/translation-keys.json")) else { return nil }
      return try? decoder.decode([String:String].self,from:bytes)
    }).first else { throw CocoaError(.fileReadNoSuchFile) }
    let url = URL(string:"https://static.zerotoheroes.com/hearthstone/data/i18n/\(code).json")!
    let (bytes,response) = try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:14))
    guard (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 4_000_000,
          let raw = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { throw URLError(.badServerResponse) }
    func string(_ path:String, in source:[String:Any]) -> String? {
      var current:Any = source
      for part in path.split(separator:".") {
        guard let next = (current as? [String:Any])?[String(part)] else { return nil }
        current = next
      }
      guard let value = current as? String, !value.isEmpty, !value.contains("{{") else { return nil }
      return value
    }
    var labels = keys.compactMapValues { string($0,in:raw) }
    if ai {
      let remote = URL(string:"https://raw.githubusercontent.com/Zero-to-Heroes/firestone-translations/main/firestone-ai/"+code+".json")!
      let (extra,result) = try await URLSession.shared.data(for:URLRequest(url:remote,timeoutInterval:12))
      guard (result as? HTTPURLResponse)?.statusCode == 200, extra.count < 4_000_000,
            let supplement = try JSONSerialization.jsonObject(with:extra) as? [String:Any] else { throw URLError(.badServerResponse) }
      for (label,key) in keys where labels[label] == nil { labels[label] = string(key,in:supplement) }
    }
    for (label,key) in ["语言":"global.language","设置":"settings.title","快捷键":"settings.general.menu.hotkeys","账号":"settings.general.menu.account","附加组件":"settings.general.menu.addons"] {
      labels[label] = string(key,in:raw) ?? labels[label]
    }
    guard labels.count > 20 else { throw URLError(.cannotParseResponse) }
    try JSONEncoder().encode(labels).write(to:cache,options:.atomic)
    return labels
  }
}

@MainActor enum SettingsShortcut {
  static let defaults = ["mainShortcut":"C","bgShortcut":"B","hudShortcut":"H"]
  static let keys = ["B","C","D","F","G","H","J","K","L","M","P","R","T","U","V","W","X","Y","Z"]
  static let codes:[String:UInt16] = ["B":11,"C":8,"D":2,"F":3,"G":5,"H":4,"J":38,"K":40,"L":37,
    "M":46,"P":35,"R":15,"T":17,"U":32,"V":9,"W":13,"X":7,"Y":16,"Z":6]
  static func key(_ id:String) -> String { SettingsCenterBackend.shared.choices[id] ?? defaults[id] ?? "" }
  static func matches(_ event:NSEvent,_ id:String) -> Bool {
    !event.isARepeat && event.modifierFlags.intersection([.option,.control,.command,.shift]) == .option && event.keyCode == codes[key(id)]
  }
  static func toggleMain() {
    if let w = NSApp.windows.first(where: { $0.title == "Firestone" && !($0 is NSPanel) }) {
      if w.isVisible && !w.isMiniaturized && NSApp.isActive { w.miniaturize(nil) }
      else { NSApp.unhide(nil); w.deminiaturize(nil); w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true) }
    }
  }
  private static var global:Any?, local:Any?
  static func start() {
    guard local == nil else { return }
    global = NSEvent.addGlobalMonitorForEvents(matching:.keyDown) { e in
      MainActor.assumeIsolated {
        if matches(e,"mainShortcut") { toggleMain() }
        if matches(e,"hudShortcut") { LiveOverlay.shared.enabled.toggle() }
      }
    }
    local = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { e in
      let consumed:Bool = MainActor.assumeIsolated {
        if NSApp.keyWindow?.firstResponder is NSTextView { return false }
        if matches(e,"mainShortcut") { toggleMain(); return true }
        if matches(e,"hudShortcut") { LiveOverlay.shared.enabled.toggle(); return true }
        if matches(e,"bgShortcut"), BGStore.shared.live?.game.ended == false {
          LiveOverlay.shared.toggleBGPanel()
          return true
        }
        return false
      }
      return consumed ? nil : e
    }
  }
}

extension SettingsCenterBackend {
  static let advancedIDs:Set<String> = [
    "launchAppOnGameStart","closeToTray","decktrackerCloseOnGameEnd","decktrackerNoDeckMode",
    "bgsEnableMinionListMouseOver","bgsSimulatorMaxDurationInMillis","bgsSimShowIntermediaryResults",
    "bgsSimulatorNumberOfSims","bgsUseRemoteSimulator","overlayWidthInPx","opponentOverlayWidthInPx",
    "disableLocalCache","replaysLoadPeriod","globalWidgetOpacity","cardTooltipNumberOfRelatedCards"
  ]
  static let integrated:Set<String> = Set("""
    arenaSessionWidgetShowGroup arenaSessionWidgetShowMatches arenaSessionWidgetNumberOfMatchesToShow
    bgsEnableSimulationSampleInOverlay bgsShowEndGameNotif playerBgsBloodGemCounter playerBgsGoldDeltaCounter
    bgsTribesOverlaySingleRow bgsMinionListShowSpellsAtBottom bgsEnableMinionListMouseOver bgsUseNewTiersHeaderStyle
    decktrackerOpponentHandScale dectrackerShowOpponentTurnDraw decktrackerCloseOnGameEnd arenaShowMulliganDeckOverview
    arenaShowMulliganCardImpact overlayShowUnknownCards decktrackerNoDeckMode overlayShowBoardCardsSeparateZone
    overlayHideGeneratedCardsInOtherZone opponentOverlayHideGeneratedCardsInOtherZone overlaySortByManaInOtherZone
    opponentOverlaySortByManaInOtherZone overlaySortHandByZoneOrder opponentOverlaySortHandByZoneOrder
    overlayDarkenUsedCards opponentOverlayDarkenUsedCards decktrackerShowMinionPlayOrderOnBoard
    decktrackerMinionPlayOrderOpacity decktrackerMinionPlayOrderScale countersWidgetsScale helpTooltipScale
    playerAttackCounter opponentAttackCounter playerMulticasterCounter opponentMulticasterCounter playerSpellCounter opponentSpellCounter playerHolySpellsCounter opponentHolySpellsCounter playerDragonsPlayedCounter opponentDragonsPlayedCounter playerCardsDrawnThisTurnCounter opponentCardsDrawnThisTurnCounter playerCardsPlayedThisTurnCounter playerDeadMinionsThisTurnCounter playerHeroPowerUsedCounter playerDragonsInHandCounter playerSecretsPlayedCounter playerComboCardsPlayedCounter playerMenagerieCounter countersScaleOther countersScaleOpponentOther
    bgsUseOverlay aiTranslations onLaunch showSessionRecapOnExit locale notificationsPosition setAllNotifications replaysLoadPeriod replaysHideGamesVsAi
    globalWidgetOpacity globalWidgetScale lockWidgetPositions decktrackerScale overlayWidthInPx
    overlayOpacityInPercent opponentOverlayScale opponentOverlayWidthInPx opponentOverlayOpacityInPercent
    opponentTracker overlayShowTooltipsOnHover overlayShowRelatedCards overlayShowTitleBar overlayShowControlBar
    overlayShowDeckWinrate overlayShowMatchupWinrate global-streamer::useStreamerMode
    constructedShowOocTracker constructedOocTrackerScale decktrackerShowMulliganDeckOverview
    decktrackerShowMulliganCardImpact decktrackerMulliganScale showTurnTimer turnTimerWidgetScale turnTimerWidgetOpacity turnTimerWidgetWidth
    decktrackerShowRanked decktrackerShowArena decktrackerShowFriendly decktrackerShowCasual decktrackerShowTavernBrawl decktrackerShowPractice
    secretsHelper secretsHelperScale overlayShowGlobalEffects opponentOverlayShowGlobalEffects
    playerFatigueCounter playerCthunCounter playerCorpsesCounter playerExcavateCounter opponentFatigueCounter
    opponentCthunCounter opponentCorpsesCounter opponentExcavateCounter countersScale countersScaleOpponent
    bgsShowHeroSelectionTiers bgsShowHeroSelectionAchievements bgsHeroSelectionOverlayScale bgsShowHeroTipsOverlay
    bgsActionCountEnabled bgsActionCountScale bgsEnableOpponentBoardMouseOver bgsOpponentBoardScale bgsOpponentOverlayAtTop
    bgsEnableSimulation bgsSimulatorNumberOfSims bgsSimulatorMaxDurationInMillis bgsSimShowIntermediaryResults
    bgsHideSimResultsOnRecruit bgsShowSimResultsOnlyOnRecruit bgsSimulatorScale bgsEnableTurnNumbertOverlay
    bgsMinionsListScale bgsShowTierSeven bgsMinionsListShowCompositions bgsShowTribeTiers bgsShowMechanicsTiers
    bgsGroupMinionsIntoTheirTribeGroup bgsShowTimewarped bgsEnableMinionAutoHighlight bgsBannedTribeScale
    sessionWidgetShowGroup sessionWidgetShowMatches sessionWidgetNumberOfMatchesToShow sessionWidgetScale sessionWidgetOpacity
    arenaShowCurrentSessionWidget arenaSessionWidgetOpacity arenaSessionWidgetScale arenaShowOocTracker arenaOocTrackerScale
    arenaShowHeroSelectionOverlay arenaShowCardSelectionOverlay
    """.split(whereSeparator:\.isWhitespace).map(String.init)).union(mirrors.keys)
  static func supported(_ item:SettingsItemDef) -> Bool {
    ["note","button"].contains(item.kind) || integrated.contains(key(item.id))
  }
  func filtered(_ page:SettingsPageDef, query:String) -> SettingsPageDef? {
    let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
    func hit(_ label:String) -> Bool {
      q.isEmpty || label.localizedCaseInsensitiveContains(q) || tr(label).localizedCaseInsensitiveContains(q)
    }
    let all = hit(page.title) || hit(page.group) || hit(page.id)
    var result = page
    result.sections = page.sections.compactMap { section in
      var copy = section
      let block = all || hit(section.title ?? "") || hit(section.description ?? "")
      copy.items = section.items.filter { item in
        (!onlyNew || Self.newIDs.contains(item.id) && !readIDs.contains(item.id)) && (advanced || onlyNew || !Self.advancedIDs.contains(item.id)) &&
          (block || hit(item.label) || hit(item.help ?? "") || hit(item.id))
      }
      if onlyNew && copy.items.isEmpty { return nil }
      return copy.items.isEmpty && (!block || section.description?.isEmpty != false) ? nil : copy
    }
    return result.sections.isEmpty && (!all || onlyNew) ? nil : result
  }
  func resetItem(_ item:SettingsItemDef) {
    switch item.kind {
    case "toggle": setFlag(item.id,item.defaultBool ?? false)
    case "slider": numbers.removeValue(forKey:item.id); save()
    case "picker": choices.removeValue(forKey:item.id); save(); if item.id == "locale" { translate() }
    default: break
    }
  }
  func chooseShortcut(_ id:String, _ value:String) {
    guard SettingsShortcut.keys.contains(value) else { return }
    let old = SettingsShortcut.key(id)
    if let other = SettingsShortcut.defaults.keys.first(where:{ $0 != id && SettingsShortcut.key($0) == value }) { choices[other] = old }
    choices[id] = value
    save()
  }
}
