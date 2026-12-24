import AppKit
import SwiftUI

final class OverlayHost<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum BGHover {
  static func rank(x: CGFloat, y: CGFloat) -> Int? {
    guard (-0.69 ... -0.55).contains(x), (0.14..<0.86).contains(y) else { return nil }
    return min(8, Int((y - 0.14) / 0.09) + 1)
  }
  static func curve(x: CGFloat, y: CGFloat) -> Bool {
    (-0.211 ... -0.107).contains(x) && (0.102...0.258).contains(y)
  }
}

struct BGAPMView: View {
  var frame: BGFrame
  var body: some View {
    VStack(spacing: 2) {
      let hud =
        frame.showingCombat
        ? frame.game.rounds.last(where: { $0.id == frame.visibleTurn })?.hud : nil
      row("ACTIONS THIS TURN", String(hud?.actions ?? frame.actions))
      row("PEAK APM", bgNum(hud?.peakApm ?? frame.peakApm, 1))
      row("AVERAGE APM", bgNum(hud?.avgApm ?? frame.avgApm, 1))
    }.padding(5).background(BGInk.glass.opacity(0.84), in: RoundedRectangle(cornerRadius: 6))
  }
  private func row(_ name: String, _ value: String) -> some View {
    HStack(spacing: 2) {
      Text(name).font(FSFont.ui(8)).foregroundStyle(Color(hex: 0xEBC3CF))
      Spacer(minLength: 1)
      Text(value).font(FSFont.ui(15, weight: .semibold)).monospacedDigit().foregroundStyle(
        BGInk.gold
      ).frame(width: 43)
    }.lineLimit(1).minimumScaleFactor(0.68).padding(.horizontal, 5).frame(height: 30)
      .background(Color.white.opacity(0.052), in: RoundedRectangle(cornerRadius: 3))
  }
}

@MainActor final class BGOverlay {
  private var windows = [Int: OverlayPanel]()
  private var visible = Set<Int>()
  private var last = "", closed = false, resultClosed = false
  private var area = CGRect.zero
  private var heroPanel = BGHeroPanelState()
  private var currentStage = ""
  private var ocr: Task<Void, Never>?
  private var lastOCR = Date.distantPast
  private var shortcut: Any?
  private var previousHover: Int?
  private var curveActive = false
  private let store: BGStore
  private let reconnect = BGReconnect()
  var reconnectPending: Bool { reconnect.busy }
  private let ratingScanner = BGRatingScanner()
  init(store: BGStore? = nil) { self.store = store ?? BGStore.shared }
  deinit { if let shortcut { NSEvent.removeMonitor(shortcut) } }

  func togglePanel() { heroPanel.toggle() }
  private func show<V: View>(
    _ id: Int, _ name: String, _ rect: CGRect, _ pass: Bool, _ view: V, move: Bool = false
  ) {
    let settings = SettingsCenterBackend.shared
    let keys = [1:"sessionWidgetScale",2:"bgsMinionsListScale",4:"bgsSimulatorScale",5:"bgsActionCountScale",6:"bgsBannedTribeScale",8:"bgsOpponentBoardScale"]
    let rect = rect.zoomed(keys[id].map { settings.factor($0) } ?? 1,in:area)
    visible.insert(id)
    let p =
      windows[id]
      ?? OverlayPanel(
        contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
    if windows[id] == nil {
      p.isOpaque = false
      p.backgroundColor = .clear
      p.level = .floating
      p.animationBehavior = .none
      p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
      p.hasShadow = false
      p.hidesOnDeactivate = false
      let host = OverlayHost(rootView: view)
      host.sizingOptions = []
      p.contentView = host
      windows[id] = p
    } else if let host = p.contentView as? NSHostingView<V> {
      host.rootView = view
    }
    p.place("bg." + name, base: rect, in: area, pass: pass, freeMove: move)
    if id == 1 { p.alphaValue *= settings.factor("sessionWidgetOpacity") }
    if !p.isVisible { p.orderFrontRegardless() }
  }

  func update(_ rect: CGRect?, scene: String, library: ReferenceLibraryBackend, locked: Bool) {
    visible.removeAll()
    defer {
      for (id, p) in windows where !visible.contains(id) && p.isVisible { p.orderOut(nil) }
    }
    guard let rect else { ratingScanner.reset(); return }
    if reconnectPending && store.live == nil, let panel = windows[3] {
      // Keep the pending/failure message visible during a scene change.
      // It cannot trigger a second disconnect outside a live game.
      visible.insert(3)
      if !panel.isVisible { panel.orderFrontRegardless() }
    }
    guard scene == "BACON" || store.live != nil else { ratingScanner.reset(); return }
    let title: CGFloat =
      NSScreen.screens.contains { rect.contains($0.frame.insetBy(dx: 1, dy: 1)) } ? 0 : 28
    area = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - title)
    let h = area.height
    let w = area.width
    let frame = scene == "BACON" ? nil : store.live
    let prefs = UserDefaults.standard
    let settings = SettingsCenterBackend.shared
    func enabled(_ key: String) -> Bool { prefs.object(forKey: key) as? Bool ?? true }
    let stage = frame.map { $0.game.ended
      ? ($0.game.conceded == true && $0.game.placement == nil ? "lobby" : "result")
      : ($0.turn == 0 ? "pick" : "play") } ?? "lobby"
    ratingScanner.update(stage:stage,gameID:frame?.game.id,title:title,area:rect,store:store)
    guard store.overlays && settings.flag("bgsUseOverlay") else { return }
    let heroSettings = SettingsCenterBackend.shared
    if last != (frame?.game.id ?? "") || currentStage != stage {
      last = frame?.game.id ?? ""
      currentStage = stage
      closed = false
      resultClosed = false
      heroPanel.enter(gameID:last, picking:stage == "pick",
                      autoOpen:heroSettings.heroBinding("bgHeroSelectWindow").wrappedValue)
      previousHover = nil
      curveActive = false
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
      CGRect(x: area.minX + w * x, y: area.maxY - h * y - height, width: width, height: height)
    }
    let scale = min(1.65, max(0.64, min(h / 870, w / 1654)))
    if !closed && enabled("bgShowRecap") {
      let games = store.results.filter {
        $0.start.timeIntervalSince1970 >= prefs.double(forKey: "bgRecapStart")
      }
      let count = settings.flag("sessionWidgetShowMatches") ? min(5,games.count,Int(settings.amount("sessionWidgetNumberOfMatchesToShow",5))) : 0
      let height = (CGFloat(settings.flag("sessionWidgetShowGroup") ? 285 : 69) + CGFloat(count) * 33) * scale
      let origin: (CGFloat, CGFloat) =
        stage == "play" ? (0, 0.288) : stage == "result" ? (0.058, 0.295) : (0.74, 0.01)
      let r = box(origin.0, origin.1, 162 * scale, min(h * 0.65, height))
      show(
        1, stage + ".recap", r, locked,
        BGRecap(
          store: store,
          close: { [weak self] in
            self?.closed = true
            self?.windows[1]?.orderOut(nil)
          }
        ).environmentObject(library).hudWidth(162), move: true)
    }
    guard let frame else { return }
    let game = frame.game
    if game.ended {
      if !resultClosed && settings.flag("bgsShowEndGameNotif") {
        let r = box(0.846, 0.941, 242 * scale, 50 * scale)
        show(
          7, "result.prompt", r, locked,
          BGResultPrompt(
            game: game,
            open: { [weak self] in
              self?.store.focusGame = game.id
              self?.showResult(game, library: library)
            }, close: { [weak self] in self?.resultClosed = true }
          ).hudWidth(242))
      }
      return
    }
    if shortcut == nil {
      shortcut = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
        guard MainActor.assumeIsolated({ SettingsShortcut.matches(event,"bgShortcut") }) else {
          return
        }
        Task { @MainActor in
          guard let self, LiveOverlay.gameRect() != nil, self.store.live?.game.ended == false else {
            return
          }
          self.heroPanel.toggle()
        }
      }
    }
    if enabled("bgReconnect") {
      show(
        3, "reconnect", box(0.006, 0.009, max(92, 88 * scale), max(23, 24 * scale)), false,
        BGReconnectButton(action: reconnect, gameID: game.id))
    }
    if enabled("bgShowOdds"), settings.flag("bgsEnableSimulation"),
       !(frame.showingCombat && settings.flag("bgsShowSimResultsOnlyOnRecruit",false)),
       !(!frame.showingCombat && settings.flag("bgsHideSimResultsOnRecruit",false)) {
      let width = 312 * scale
      let r = CGRect(
        x: area.midX + 0.015 * w - width / 2, y: area.maxY - 0.009 * h - 44 * scale, width: width,
        height: 44 * scale)
      let valid = !game.rounds.isEmpty && !game.ended
      show(
        4, "odds", r, locked, BGOddsView(odds: valid ? store.odds : BGForecast()).hudWidth(312),
        move: true)
    }
    let tier = game.players.first { $0.id == game.me }?.tier ?? 1
    if enabled("bgShowPool") {
      let height = frame.turn == 0 ? 116 * scale : h * 0.78
      let r = box(
        frame.turn == 0 ? 0.901 : 0.857, frame.turn == 0 ? 0.02 : 0.05, 214 * scale, height)
      show(
        2, stage + ".pool", r, locked,
        BGPool(store: store, turn: frame.visibleTurn, races: game.tribes, currentTier: tier)
          .environmentObject(library).id(game.id).hudWidth(214))
    }
    if frame.turn == 0 { readTribes(game) }
    if frame.turn > 0 {
      if settings.flag("bgsActionCountEnabled") { show(
        5, "apm", box(0.038, 0.066, 142 * scale, 104 * scale), locked,
        BGAPMView(frame: frame).hudWidth(142), move: true) }
      if enabled("bgShowTribes") && !game.tribes.isEmpty {
        let single = settings.flag("bgsTribesOverlaySingleRow",false)
        let r = CGRect(
          x: area.midX + h * 0.317, y: area.maxY - h * 0.19 - 94 * scale, width: (single ? 230 : 146) * scale,
          height: (single ? 54 : 94) * scale)
        show(6, "tribes", r, true, BGTribeCluster(tribes: game.tribes,single:single).hudWidth(single ? 230 : 146))
      }
      let cursor = NSEvent.mouseLocation
      let x = (cursor.x - area.midX) / h
      let y = (area.maxY - cursor.y) / h
      if !OverlayPosition.shared.editing {
        previousHover = settings.flag("bgsEnableOpponentBoardMouseOver") ? BGHover.rank(x: x, y: y) : nil
        curveActive = !frame.showingCombat && BGHover.curve(x: x, y: y)
      }
      if let rank = previousHover, let target = game.players.first(where: { $0.rank == rank }) {
        let seen = game.rounds.contains { $0.rival == target.id }
        let width: CGFloat = seen ? 470 : 390
        let r = box(0.13, settings.flag("bgsOpponentOverlayAtTop") ? 0.012 : 0.83, width * scale, (seen ? 78 : 67) * scale)
        show(
          8, "opponent", r, true,
          BGOpponentStrip(game: game, player: target, turn: frame.turn)
            .environmentObject(library).hudWidth(width))
      }
      if curveActive && (1...6).contains(tier) {
        let guide = BGHeroCurveStore.shared.upgradeGuide(hero:game.hero,tier:tier)
        let r = CGRect(
          x: area.midX - h * 0.11, y: area.maxY - h * 0.11 - 226 * scale, width: 350 * scale,
          height: 226 * scale)
        show(
          9, "curve", r, true,
          BGCurveTooltip(
            name: guide.heroId == "*" ? "All heroes · Local" : library.bgName(game.hero),
            guide: guide, turn: frame.visibleTurn
          ).hudWidth(350))
      }
      if enabled("bgShowRatings") {
        for p in game.players where (1...8).contains(p.rank) {
          if let rating = p.rating ?? store.external.opponents?[p.hero] {
            let r = CGRect(
              x: area.midX - h * 0.618 - 36,
              y: area.maxY - h * (0.21 + CGFloat(p.rank - 1) * 0.089), width: 72, height: 18)
            show(
              20 + p.rank, "mmr.\(p.rank)", r, true,
              Text("\(rating) MMR").font(FSFont.ui(10))
                .foregroundStyle(BGInk.light).padding(2).background(BGInk.base))
          }
        }
      }
      if !frame.showingCombat && settings.flag("bgsEnableMinionAutoHighlight") {
        for (i, m) in frame.shop.enumerated() where store.pinned.contains(m.card) {
          let mid = area.midX + (CGFloat(i) - CGFloat(frame.shop.count - 1) / 2) * h * 0.123
          let r = CGRect(x: mid - 12, y: area.maxY - h * 0.30 - 12, width: 24, height: 24)
          show(
            40 + i, "pin.\(i)", r, true,
            Image(systemName: "bookmark.fill").foregroundStyle(BGInk.gold))
        }
      }
      let keys = frame.counters.keys.filter { key in
        if key.contains("BLOOD_GEM") { return settings.flag("playerBgsBloodGemCounter") }
        if key.contains("GOLD") { return settings.flag("playerBgsGoldDeltaCounter") }
        return true
      }.sorted()
      if !keys.isEmpty {
        let r = CGRect(
          x: area.midX - h * 0.40 - 80, y: area.minY + h * 0.32, width: 160,
          height: CGFloat(keys.count) * 21)
        show(
          10, "counters", r, true,
          VStack(spacing: 1) {
            ForEach(keys, id: \.self) { key in
              Text(
                key.replacingOccurrences(of: "_", with: " ") + "  "
                  + String(frame.counters[key] ?? 0)
              )
              .frame(height: 20).font(FSFont.ui(10)).lineLimit(1).minimumScaleFactor(0.6)
            }
          }.foregroundStyle(BGInk.light).background(BGInk.base.opacity(0.86)))
      }
    }
    if stage == "pick", !game.offers.isEmpty, heroPanel.mode != .expanded {
      let tiers = heroSettings.heroBinding("bgsShowHeroSelectionTiers").wrappedValue
      if tiers && heroPanel.mode == .minimized {
        let stats = game.duos ? [] : store.external.heroes ?? []
        let scale = BGHeroScale(stats)
        let history = store.complete.filter { $0.duos == game.duos }
        for (slot,id) in game.offers.prefix(4).enumerated() {
          let value = BGHeroRecommendation.resolve(id:id,stat:stats.first { $0.id == id },
            scale:scale,history:history,tribes:game.tribes)
          let r = BGOfferLayout.frame(in:area,slot:slot,count:min(4,game.offers.count),
                                      percent:heroSettings.heroScale)
          show(60+slot,"pick.offer.\(slot)",r,true,
               BGHeroRecommendationView(value:value).hudWidth(168))
        }
      }
      show(65,"pick.details",box(0.006,0.054,max(92,105*scale),max(23,24*scale)),locked,
           Button { [weak self] in self?.heroPanel.mode = .expanded } label: {
             Text("英雄详情  ⌥ " + SettingsShortcut.key("bgShortcut")).font(FSFont.ui(11,weight:.semibold))
               .foregroundStyle(BGInk.gold).frame(maxWidth:.infinity,maxHeight:.infinity)
               .background(BGInk.base.opacity(0.94)).contentShape(Rectangle())
           }.buttonStyle(.plain))
    }
    if heroPanel.mode == .expanded && !game.offers.isEmpty {
      let width = min(w,h * 1.55,min(w * 0.708, h * 1.35) * settings.factor("bgsHeroSelectionOverlayScale"))
      let r = CGRect(
        x: area.midX - width / 2, y: area.maxY - 0.083 * h - width * 0.583, width: width,
        height: width * 0.583)
      show(
        11, "heroes", r, locked,
        BGHeroSelectionWindow(
          store: store, game: game,
          minimize: { [weak self] in
            self?.heroPanel.mode = .minimized
            self?.windows[11]?.orderOut(nil)
          },
          close: { [weak self] in
            self?.heroPanel.mode = .dismissed
            self?.windows[11]?.orderOut(nil)
          }
        ).environmentObject(library).id(game.id).hudWidth(1180))
      if windows[11]?.moving == false { windows[11]?.orderFrontRegardless() }
    }
  }
  private var resultWindow: NSWindow?
  private func showResult(_ game: BGGame, library: ReferenceLibraryBackend) {
    let win =
      resultWindow
      ?? NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 940, height: 600),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = NSHostingView(
      rootView: BGMonitor(store: store).environmentObject(library).preferredColorScheme(.dark))
    win.title = "Firestone · Battlegrounds"
    win.center()
    resultWindow = win
    NSApp.activate(ignoringOtherApps: true)
    win.makeKeyAndOrderFront(nil)
  }
  private func readTribes(_ game: BGGame) {
    guard game.tribes.isEmpty, ocr == nil, Date().timeIntervalSince(lastOCR) > 2 else { return }
    lastOCR = Date()
    ocr = Task {
      defer { ocr = nil }
      let found = await Task.detached(priority: .utility) { () -> [String] in
        guard let cg = await DeckSelectOCR.captureWindow() else { return [] }
        return BGTribeVision.read(cg)
      }.value
      if found.count >= 5 { store.setLiveTribes(found, gameID: game.id) }
    }
  }
}
