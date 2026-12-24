import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor enum SettingsWindow {
  static let isDiagnostic = CommandLine.arguments.contains {
    $0 == "--overlay-previews" || $0.hasPrefix("--") && ($0.hasSuffix("-check") || $0.hasSuffix("-test") || $0.hasSuffix("-cli"))
  }
  static var window:NSWindow?
  private static var launched = false
  static func onLaunch() {
    guard !isDiagnostic, !launched else { return }
    launched = true
    let action = SettingsCenterBackend.shared.choices["onLaunch"]
    let targets = ["Open Battle.net":"net.battle.app","Launch Hearthstone":"unity.Blizzard Entertainment.Hearthstone"]
    guard let id = targets[action ?? ""], NSRunningApplication.runningApplications(withBundleIdentifier:id).isEmpty else { return }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) else {
      SettingsCenterBackend.shared.notice = "未找到所选启动应用"
      return
    }
    NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration()) { _,error in
      if let error { Task { @MainActor in SettingsCenterBackend.shared.notice = error.localizedDescription } }
    }
  }
  static func show(_ library:ReferenceLibraryBackend,_ meta:ConstructedMetaBackend,_ replays:ReplaysBackend) {
    if window == nil {
      let w = NSWindow(contentRect:NSRect(x:0,y:0,width:820,height:650),
        styleMask:[.titled,.fullSizeContentView,.resizable,.closable],backing:.buffered,defer:false)
      w.isReleasedWhenClosed = false
      w.title = "Firestone · 设置"
      w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
      w.titleVisibility = .hidden
      w.titlebarAppearsTransparent = true
      w.isMovableByWindowBackground = true
      for button in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton] { w.standardWindowButton(button)?.isHidden = true }
      w.contentView = NSHostingView(rootView:DesktopZoom { SettingsCenterView() }
        .environmentObject(library).environmentObject(meta).environmentObject(replays)
        .preferredColorScheme(.dark).ignoresSafeArea())
      w.contentMinSize = NSSize(width:740,height:460)
      w.center()
      w.setFrameAutosaveName("FirestoneSettings")
      window = w
    }
    if window?.isVisible != true {
      SettingsCenterBackend.shared.clearFilters()
    }
    guard let w = window else { return }
    if w.isMiniaturized { w.deminiaturize(nil) }
    let header = NSRect(x:w.frame.midX-40,y:w.frame.maxY-36,width:80,height:24)
    if !NSScreen.screens.contains(where:{ $0.visibleFrame.intersects(header) }) { w.center() }
    NSApp.activate(ignoringOtherApps:true)
    w.makeKeyAndOrderFront(nil)
  }

  static func confirm(_ prompt:String,_ info:String) -> Bool {
    let alert = NSAlert()
    alert.messageText = prompt
    alert.informativeText = info
    alert.addButton(withTitle:"继续")
    alert.addButton(withTitle:"取消").keyEquivalent = "\u{1b}"
    return alert.runModal() == .alertFirstButtonReturn
  }
  static func restart() {
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at:Bundle.main.bundleURL,configuration:config) { app,error in
      Task { @MainActor in
        guard let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
          SettingsCenterBackend.shared.notice = error?.localizedDescription ?? "未能重启，当前窗口已保留"
          return
        }
        NSApp.terminate(nil)
      }
    }
  }
  static func file() -> URL? {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.json]
    return p.runModal() == .OK ? p.url : nil
  }
  static func clearCache() throws -> Int {
    let dir = ReferenceLibraryCache.directoryURL
    let fm = FileManager.default
    var names = ["constructed_meta_cache.json","bg-stats-cache.json","reference_library.json"]
    for code in SettingsText.codes.values {
      names.append("settings-labels-"+code+".json")
      names.append("settings-labels-ai-"+code+".json")
    }
    var count = 0
    for name in names {
      let file = dir.appendingPathComponent(name)
      if fm.fileExists(atPath:file.path), try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true {
        try fm.removeItem(at:file)
        count += 1
      }
    }
    URLCache.shared.removeAllCachedResponses()
    return count
  }
}

extension SettingsCenterView {
  func act(_ id:String) {
    backend.notice = ""
    do {
      switch id {
      case "btn00":
        guard SettingsWindow.confirm("重置设置和浮窗位置？","保留本机对局、云端连接和数据源。") else { return }
        backend.resetAll()
        backend.notice = "已恢复默认设置"
      case "btn01":
        if SettingsWindow.confirm("重启 Firestone？","将重新载入客户端，炉石传说保持运行。") { SettingsWindow.restart() }
      case "btn11":
        NSWorkspace.shared.open(ReferenceLibraryCache.directoryURL)
      case "btn12":
        guard SettingsWindow.confirm("清理下载缓存？","将移除卡牌池更新、环境套牌、统计和译文缓存。不会删除对局。") else { return }
        backend.notice = "已清理 \(try SettingsWindow.clearCache()) 个缓存文件"
      case "btn21","btn22":
        if id == "btn22" {
          replays.gameMode = "All game modes"
          replays.region = "All regions"
          replays.heroQuery = ""
          replays.opponentQuery = ""
          replays.showingDetail = false
          backend.choices.removeValue(forKey:"replaysLoadPeriod")
          backend.save()
        }
        LocalHistory.shared.reload()
        ArenaStore.shared.reload()
        try BGStore.shared.reloadHistory()
        backend.notice = "已重载 \(replays.records.count) 条回放记录"
      case "btn30":
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Firestone-Settings.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try backend.exportPreferences().write(to:url,options:.atomic)
        backend.notice = "设置已导出，不含对局和密钥"
      case "btn31":
        guard let url = SettingsWindow.file(), SettingsWindow.confirm("导入设置并替换当前偏好？","包括浮窗位置、快捷键和启动选项。只导入可信文件。") else { return }
        try backend.restore(Data(contentsOf:url))
        backend.notice = "已导入设置"
      case "btn09":
        guard SettingsWindow.confirm("恢复所有浮窗位置？","将取消自定义位置、尺寸拖动和临时隐藏。") else { return }
        OverlayPosition.shared.resetAll()
        LiveOverlay.shared.heights = [:]
        LiveOverlay.shared.resetTrackers()
        backend.notice = "浮窗已恢复默认位置"
      case "login": cloud.show(referenceLibrary)
      case "editShortcuts": backend.selectedPage = "manual-shortcuts"
      case "sendFeedback": NSWorkspace.shared.open(URL(string:"https://github.com/zrf2ny9fhy-hash/firestone/issues/new")!)
      case "refreshMods":
        let dir = ReferenceLibraryCache.directoryURL.appendingPathComponent("Mods")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let list = try FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        backend.notice = "模组目录共 \(list.count) 项，已在访达中打开"
        NSWorkspace.shared.open(dir)
      case "importCatalog":
        guard let url = SettingsWindow.file(), SettingsWindow.confirm("使用本地设置目录？","仅从可信来源导入，当前偏好保留。") else { return }
        try backend.loadFile(url)
        backend.notice = "已加载目录"
      case "bundle":
        let file = SettingsCenterBackend.catalogFileURL
        if FileManager.default.fileExists(atPath:file.path) {
          try FileManager.default.moveItem(at:file,to:file.appendingPathExtension(UUID().uuidString+".bak"))
        }
        backend.restoreBundled()
        backend.notice = "已恢复内置目录"
      default: backend.notice = "此操作暂不支持"
      }
    } catch { backend.notice = "操作失败 · "+error.localizedDescription }
  }
}
