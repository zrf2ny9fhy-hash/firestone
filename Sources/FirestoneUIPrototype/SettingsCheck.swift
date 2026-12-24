import SwiftUI

@MainActor enum SettingsCheck {
  static func run() async throws {
    let prefs = SettingsCenterBackend.shared
    let items = prefs.pages.flatMap(\.sections).flatMap(\.items)
    func verify(_ value:Bool,_ name:String) throws {
      if !value { throw NSError(domain:name,code:1) }
    }
    try verify(prefs.pages.count == 40 && prefs.groups.count == 12,"catalog")
    try verify(items.filter { $0.kind == "button" }.count == 15,"actions")
    try verify(!items.contains { $0.label.contains("{{") },"placeholders")
    try verify(items.first { $0.id == "bgsSimulatorNumberOfSims" }?.max == 49999,"simulation")
    let odds = prefs.page("battlegrounds-battle-odds")!
    func count(_ query:String) -> Int { prefs.filtered(odds,query:query)?.sections.flatMap(\.items).count ?? 0 }
    try verify(count("bgsSimulatorNumberOfSims") == (prefs.advanced ? 1 : 0) && count("zero-hits-000") == 0,"search")
    prefs.onlyNew = true
    let newRows = prefs.pages.compactMap { prefs.filtered($0,query:"") }.flatMap(\.sections).flatMap(\.items)
    try verify(Set(newRows.map(\.id)) == prefs.unread,"new items")
    prefs.clearFilters()
    try verify(SettingsCenterBackend.key("bgsFullToggle") == "bgHUD","aliases")
    let before = try prefs.exportPreferences()
    for bad in [#"{}"#,#"{"numbers":{"bgsSimulatorNumberOfSims":99999}}"#,#"{"choices":{"locale":"xyz"}}"#] {
      do { try prefs.restore(Data(bad.utf8)); throw NSError(domain:"bad import accepted",code:1) }
      catch is CocoaError {}
    }
    try verify(before == (try prefs.exportPreferences()),"atomic import")
    // Preference writes are restricted to the standalone SwiftPM binary's test domain.
    if Bundle.main.bundleIdentifier == nil {
      defer { try? prefs.restore(before) }
      prefs.advanced = false
      try verify(count("bgsSimulatorNumberOfSims") == 0 && count("模拟次数") == 1,"advanced off")
      prefs.advanced = true
      try verify(count("模拟次数") == 2,"advanced on")
      prefs.setFlag("bgsFullToggle",false)
      try verify(!prefs.flag("bgHUD"),"HUD toggle")
      prefs.chooseShortcut("mainShortcut","B")
      try verify(SettingsShortcut.key("bgShortcut") == "C","shortcut swap")
      prefs.setFlag("bgsShowSimResultsOnlyOnRecruit",true)
      prefs.setFlag("bgsHideSimResultsOnRecruit",true)
      try verify(!prefs.flag("bgsShowSimResultsOnlyOnRecruit"),"exclusive")
      prefs.numbers["bgsSimulatorNumberOfSims"] = 12345
      let roundtrip = try prefs.exportPreferences()
      prefs.resetAll()
      try prefs.restore(roundtrip)
      try verify(!prefs.flag("bgHUD") && prefs.amount("bgsSimulatorNumberOfSims") == 12345,"roundtrip")
      print("PASS advanced, defaults, shortcuts and export round trip")
    }
    if CommandLine.arguments.contains("--translations-check") {
      let labels = try await SettingsText.load("enUS")
      let ai = try await SettingsText.load("zhCN",ai:true)
      try verify(labels.count > 100 && ai["On Firestone launch"] != nil,"translations")
      print("PASS translations",labels.count,ai.count)
    }
    print("PASS settings",prefs.pages.count,items.count,items.filter { SettingsCenterBackend.supported($0) }.count)
  }
}
