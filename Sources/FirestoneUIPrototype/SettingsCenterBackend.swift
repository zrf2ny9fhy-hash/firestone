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
  @Published var selectedPage = "localization"
  @Published var search = ""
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
  private struct StateFile: Codable { var bools: [String: Bool]?; var numbers: [String: Double]?; var choices: [String: String]? }

  private init() {
    loadState()
    for (id, key) in Self.mirrors {
      if bools[id] == nil, let v = UserDefaults.standard.object(forKey: key) as? Bool { bools[id] = v }
    }
    loadBundled()
    loadLocalCatalogIfChanged()
    if page(selectedPage) == nil { selectedPage = pages.first?.id ?? selectedPage }
    let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.loadLocalCatalogIfChanged() }
    }
    RunLoop.main.add(t, forMode: .common)
    timer = t
  }

  private func loadBundled() {
    guard catalog.pages.isEmpty else { return }
    for root in FSResources.roots {
      let url = root.appendingPathComponent("SettingsCatalog/settings_catalog.json")
      if let data = try? Data(contentsOf: url),
         let c = try? JSONDecoder().decode(SettingsCatalog.self, from: data) {
        catalog = c; catalogSource = "内置"; catalogUpdated = "2026-12-22"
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
      if let data = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(SettingsCatalog.self, from: data) {
        catalog = c; catalogSource = "本地目录"; catalogUpdated = c.updatedAt ?? ""
      }
    }
  }

  func loadFile(_ url: URL) throws {
    let data = try Data(contentsOf: url)
    let c = try JSONDecoder().decode(SettingsCatalog.self, from: data)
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
      let c = try JSONDecoder().decode(SettingsCatalog.self, from: data)
      try data.write(to: Self.catalogFileURL, options: .atomic)
      catalog = c; catalogSource = "API"; catalogUpdated = c.updatedAt ?? ""
      statusMessage = "设置目录已从 API 更新（\(c.pages.count) 页面）"
      lastError = nil
    } catch {
      statusMessage = "设置目录 API 更新失败"; lastError = error.localizedDescription
    }
  }

  func save() {
    let s = StateFile(bools: bools, numbers: numbers, choices: choices)
    if let d = try? JSONEncoder().encode(s) { try? d.write(to: Self.stateFileURL, options: .atomic) }
  }
  private func loadState() {
    guard let d = try? Data(contentsOf: Self.stateFileURL),
          let s = try? JSONDecoder().decode(StateFile.self, from: d) else { return }
    bools = s.bools ?? [:]; numbers = s.numbers ?? [:]; choices = s.choices ?? [:]
  }
  func resetAll() { bools = [:]; numbers = [:]; choices = [:]; save() }

  func heroBinding(_ id:String) -> Binding<Bool> {
    let key = id == "bgsShowHeroSelectionScreen" ? "bgHeroSelectWindow" : id
    let fallback = ["bgHeroSelectWindow","bgsShowHeroSelectionTiers","bgsShowHeroSelectionAchievements"].contains(key)
    return Binding(get: { [self] in
      bools[key] ?? (key == "bgHeroSelectWindow" ? bools["bgsShowHeroSelectionScreen"] : nil) ?? fallback
    }, set: { [self] value in
      bools[key] = value
      if key == "bgHeroSelectWindow" {
        bools["bgsShowHeroSelectionScreen"] = value
        UserDefaults.standard.set(value,forKey:key)
      }
      save()
    })
  }
  var heroScale: Double { numbers["bgsHeroSelectionOverlayScale"] ?? 100 }

  func boolBinding(_ item: SettingsItemDef) -> Binding<Bool> {
    if ["bgHeroSelectWindow","bgsShowHeroSelectionScreen","bgsShowHeroSelectionTiers","bgsShowHeroSelectionAchievements"].contains(item.id) {
      return heroBinding(item.id)
    }
    return Binding(get: { [self] in bools[item.id] ?? item.defaultBool ?? false },
            set: { [self] v in
              bools[item.id] = v; save()
              if let key = Self.mirrors[item.id] {
                if key == "bgHUD" { BGStore.shared.overlays = v }
                else if key == "referenceAutoUpdate.enabled" { ReferenceLibraryAutoUpdater.shared.enabled = v }
                else { UserDefaults.standard.set(v, forKey: key) }
              }
            })
  }
  func numberBinding(_ item: SettingsItemDef) -> Binding<Double> {
    Binding(get: { [self] in item.id == "bgsHeroSelectionOverlayScale" ? heroScale : (numbers[item.id] ?? item.defaultNumber ?? 0) },
            set: { [self] v in numbers[item.id] = v; save() })
  }
  func choiceBinding(_ item: SettingsItemDef) -> Binding<String> {
    Binding(get: { [self] in choices[item.id] ?? item.defaultString ?? item.options?.first ?? "" },
            set: { [self] v in choices[item.id] = v; save() })
  }

  func page(_ id: String) -> SettingsPageDef? { catalog.pages.first { $0.id == id } }
  var groups: [SettingsGroupDef] { catalog.groups }
  var pages: [SettingsPageDef] { catalog.pages }
}
