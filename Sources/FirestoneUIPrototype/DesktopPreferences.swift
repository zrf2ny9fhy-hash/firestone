import SwiftUI
import AppKit
import UserNotifications

// Keep the live tracker attached to its original SwiftUI window when hidden.
@MainActor final class FirestoneTray: NSObject {
  static let shared = FirestoneTray()
  private var item: NSStatusItem?
  private weak var window: NSWindow?
  private var monitor: Any?
  private weak var originalTarget: AnyObject?
  private var originalAction: Selector?

  func configure(_ enabled: Bool, window: NSWindow) {
    guard !SettingsWindow.isDiagnostic, let button = window.standardWindowButton(.closeButton) else { return }
    if enabled {
      guard item == nil else { return }
      self.window = window
      originalTarget = button.target
      originalAction = button.action
      button.target = self
      button.action = #selector(hideMain)
      let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
      status.button?.image = NSImage(systemSymbolName:"flame.fill",accessibilityDescription:"Firestone")
      status.button?.toolTip = "Firestone"
      let menu = NSMenu()
      menu.addItem(withTitle:"显示 Firestone",action:#selector(restore),keyEquivalent:"").target = self
      menu.addItem(.separator())
      menu.addItem(withTitle:"退出 Firestone",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target = NSApp
      status.menu = menu
      item = status
      monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in
        guard let self, self.window?.isKeyWindow == true, e.charactersIgnoringModifiers == "w",
              e.modifierFlags.intersection([.command,.control,.option,.shift]) == .command else { return e }
        self.hideMain()
        return nil
      }
    } else if let item {
      if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
      button.target = originalTarget
      button.action = originalAction
      NSStatusBar.system.removeStatusItem(item)
      self.item = nil
      if !window.isVisible { restore() }
    }
  }
  @objc private func hideMain() { window?.orderOut(nil) }
  @objc private func restore() {
    window?.deminiaturize(nil)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps:true)
  }
}

struct TurnTransition {
  private var key = ""
  private var high = 0
  private var combat = false

  mutating func advance(_ snapshot:LiveSnapshot, bg:BGFrame?) -> String? {
    guard snapshot.scene == "GAMEPLAY" else { return nil }
    if let bg, !bg.game.ended {
      let id = "bg-" + bg.game.id
      let turn = bg.visibleTurn
      let notify = key == id && !bg.showingCombat && turn > high && high > 0 && combat
      if key != id { high = 0 }
      key = id
      combat = bg.showingCombat
      if !combat { high = max(high,turn) }
      return notify ? "酒馆战棋 · 第 \(turn) 回合招募开始" : nil
    }
    let m = snapshot.match
    guard snapshot.battleground == nil, m.constructed || m.isArena, !m.startStamp.isEmpty,
          m.phase == .battle || m.phase == .mulligan else { return nil }
    let id = "match-" + snapshot.gameKey
    let notify = key == id && m.phase == .battle && m.turn > high && m.me != nil && m.activePlayer == m.me
    high = key == id ? max(high,m.turn) : m.turn
    key = id
    return notify ? "轮到你出牌了" : nil
  }
}

@MainActor enum TurnAlert {
  static func authorize() {
    guard !SettingsWindow.isDiagnostic, Bundle.main.bundleIdentifier != nil else { return }
    UNUserNotificationCenter.current().requestAuthorization(options:[.alert]) { ok,_ in
      if !ok {
        Task { @MainActor in
          SettingsCenterBackend.shared.notice = "未获通知权限，请在“系统设置 → 通知 → Firestone”中允许通知。"
        }
      }
    }
  }
  static func show(_ message:String) {
    guard !SettingsWindow.isDiagnostic else { return }
    let prefs = SettingsCenterBackend.shared
    if prefs.flag("showNotificationOnYourTurn",false), Bundle.main.bundleIdentifier != nil {
      let content = UNMutableNotificationContent()
      content.title = "Firestone"
      content.body = message
      UNUserNotificationCenter.current().add(.init(identifier:"firestone.turn",content:content,trigger:nil)) { _ in }
    }
    if prefs.flag("flashWindowOnYourTurn",false) {
      guard let rect = LiveOverlay.gameRect() else {
        NSApp.requestUserAttention(.informationalRequest)
        return
      }
      let panel = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
      panel.backgroundColor = .clear
      panel.isOpaque = false
      panel.ignoresMouseEvents = true
      panel.level = .floating
      panel.collectionBehavior = [.fullScreenAuxiliary,.canJoinAllSpaces]
      panel.contentView = NSHostingView(rootView:RoundedRectangle(cornerRadius:10).strokeBorder(SC.gold,lineWidth:4))
      panel.orderFrontRegardless()
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.85
        panel.animator().alphaValue = 0
      } completionHandler: { panel.orderOut(nil) }
    }
  }
}

// At high zoom retain the original layout and make both axes reachable.
struct DesktopZoom<Content:View>: View {
  @ObservedObject private var prefs = SettingsCenterBackend.shared
  @ViewBuilder let content: () -> Content
  var body: some View {
    let zoom = max(1,prefs.factor("globalZoomLevel"))
    GeometryReader { geo in
      ScrollView(zoom > 1 ? [.horizontal,.vertical] : [],showsIndicators:zoom > 1) {
        content().frame(width:geo.size.width,height:geo.size.height)
          .scaleEffect(zoom,anchor:.topLeading)
          .frame(width:geo.size.width*zoom,height:geo.size.height*zoom,alignment:.topLeading)
      }
    }
  }
}
