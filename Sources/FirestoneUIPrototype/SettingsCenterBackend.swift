import SwiftUI
import Combine

// MARK: - Catalog definitions (Resources/SettingsCatalog/settings_catalog.json)

struct SettingsCatalog: Codable {
  var schemaVersion: Int?
  var updatedAt: String?
  var groups: [SettingsGroupDef]
  var pages: [SettingsPageDef]
  static let empty = SettingsCatalog(schemaVersion: 1, updatedAt: nil, groups: [], pages: [])
}

struct SettingsGroupDef: Codable, Identifiable {
  var id: String
  var label: String
  var pageIds: [String]
}

struct SettingsPageDef: Codable, Identifiable {
  var id: String
  var title: String
  var group: String
  var sections: [SettingsSectionDef]
}

struct SettingsSectionDef: Codable, Identifiable {
  var id: String
  var title: String?
  var description: String?
  var items: [SettingsItemDef]
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    title = try c.decodeIfPresent(String.self, forKey: .title)
    description = try c.decodeIfPresent(String.self, forKey: .description)
    items = try c.decodeIfPresent([SettingsItemDef].self, forKey: .items) ?? []
    id = try c.decodeIfPresent(String.self, forKey: .id) ?? (title ?? "") + "|" + (items.first?.id ?? "")
  }
  enum CodingKeys: String, CodingKey { case id, title, description, items }
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id); try c.encodeIfPresent(title, forKey: .title)
    try c.encodeIfPresent(description, forKey: .description); try c.encode(items, forKey: .items)
  }
}

struct SettingsItemDef: Codable, Identifiable {
  var id: String
  var label: String
  var kind: String   // toggle | slider | picker | button | note
  var help: String?
  var defaultBool: Bool?
  var defaultNumber: Double?
  var defaultString: String?
  var min: Double?
  var max: Double?
  var unit: String?
  var options: [String]?
}

/// Settings values + catalog backend.
/// - Values are persisted to ~/Library/Application Support/FirestoneUIPrototype/settings_center.json
/// - The page catalog is loaded from the bundled settings_catalog.json; can be overridden by
///   ~/Library/Application Support/FirestoneUIPrototype/settings_catalog.json (hot reload 3s)
///   or fetched from the optional `settingsCatalogURL` API (same JSON shape).
@MainActor final class SettingsCenterBackend: ObservableObject {
  static let shared = SettingsCenterBackend()
  static let catalogURLKey = "settingsCatalogURL"
  static var catalogFileURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("settings_catalog.json") }
  static var stateFileURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("settings_center.json") }

  @Published private(set) var catalog: SettingsCatalog = .empty
  @Published var bools: [String: Bool] = [:]
  @Published var numbers: [String: Double] = [:]
  @Published var choices: [String: String] = [:]
  @Published var selectedPage = "general-localization"
  @Published var search = ""
  @Published var onlyNew = false
  @Published var readIDs = Set(UserDefaults.standard.stringArray(forKey:"readSettings.017") ?? []) {
    didSet { UserDefaults.standard.set(Array(readIDs),forKey:"readSettings.017") }
  }
  static let newIDs:Set<String> = ["onLaunch","editShortcuts","bgManualDisconnect","arenaShowCardSelectionOverlay","notificationsScale","bgsShowOverlayButton","bgsForceShowPostMatchStats2","useGroupedCounters"]
  var unread:Set<String> { Self.newIDs.intersection(pages.flatMap(\.sections).flatMap(\.items).map(\.id)).subtracting(readIDs) }
  func clearFilters() { search = ""; onlyNew = false }
  func markRead(_ id:String) {
    readIDs.insert(id)
    if unread.isEmpty { onlyNew = false }
  }
  @Published var advanced = UserDefaults.standard.object(forKey:"settingsAdvanced") as? Bool ?? true {
    didSet { UserDefaults.standard.set(advanced,forKey:"settingsAdvanced") }
  }
  @Published var notice = ""
  @Published var dictionary = [String:String]()
  @Published var translating = false
  @Published var translationFailed = false
  private var languageTask:Task<Void,Never>?
  var language:String { choices["locale"] ?? "简体中文" }
  func tr(_ value:String) -> String {
    if let v = dictionary[value] { return v }
    if language == "English" {
      return ["语言":"Language","设置":"Settings","新功能":"What's new","搜索…":"Search…","显示高级设置":"Show advanced settings","隐藏高级设置":"Hide advanced settings","账号":"Account","快捷键":"Shortcuts","附加组件":"Add-ons","应用":"App","全局":"Global"][value] ?? value
    }
    return value
  }
  func translate() {
    languageTask?.cancel()
    if notice.hasSuffix("项译文已加载") || translationFailed { notice = "" }
    dictionary = [:]
    translating = false
    translationFailed = false
    let language = self.language
    let ai = flag("aiTranslations",false)
    guard let code = SettingsText.codes[language], code != "zhCN" || ai else { return }
    translating = true
    languageTask = Task {
      do {
        let values = try await SettingsText.load(code,ai:ai)
        guard !Task.isCancelled, language == self.language else { return }
        dictionary = values
        notice = language + " · " + String(values.count) + " 项译文已加载"
      } catch {
        guard !Task.isCancelled else { return }
        translationFailed = true
        notice = "语言包暂时不可用，保留中文。可点「重试」。"
      }
      translating = false
    }
  }
  @Published private(set) var catalogSource = "内置"
  @Published private(set) var catalogUpdated = ""
  @Published var statusMessage = ""
  @Published var lastError: String?

  private var timer: Timer?
  private var stamp: Date?
  /// Settings whose state is also an existing UserDefaults key used by live features.
  static let mirrors: [String: String] = [
    "referenceAutoUpdate.enabled": "referenceAutoUpdate.enabled", "bgHUD": "bgHUD",
    "bgHeroSelectWindow": "bgHeroSelectWindow", "bgShowRecap": "bgShowRecap",
    "bgShowPool": "bgShowPool", "bgShowOdds": "bgShowOdds",
    "bgShowTribes": "bgShowTribes", "bgShowRatings": "bgShowRatings"
  ]
  private struct StateFile: Codable { var bools: [String: Bool]?; var numbers: [String: Double]?; var choices: [String: String]?; var advanced:Bool?; var positions:[String:[Double]]? }

  private init() {
    loadState()
    loadBundled()
    loadLocalCatalogIfChanged()
    translate()
    if page(selectedPage) == nil { selectedPage = pages.first?.id ?? selectedPage }
    let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.loadLocalCatalogIfChanged() }
    }
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  static func decodeCatalog(_ data:Data) throws -> SettingsCatalog {
    guard data.count < 4_000_000 else { throw CocoaError(.fileReadCorruptFile) }
    var c = try JSONDecoder().decode(SettingsCatalog.self,from:data)
    // Local or downloaded catalogs can still include the retired automatic and third-party controls.
    c.pages.removeAll { $0.id == "global-reconnect" }
    for index in c.groups.indices {
      c.groups[index].pageIds.removeAll { $0 == "global-reconnect" }
    }
    let retired = Set(["bgReconnect", "bgAutoReconnect", "bgReconnectAfterBoard"])
    let counterNames = ["RenferalTheMalignant":"雷弗拉尔，恶念巨蛛","Kiljaeden":"基尔加丹","RafaamTime":"时空大盗拉法姆",
                        "RuniTemporalGuardian":"时光卫士露妮","TableFlip":"掀桌子","ElizaGoreblade":"伊丽扎·刺刃"]
    for p in c.pages.indices {
      for s in c.pages[p].sections.indices {
        c.pages[p].sections[s].items.removeAll { retired.contains($0.id) }
        for i in c.pages[p].sections[s].items.indices {
          let id = c.pages[p].sections[s].items[i].id
          switch id {
          case "flashWindowOnYourTurn":
            c.pages[p].sections[s].items[i].label = "回合开始时闪烁提示"
            c.pages[p].sections[s].items[i].help = "己方回合或战棋招募开始时点亮炉石窗口边框。切到后台时弹跳提示 Firestone 图标。"
          case "showNotificationOnYourTurn":
            c.pages[p].sections[s].items[i].label = "显示 macOS 系统通知"
            c.pages[p].sections[s].items[i].help = "己方回合或战棋招募开始时发送系统通知。"
          case "globalZoomLevel":
            c.pages[p].sections[s].items[i].help = "缩放主窗口和设置窗口，可横向和纵向滚动。游戏浮窗保留独立缩放。"
          case "closeToTray":
            c.pages[p].sections[s].items[i].label = "关闭主窗口时保留在菜单栏"
            c.pages[p].sections[s].items[i].help = "使用窗口关闭按钮或 ⌘W 隐藏主窗口。点击菜单栏火焰图标可恢复或退出。"
          case "overlayShowGiftedCardsInSeparateLine":
            c.pages[p].sections[s].items[i].help = "按公开的来源分行，未知来源统一标为衍生。此设置优先于相同编号合并。"
          case "overlayShowTransformedInto":
            c.pages[p].sections[s].items[i].help = "日志确认变形前后的卡牌后，在当前卡牌旁标出变形前的名称。"
          case "overlayShowDkRunes":
            c.pages[p].sections[s].items[i].help = "按所选套牌中每种符文的最高需求显示。空位表示未知。"
          case "bgsAnomalyFullOverlayScale":
            c.pages[p].sections[s].items[i].label = "畸变浮窗尺寸"
            c.pages[p].sections[s].items[i].help = "单独调整战棋畸变卡牌的显示大小。"
            c.pages[p].sections[s].items[i].defaultNumber = 100
          case "arenaShowMulliganCardImpact":
            c.pages[p].sections[s].items[i].defaultBool = true
            c.pages[p].sections[s].items[i].help = "显示起手牌的留牌率和起手胜率。缺少对应样本时显示横线。"
          case "arenaOocTrackerShowPickRate","arenaOocTrackerShowImpact","arenaOocTrackerShowCurrentOptions":
            c.pages[p].sections[s].items[i].defaultBool = true
          case "useNewCardTileStyle", "overlayGroupByZone", "opponentOverlayGroupByZone", "bgsMinionsListKeepInBounds":
            c.pages[p].sections[s].items[i].defaultBool = true
          default: break
          }
          if let name = counterNames.first(where:{ id.hasSuffix($0.key+"Counter") })?.value {
            c.pages[p].sections[s].items[i].label = name
          }
          if ["bgsUseLeaderboardDataInOverlay","bgsEnableApp","bgsFullToggle","bgHUD"].contains(id) {
            c.pages[p].sections[s].items[i].defaultBool = true
          }
          guard id == "playerBgsSpellsPlayedCounter" else { continue }
          c.pages[p].sections[s].items[i].help = "显示已施放法术的完整组数和本组进度，每组 \(TavernCounters.group) 个法术。"
        }
        if c.pages[p].sections[s].id == "decktracker-global-counters", s > 0 {
          c.pages[p].sections[s].id = "decktracker-extra-counters"
        }
      }
    }
    let ids = Set(c.pages.map(\.id))
    let items = c.pages.flatMap(\.sections).flatMap(\.items)
    guard !ids.isEmpty, ids.count == c.pages.count, !c.groups.isEmpty,
          Set(c.groups.map(\.id)).count == c.groups.count,
          Set(c.groups.flatMap(\.pageIds)) == ids,
          c.groups.allSatisfy({ Set($0.pageIds).count == $0.pageIds.count }),
          c.pages.allSatisfy({ Set($0.sections.map(\.id)).count == $0.sections.count }),
          Set(items.map(\.id)).count == items.count else { throw CocoaError(.fileReadCorruptFile) }
    for item in items {
      if item.kind == "slider" {
        guard let low = item.min, let high = item.max, low < high, low >= -1000000, high <= 1000000,
              (low...high).contains(item.defaultNumber ?? low) else { throw CocoaError(.fileReadCorruptFile) }
      }
      if item.kind == "picker", item.options?.isEmpty != false { throw CocoaError(.fileReadCorruptFile) }
    }
    return c
  }

  private func loadBundled() {
    guard catalog.pages.isEmpty else { return }
    for root in FSResources.roots {
      let url = root.appendingPathComponent("SettingsCatalog/settings_catalog.json")
      if let data = try? Data(contentsOf: url),
         let c = try? Self.decodeCatalog(data) {
        catalog = c; catalogSource = "内置"; catalogUpdated = c.updatedAt ?? ""
        return
      }
    }
    lastError = "settings_catalog.json not found in bundle resources"
  }

  private func loadLocalCatalogIfChanged() {
    let url = Self.catalogFileURL
    let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil
    if mtime != stamp {
      stamp = mtime
      if mtime == nil { restoreBundled(); return }
      if let data = try? Data(contentsOf: url), let c = try? Self.decodeCatalog(data) {
        catalog = c; catalogSource = "本地目录"; catalogUpdated = c.updatedAt ?? ""
      }
    }
  }

  func restoreBundled() {
    catalog = .empty
    loadBundled()
    stamp = nil
  }
  func loadFile(_ url: URL) throws {
    let data = try Data(contentsOf: url)
    let c = try Self.decodeCatalog(data)
    try data.write(to: Self.catalogFileURL, options: .atomic)
    catalog = c; catalogSource = "本地目录"; catalogUpdated = c.updatedAt ?? ""
    stamp = (try? FileManager.default.attributesOfItem(atPath: Self.catalogFileURL.path)[.modificationDate] as? Date) ?? nil
  }

  /// Optional API: GET/HOST must return the same SettingsCatalog JSON shape.
  func refreshCatalogFromAPI() async {
    let raw = (UserDefaults.standard.string(forKey: Self.catalogURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: raw), let scheme = url.scheme, ["http","https"].contains(scheme) else {
      statusMessage = "未配置设置目录 API URL"; return
    }
    statusMessage = "正在更新设置目录…"
    do {
      var req = URLRequest(url: url); req.timeoutInterval = 60
      let (data, response) = try await URLSession.shared.data(for: req)
      let code = (response as? HTTPURLResponse)?.statusCode ?? -1
      guard code == 200 else { throw URLError(.badServerResponse) }
      let c = try Self.decodeCatalog(data)
      try data.write(to: Self.catalogFileURL, options: .atomic)
      catalog = c; catalogSource = "API"; catalogUpdated = c.updatedAt ?? ""
      statusMessage = "设置目录已从 API 更新（\(c.pages.count) 页面）"
      lastError = nil
    } catch {
      statusMessage = "设置目录 API 更新失败"; lastError = error.localizedDescription
    }
  }

  private(set) var revision = 0
  func save() {
    revision &+= 1
    let s = StateFile(bools: bools, numbers: numbers, choices: choices)
    do { try JSONEncoder().encode(s).write(to:Self.stateFileURL,options:.atomic) } catch { notice = "保存失败 · "+error.localizedDescription }
  }
  private func loadState() {
    guard let d = try? Data(contentsOf: Self.stateFileURL),
          let s = try? JSONDecoder().decode(StateFile.self, from: d) else { return }
    bools = s.bools ?? [:]; numbers = s.numbers ?? [:]; choices = s.choices ?? [:]
    if choices["locale"] == nil, let old = choices["language"], SettingsText.codes[old] != nil { choices["locale"] = old }
    if ["最新补丁","本赛季内"].contains(choices["replaysLoadPeriod"] ?? "") { choices.removeValue(forKey:"replaysLoadPeriod") }
  }
  func exportPreferences() throws -> Data {
    var values = bools.filter { Self.key($0.key) == $0.key }
    for id in Self.mirrors.keys { values[id] = flag(id) }
    let state = StateFile(bools:values,numbers:numbers,choices:choices,advanced:advanced,positions:OverlayPosition.shared.snapshot)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
    return try encoder.encode(state)
  }

  func restore(_ data:Data) throws {
    guard data.count <= 2_000_000 else { throw CocoaError(.fileReadCorruptFile) }
    let file = try JSONDecoder().decode(StateFile.self,from:data)
    guard file.bools != nil || file.numbers != nil || file.choices != nil else { throw CocoaError(.fileReadCorruptFile) }
    var b = [String:Bool](), n = [String:Double](), c = [String:String]()
    for item in pages.flatMap(\.sections).flatMap(\.items) {
      let id = item.id
      if item.kind == "toggle", let value = file.bools?[id] { b[Self.key(id)] = value }
      if item.kind == "slider", let value = file.numbers?[id] {
        guard (item.min ?? 0) <= value, value <= (item.max ?? 100), value.isFinite else { throw CocoaError(.fileReadCorruptFile) }
        n[id] = value
      }
      if item.kind == "picker", let value = file.choices?[id] {
        guard item.options?.contains(value) == true else { throw CocoaError(.fileReadCorruptFile) }
        c[id] = value
      }
    }
    for id in Self.mirrors.keys { if let value = file.bools?[id] { b[id] = value } }
    for (id,key) in SettingsShortcut.defaults {
      let v = file.choices?[id] ?? key
      guard SettingsShortcut.valid(v,for:id), v.isEmpty || !SettingsShortcut.defaults.keys.contains(where: { c[$0] == v }) else { throw CocoaError(.fileReadCorruptFile) }
      c[id] = v
    }
    guard !b.isEmpty || !n.isEmpty || file.choices?.keys.contains(where: { c[$0] != nil }) == true else { throw CocoaError(.fileReadCorruptFile) }
    if let offsets = file.positions {
      guard offsets.values.allSatisfy({ $0.count == 2 && $0.allSatisfy { abs($0) <= 2 } }) else { throw CocoaError(.fileReadCorruptFile) }
    }
    try JSONEncoder().encode(StateFile(bools:b,numbers:n,choices:c)).write(to:Self.stateFileURL,options:.atomic)
    bools = b; numbers = n; choices = c
    revision &+= 1
    if let value = file.advanced { advanced = value }
    if let values = file.positions { OverlayPosition.shared.restore(values) }
    syncMirrors()
    translate()
  }
  func resetAll() {
    bools = [:]; numbers = [:]; choices = [:]; advanced = true
    syncMirrors()
    OverlayPosition.shared.resetAll()
    LiveOverlay.shared.resetTrackers()
    LiveOverlay.shared.heights = [:]
    translate()
    save()
  }
  private func syncMirrors() {
    for (id,key) in Self.mirrors { apply(key,bools[id] ?? true) }
    BGStore.shared.resetSimulation()
  }
  private func apply(_ key:String,_ v:Bool) {
    if key == "bgHUD" { BGStore.shared.overlays = v }
    else if key == "referenceAutoUpdate.enabled" { ReferenceLibraryAutoUpdater.shared.enabled = v }
    else { UserDefaults.standard.set(v,forKey:key) }
  }
  static func key(_ id:String) -> String {
    ["bgsEnableApp":"bgHUD","decktracker-overlays::arenaDraftOverlayScale":"arena-general::arenaDraftOverlayScale","bgsShowHeroSelectionScreen":"bgHeroSelectWindow","bgsFullToggle":"bgHUD",
     "bgsEnableBattleSimulationOverlay":"bgShowOdds","bgsEnableMinionListOverlay":"bgShowPool",
     "showCurrentSessionWidgetBgs":"bgShowRecap","bgsShowAvailableTribesOverlay":"bgShowTribes",
     "bgsShowMmrInLeaderboardOverlay":"bgShowRatings","decktracker-global::useStreamerMode":"global-streamer::useStreamerMode"][id] ?? id
  }
  func flag(_ id:String,_ fallback:Bool = true) -> Bool {
    let k = Self.key(id)
    if let pref = Self.mirrors[k], let v = UserDefaults.standard.object(forKey:pref) as? Bool { return v }
    if Self.mirrors[k] != nil {
      return bools[k] ?? (k == "bgHeroSelectWindow" ? bools["bgsShowHeroSelectionScreen"] : nil) ?? fallback
    }
    return bools[k] ?? bools[id] ?? fallback
  }
  func setFlag(_ id:String,_ value:Bool) {
    let k = Self.key(id)
    bools[k] = value
    if k == "bgHeroSelectWindow" { bools["bgsShowHeroSelectionScreen"] = value }
    if let key = Self.mirrors[k] { apply(key,value) }
    if value && id == "showNotificationOnYourTurn" { TurnAlert.authorize() }
    if id == "aiTranslations" { translate() }
    if id == "bgsEnableSimulation" { BGStore.shared.resetSimulation() }
    if value && id == "bgsHideSimResultsOnRecruit" { bools["bgsShowSimResultsOnlyOnRecruit"] = false }
    if value && id == "bgsShowSimResultsOnlyOnRecruit" { bools["bgsHideSimResultsOnRecruit"] = false }
    save()
  }
  func heroBinding(_ id:String) -> Binding<Bool> {
    Binding(get:{ self.flag(id) },set:{ self.setFlag(id,$0) })
  }
  var heroScale: Double { amount("bgsHeroSelectionOverlayScale") }
  func amount(_ id:String,_ fallback:Double = 100) -> Double {
    let key = Self.key(id)
    let legacy = key == "arena-general::arenaDraftOverlayScale" ? numbers["decktracker-overlays::arenaDraftOverlayScale"] : nil
    guard let value = numbers[key] ?? legacy ?? numbers[id], value.isFinite else { return fallback }
    return min(1_000_000,max(0,value))
  }
  func factor(_ id:String) -> CGFloat {
    let low:Double = id.hasSuffix("Opacity") ? 0 : 0.1
    return min(4,max(low,CGFloat(amount(id)/100)))
  }
  func boolBinding(_ item: SettingsItemDef) -> Binding<Bool> {
    Binding(get:{ self.flag(item.id,item.defaultBool ?? false) },set:{ self.setFlag(item.id,$0) })
  }
  func numberBinding(_ item: SettingsItemDef) -> Binding<Double> {
    Binding(get: { min(item.max ?? 100,max(item.min ?? 0,self.amount(item.id,item.defaultNumber ?? 0))) },
            set: { v in self.numbers[Self.key(item.id)] = min(item.max ?? 100,max(item.min ?? 0,v.rounded())); self.save() })
  }
  func choiceBinding(_ item: SettingsItemDef) -> Binding<String> {
    Binding(get: { self.choices[item.id] ?? item.defaultString ?? item.options?.first ?? "" },
            set: { v in
              guard item.options?.contains(v) == true else { return }
              self.choices[item.id] = v; self.save()
              if item.id == "locale" { self.translate() }
            })
  }

  func page(_ id: String) -> SettingsPageDef? { catalog.pages.first { $0.id == id } }
  var groups: [SettingsGroupDef] { catalog.groups }
  var pages: [SettingsPageDef] { catalog.pages }
}
