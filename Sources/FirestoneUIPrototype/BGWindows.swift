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
      row("本回合操作数", String(hud?.actions ?? frame.actions))
      row("峰值 APM", bgNum(hud?.peakApm ?? frame.peakApm, 1))
      row("平均 APM", bgNum(hud?.avgApm ?? frame.avgApm, 1))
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
  private var poolLayout = BGPoolLayout()
  // Observable objects drive changes to the card data and preferences.
  // Replacing the hosting root is only needed when its value inputs change.
  private struct PoolInputs:Equatable {
    let game:String
    let browsing:Bool
    let turn:Int
    let races:[String]
    let tier:Int
    let library:ObjectIdentifier
  }
  private var poolInputs:PoolInputs?
  private var hoverTimer: Timer?
  private var previewKey: String?
  private var previewRect: CGRect?
  private func hidePreview() {
    previewKey = nil
    previewRect = nil
    visible.remove(86)
    if windows[86]?.isVisible == true { windows[86]?.orderOut(nil) }
  }

  // Hover has its own clock. Reading game logs can stall for several frames.
  private func watchPreview(_ library: ReferenceLibraryBackend) {
    if hoverTimer == nil {
      let timer = Timer(timeInterval:1.0/30, repeats:true) { [weak self, weak library] timer in
        MainActor.assumeIsolated {
          guard let self, let library else { timer.invalidate(); return }
          self.preview(at:NSEvent.mouseLocation,library:library)
        }
      }
      RunLoop.main.add(timer,forMode:.common)
      hoverTimer = timer
    }
    preview(at:NSEvent.mouseLocation,library:library)
  }

  func preview(at mouse:CGPoint, library:ReferenceLibraryBackend) {
    let settings = SettingsCenterBackend.shared
    guard settings.flag("overlayShowTooltipsOnHover"), hoverTimer != nil, let panel = windows[2], panel.isVisible, !panel.moving,
          !OverlayPosition.shared.editing,
          let id = poolLayout.card(at:mouse,in:panel.frame) else { hidePreview(); return }
    let golden = settings.flag("bgsMinionListShowGoldenCard",false)
    let detail = BGMinionDetailPair(id:id,library:library,showGolden:golden)
    let key = id + "|" + (detail.normalURL?.absoluteString ?? "") + "|" + (detail.goldenURL?.absoluteString ?? "")
    let tip = poolLayout.previewFrame(width:detail.width,anchor:panel.frame,mouse:mouse,area:area,
                                      zoom:settings.factor("globalWidgetScale"))
    if previewKey == key, let p = windows[86], p.isVisible {
      visible.insert(86)
      if previewRect != tip {
        p.place("",base:tip,in:area,pass:true)
        previewRect = tip
      }
      return
    }
    previewKey = key
    previewRect = tip
    show(86,"",tip,true,detail.id(key).hudWidth(detail.width))
    windows[86]?.orderFrontRegardless()
  }
  private var last = "", closed = false, resultClosed = false
  private var area = CGRect.zero
  private var heroPanel = BGHeroPanelState()
  private var currentStage = ""
  private var counterFolded = false
  private var menuUntil = Date.distantPast
  private var ocr: Task<Void, Never>?
  private var lastOCR = Date.distantPast
  private var shortcut: Any?
  private var liveKey:UInt16?
  private func poolScrollView(_ view:NSView) -> NSScrollView? {
    if let scroll = view as? NSScrollView { return scroll }
    for child in view.subviews { if let scroll = poolScrollView(child) { return scroll } }
    return nil
  }
  private func handleShortcut(_ event:NSEvent) {
    if event.type == .keyUp {
      if liveKey == event.keyCode { liveKey = nil }
      return
    }
    guard !visible.isEmpty, store.live?.game.ended == false,
          NSWorkspace.shared.frontmostApplication?.bundleURL?.lastPathComponent.lowercased() == "hearthstone.app" else { return }
    if event.type == .scrollWheel {
      guard let modifier = SettingsShortcut.poolModifier, event.modifierFlags.contains(modifier),
            let panel = windows[2], panel.isVisible, let view = panel.contentView,
            let scroll = poolScrollView(view), let doc = scroll.documentView else { return }
      let clip = scroll.contentView
      let delta = event.scrollingDeltaY == 0 ? event.scrollingDeltaX : event.scrollingDeltaY
      let target = clip.bounds.origin.y - delta * (event.hasPreciseScrollingDeltas ? 1 : 20)
      clip.scroll(to:CGPoint(x:0,y:max(0,min(target,doc.frame.height-clip.bounds.height))))
      scroll.reflectScrolledClipView(clip)
    } else if SettingsShortcut.matches(event,"bgShortcut") {
      heroPanel.toggle()
    } else if SettingsShortcut.matches(event,"liveShortcut") {
      liveKey = event.keyCode
    }
  }
  private var previousHover: Int?
  private var curveActive = false
  private let store: BGStore
  private let reconnect = BGReconnect.shared
  var reconnectPending: Bool { reconnect.busy }
  private let ratingScanner = BGRatingScanner()
  init(store: BGStore? = nil) { self.store = store ?? BGStore.shared }
  deinit { hoverTimer?.invalidate(); if let shortcut { NSEvent.removeMonitor(shortcut) } }

  func togglePanel() { heroPanel.toggle() }
  private func show<V: View>(
    _ id: Int, _ name: String, _ rect: CGRect, _ pass: Bool, _ view: V, move: Bool = false, avoiding: CGRect? = nil, updateRoot:Bool = true
  ) {
    let settings = SettingsCenterBackend.shared
    let keys = [1:"sessionWidgetScale",2:"bgsMinionsListScale",4:"bgsSimulatorScale",5:"bgsActionCountScale",6:"bgsBannedTribeScale",72:"bgsBannedTribeScale",8:"bgsOpponentBoardScale",87:"bgsAnomalyFullOverlayScale"]
    var scaled = rect.zoomed(keys[id].map { settings.factor($0) } ?? 1,in:area)
    if id == 2 { scaled.origin.y = rect.maxY - scaled.height }
    let rect = scaled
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
    } else if updateRoot, let host = p.contentView as? NSHostingView<V> {
      host.rootView = view
    }
    if id == 2 { p.acceptsTextEntry = settings.flag("bgsShowSingleTier",false) && !pass }
    p.place(name.isEmpty ? "" : "bg." + name, base: rect, in: area, pass: pass, freeMove: move,
            dragHeaderRatio: id == 2 ? BGPool.dragHeaderRatio : (id == 10 ? BGCounterWidget.dragHeaderRatio : 0),
            dragTrailingRatio: id == 10 ? BGCounterWidget.foldRatio : 0, avoiding:avoiding,
            preScaled:name.hasPrefix("pick.header.") || name.hasPrefix("pick.offer."),
            opacity:id == 1 ? settings.factor("sessionWidgetOpacity") : 1)
    if !p.isVisible { p.orderFrontRegardless() }
  }

  func update(_ rect: CGRect?, scene: String, library: ReferenceLibraryBackend, locked: Bool) {
    visible.removeAll()
    var watchingPool = false
    defer {
      if !watchingPool {
        hoverTimer?.invalidate()
        hoverTimer = nil
        hidePreview()
      }
      if !visible.contains(2) { poolLayout = BGPoolLayout(); poolInputs = nil }
      if visible.isEmpty || store.live?.game.ended != false { liveKey = nil }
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
    let title = GameWindowLayout.titleHeight(for:rect)
    area = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - title)
    let h = area.height
    let w = area.width
    let frame = scene == "BACON" ? nil : store.live
    let prefs = UserDefaults.standard
    let settings = SettingsCenterBackend.shared
    func enabled(_ key: String) -> Bool { prefs.object(forKey: key) as? Bool ?? true }
    let stage = frame.map { $0.game.ended ? "result"
      : ($0.turn == 0 ? "pick" : "play") } ?? "lobby"
    ratingScanner.update(stage:stage,gameID:frame?.game.id,title:title,area:rect,store:store)
    guard store.overlays && settings.flag("bgsUseOverlay") else { return }
    let heroSettings = SettingsCenterBackend.shared
    if last != (frame?.game.id ?? "") || currentStage != stage {
      last = frame?.game.id ?? ""
      currentStage = stage
      closed = false
      resultClosed = false
      menuUntil = .distantPast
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
        (min(0.058,max(0,(w/2-h*0.68-162*scale)/w)),0.294)
      let r = box(origin.0, origin.1, 162 * scale, min(h * 0.65, height))
      show(
        1, "play.recap", r, locked,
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
    if enabled("bgShowOdds"), settings.flag("bgsEnableSimulation"),
       let odds = store.overlayOdds(for:frame,
         onlyRecruit:settings.flag("bgsShowSimResultsOnlyOnRecruit",false),
         hideRecruit:settings.flag("bgsHideSimResultsOnRecruit",false)) {
      let incomplete = game.duos && (game.rounds.last?.friendlyReserve == nil || game.rounds.last?.enemyReserve == nil)
      let width = 312 * scale
      let r = CGRect(
        x: area.midX + 0.015 * w - width / 2, y: area.maxY - 0.009 * h - 44 * scale, width: width,
        height: 44 * scale)
      show(
        4, "odds", r, locked, BGOddsView(odds: odds, partialTeam: incomplete).hudWidth(312),
        move: true)
      if !locked, !OverlayPosition.shared.editing, settings.flag("overlayShowTooltipsOnHover"),
         let anchor = windows[4]?.frame, anchor.contains(NSEvent.mouseLocation) {
        let summary = BGOddsView(odds:odds)
        let tip = CGRect(x:anchor.midX-width/2,y:anchor.minY-88*scale,width:width,height:86*scale)
        show(70,"odds.detail",tip,true,
          VStack(spacing:4) {
            Text(odds.count == 0 ? "等待双方阵容" : "\(odds.engine) · \(odds.count) 次有效推演").foregroundStyle(BGInk.gold)
            Text("对手死亡 " + summary.enemyLethal + "     我方死亡 " + summary.ownLethal)
            Text("胜 / 平 / 负    \(odds.wins) / \(odds.ties) / \(odds.losses)")
            Text("伤害为胜负各自的均值和范围，死亡概率按全部推演计算。").font(FSFont.ui(9))
          }.font(FSFont.ui(11)).foregroundStyle(BGInk.light).frame(width:312,height:86)
            .background(BGInk.base.opacity(0.96)).hudWidth(312))
      }
    }
    if game.ended {
      if stage == "result", game.hasResult, settings.flag("bgsForceShowPostMatchStats2",false), autoShownID != game.id {
        autoShownID = game.id
        store.focusGame = game.id
        showResult(game,library:library)
      }
      if !resultClosed && settings.flag("bgsShowEndGameNotif",false) {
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
    if scene == "GAMEPLAY", settings.flag("bgsShowAnomalyFullOverlay",false), !frame.anomalies.isEmpty {
      let count = CGFloat(frame.anomalies.count)
      let zoom = min(scale,w*0.46/(224*count))
      let r = CGRect(x:area.midX+h*2/3,y:area.maxY-h/4-288*zoom,width:224*count*zoom,height:288*zoom)
      show(87,"anomalies",r,locked || settings.flag("lockWidgetPositions",false),
        HStack(spacing:0) {
          ForEach(frame.anomalies,id:\.self) { id in
            Group {
              if let url = BGTavernCard.imageURL((library.bgOfficial[id] ?? BGTavernCard.bundled[id])?.normal) {
                BGOfficialFace(url:url)
              } else {
                HearthstoneCardRender(cardID:id).id(id)
              }
            }.frame(width:224,height:288)
          }
        }.hudWidth(224*count),move:true)
    }
    if shortcut == nil {
      shortcut = NSEvent.addGlobalMonitorForEvents(matching:[.keyDown,.keyUp,.scrollWheel]) { [weak self] event in
        MainActor.assumeIsolated { self?.handleShortcut(event) }
      }
    }
    if liveKey != nil {
      let width = min(w*0.55,540*scale)
      let height = width*0.47
      show(66,"live.stats",CGRect(x:area.midX-width/2,y:area.midY-height/2,width:width,height:height),true,
        VStack(spacing:6) {
          Text("实时信息 · 第 " + String(frame.visibleTurn) + " 回合").foregroundStyle(BGInk.gold)
          BGSeries(values:game.rounds.map { Double($0.strength) },label:"战力").frame(height:120)
          BGLineup(units:frame.board)
        }.padding(12).frame(width:540,height:254).background(BGInk.base.opacity(0.96))
          .environmentObject(library).hudWidth(540))
    }
    reconnect.observe(frame,enabled:enabled("bgReconnect") && !OverlayPosition.shared.editing && scene == "GAMEPLAY")
    if enabled("bgReconnect") {
      show(
        3, "reconnect", box(0.006, 0.009, max(92, 88 * scale), max(23, 24 * scale)), false,
        BGReconnectButton(action: reconnect, gameID: game.id))
      if let anchor = windows[3]?.frame, !OverlayPosition.shared.editing {
        let cursor = NSEvent.mouseLocation
        if anchor.contains(cursor) || (windows[71]?.isVisible == true && windows[71]?.frame.contains(cursor) == true) {
          menuUntil = Date().addingTimeInterval(0.38)
        }
        if Date() < menuUntil {
          let height = 52*scale
          let r = CGRect(x:anchor.minX,y:anchor.minY-height+1,width:173*scale,height:height)
          show(71,"reconnect.options",r,false,BGReconnectOptions().hudWidth(173))
          windows[71]?.orderFrontRegardless()
        }
      }
    }
    let tier = game.players.first { $0.id == game.me }?.tier ?? 1
    // Anchor siblings to the game, never to another widget's dragged frame.
    let px = min(w-BGPool.designWidth*scale, max(w*0.73,w*0.5+h*0.44))
    let defaultPoolLeft = area.minX + px
    if enabled("bgShowPool") {
      let compact = frame.turn == 0
      let hovering = windows[2]?.frame.contains(NSEvent.mouseLocation) == true
      let compactHeight: CGFloat = settings.flag("bgsShowSingleTier",false) ? 124 : 100
      let height = compact && !hovering && windows[2]?.isKeyWindow != true
        ? (compactHeight + BGPool.headerHeight) * scale : h*0.78
      let r = box(px/w, compact ? 0.109 : 0.11, BGPool.designWidth * scale, height)
      let inputs = PoolInputs(game:game.id,browsing:hovering || windows[2]?.isKeyWindow == true,
                              turn:frame.visibleTurn,races:game.tribes,tier:tier,library:ObjectIdentifier(library))
      show(
        2, stage + ".pool", r, locked,
        BGPool(store: store, browsing:inputs.browsing, turn:inputs.turn, races:inputs.races, currentTier:inputs.tier,
               layoutChanged:{ [weak self] in self?.poolLayout = $0 })
          .environmentObject(library).id(game.id).hudWidth(BGPool.designWidth),updateRoot:inputs != poolInputs)
      poolInputs = inputs
      if !locked && settings.flag("bgsEnableMinionListMouseOver") {
        watchingPool = true
        watchPreview(library)
        if !OverlayPosition.shared.editing, windows[2]?.moving != true {
          BGCardFaces.shared.warm(poolLayout,catalog:library.bgOfficial,
                                  golden:settings.flag("bgsMinionListShowGoldenCard",false))
        }
      }
    }
    if frame.turn == 0 { readTribes(game) }
    if enabled("bgShowTribes") && !game.tribes.isEmpty {
      let single = settings.flag("bgsTribesOverlaySingleRow",false)
      let width = (single ? 230 : 146)*scale
      let height = (single ? 54 : 94)*scale
      let x = min(area.midX+h*0.317,defaultPoolLeft-width-5)
      let r = CGRect(x:x,y:area.maxY-h*(frame.turn == 0 ? 0.214 : 0.31)-height/2,width:width,height:height)
      let avoidPool = stage == "pick" && visible.contains(2) && !OverlayPosition.shared.editing &&
        OverlayPosition.shared.snapshot["bg.tribes"] == nil && windows[2]?.moving != true
      show(6,"tribes",r,locked || settings.flag("lockWidgetPositions",false),
           BGTribeCluster(tribes:game.tribes,single:single).hudWidth(single ? 230 : 146),
           move:true,avoiding:avoidPool ? windows[2]?.frame : nil)
    }
    if settings.flag("bgsShowBannedTribesOverlay",false), !BGBannedTribes.missing(game.tribes).isEmpty {
      let column = settings.flag("bgsBannedTribesShowVertically",false)
      let tribes = BGBannedTribes.missing(game.tribes)
      let length = CGFloat(tribes.count)*31+6
      let width = column ? 36 : length
      let height = column ? length : 36
      show(72,"banned",box(column ? 0.80 : 0.695,0.42,width*scale,height*scale),true,
           BGBannedTribes(tribes:tribes,column:column,colors:settings.flag("bgsUseBannedTribeColors",false)).hudWidth(width))
    }
    if frame.turn > 0 {
      if settings.flag("bgsShowOverlayButton",false), !game.offers.isEmpty, heroPanel.mode != .expanded {
        show(67,"play.details",box(0.006,0.056,105*scale,24*scale),locked,
          Button { [weak self] in self?.heroPanel.toggle() } label: {
            Text("战棋窗口").foregroundStyle(BGInk.gold).frame(maxWidth:.infinity,maxHeight:.infinity)
              .background(BGInk.base).contentShape(Rectangle())
          }.buttonStyle(.plain).hudWidth(105))
      }
      if settings.flag("bgsShowLastOpponentIconInOverlay",false),
         let rival = game.rounds.last(where:{ $0.id < frame.visibleTurn })?.rival,
         let rank = game.players.first(where: { $0.id == rival })?.rank, (1...8).contains(rank) {
        let r = CGRect(x:area.midX-h*0.55,y:area.maxY-h*(0.185+CGFloat(rank-1)*0.09)-12*scale,width:24*scale,height:24*scale)
        show(68,"previous.rival",r,true,
          Image(systemName:"arrowtriangle.left.fill").foregroundStyle(BGInk.gold).shadow(color:.black,radius:2))
      }
      if settings.flag("bgsActionCountEnabled") { show(
        5, "apm", box(0.038, 0.066, 142 * scale, 104 * scale), locked,
        BGAPMView(frame: frame).hudWidth(142), move: true) }
      let cursor = NSEvent.mouseLocation
      let x = (cursor.x - area.midX) / h
      let y = (area.maxY - cursor.y) / h
      if !OverlayPosition.shared.editing {
        previousHover = settings.flag("bgsEnableOpponentBoardMouseOver") ? BGHover.rank(x: x, y: y) : nil
        curveActive = !frame.showingCombat && BGHover.curve(x: x, y: y)
      }
      if previousHover == nil, !frame.showingCombat, settings.flag("bgsShowNextOpponentRecapSeparately",false),
         frame.opponent > 0, let next = game.players.first(where:{ $0.id == frame.opponent && $0.id != game.me }) {
        let width:CGFloat = game.rounds.contains(where:{ $0.rival == next.id }) ? 470 : 390
        show(69,"next.rival",box(0.13,0.012,width*scale,78*scale),true,
             BGOpponentStrip(game:game,player:next,turn:frame.turn).environmentObject(library).hudWidth(width))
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
            name: guide.heroId == "*" ? "全部英雄 · 本机" : library.bgName(game.hero),
            guide: guide, turn: frame.visibleTurn
          ).hudWidth(350))
      }
      if enabled("bgShowRatings") {
        for p in game.players where (1...8).contains(p.rank) {
          if let rating = p.rating ?? (settings.flag("bgsUseLeaderboardDataInOverlay",true) ? store.external.opponents?[p.hero] : nil) {
            let r = CGRect(
              x: area.midX - h * 0.618 - 36,
              y: area.maxY - h * (0.21 + CGFloat(p.rank - 1) * 0.089), width: 72, height: 18)
            show(
              20 + p.rank, "mmr.\(p.rank)", r, true,
              HStack(spacing:2) { BGCrown(duos:game.duos,width:16); Text("\(rating)").monospacedDigit() }.font(FSFont.ui(10))
                .foregroundStyle(BGInk.light).padding(2).background(BGInk.base))
          }
        }
      }
      if !frame.showingCombat {
        var filters = settings.flag("bgsShowTribesHighlight",false) ? store.shopHighlights : Set<String>()
        if settings.flag("bgsEnableTribeAutoHighlight",false), let tribe = BGShopHighlights.autoTribe(game.hero) {
          filters.insert(tribe)
        }
        for (i, m) in frame.shop.enumerated() {
          let pinned = settings.flag("bgsEnableMinionAutoHighlight") && store.pinned.contains(m.card)
          guard pinned || (!filters.isEmpty && library.minions.contains { $0.id == m.card && BGShopHighlights.matches($0,filters:filters) }) else { continue }
          let mid = area.midX + (CGFloat(i) - CGFloat(frame.shop.count - 1) / 2) * h * 0.123
          let r = CGRect(x: mid - 12, y: area.maxY - h * 0.30 - 12, width: 24, height: 24)
          show(
            40 + i, "pin.\(i)", r, true,
            Image(systemName: "bookmark.fill").foregroundStyle(BGInk.gold))
        }
      }
      let values = frame.showingCombat
        ? frame.game.rounds.last(where: { $0.id == frame.visibleTurn })?.hud?.counters ?? frame.counters
        : frame.counters
      let counters = BGCounterItem.rows(values,settings:settings)
      if !counters.isEmpty {
        let width = 139*scale
        let height = CGFloat(counterFolded ? 24 : 26+min(5,counters.count)*27)*scale
        let r = CGRect(x:defaultPoolLeft-width-5,y:area.maxY-0.084*h-height,width:width,height:height)
        show(10,"counters",r,locked,
          BGCounterWidget(rows:counters,folded:counterFolded) { [weak self] in self?.counterFolded.toggle() }
            .hudWidth(139))
      }
    }
    if stage == "pick", !game.offers.isEmpty, heroPanel.mode != .expanded {
      let tiers = heroSettings.heroBinding("bgsShowHeroSelectionTiers").wrappedValue
      if heroPanel.mode == .minimized {
        let stats = store.selectionStats(duo:game.duos)
        let grading = BGHeroScale(stats)
        let preferred = store.usingFallback(duo:game.duos) ? BGHeroRecommendation.best(game.offers,stats:stats,duo:game.duos) : nil
        let history = store.complete.filter { $0.duos == game.duos }
        for (slot,id) in game.offers.prefix(4).enumerated() {
          var value = BGHeroRecommendation.resolve(id:id,stat:stats.first { $0.id == id },
            scale:grading,history:history,tribes:game.tribes,dataSource:store.recommendationSource(duo:game.duos))
          value.preferred = id == preferred
          let r = BGOfferLayout.frame(in:area,slot:slot,count:min(4,game.offers.count),
                                      percent:heroSettings.heroScale,zoom:settings.factor("globalWidgetScale"))
          if heroSettings.flag("bgsShowHeroSelectionAchievements") {
            show(60+slot,"pick.offer.\(slot)",r,true,
                 BGHeroMedals(places:value.places,duo:game.duos).hudWidth(110))
          }
          if tiers {
            let header = BGOfferLayout.header(in:area,slot:slot,count:min(4,game.offers.count),percent:heroSettings.heroScale,zoom:settings.factor("globalWidgetScale"))
            show(80+slot,"pick.header.\(slot)",header,locked,
              BGHeroRecommendationView(value:value) { [weak self] in self?.heroPanel.mode = .expanded }.hudWidth(168))
            if !locked, !OverlayPosition.shared.editing, let anchor = windows[80+slot]?.frame,
                anchor.contains(NSEvent.mouseLocation), settings.flag("overlayShowTooltipsOnHover") {
              let dist = stats.first { $0.id == id }?.distribution ?? (value.dataSource == nil ? (1...8).map { rank in Double(value.places.filter { $0 == rank }.count) } : [])
              let tip = CGRect(x:anchor.midX-132*scale,y:anchor.minY-206*scale,width:265*scale,height:206*scale)
              show(85,"pick.hover",tip,true,BGHeroHover(name:library.bgName(id),value:value,distribution:dist).hudWidth(265))
            }
          }
        }
      }
      if !tiers || heroPanel.mode == .dismissed { show(65,"pick.details",box(0.006,0.054,max(92,105*scale),max(23,24*scale)),locked,
           Button { [weak self] in self?.heroPanel.mode = .expanded } label: {
             Text("英雄详情  " + SettingsShortcut.display("bgShortcut")).font(FSFont.ui(11,weight:.semibold))
               .foregroundStyle(BGInk.gold).frame(maxWidth:.infinity,maxHeight:.infinity)
               .background(BGInk.base.opacity(0.94)).contentShape(Rectangle())
           }.buttonStyle(.plain)) }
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
  private var autoShownID:String?
  private var resultWindow: NSWindow?
  private func showResult(_ game: BGGame, library: ReferenceLibraryBackend) {
    let win =
      resultWindow
      ?? NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 994, height: 620),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = NSHostingView(
      rootView: BGPostMatch(report:BGMatchReport(game),samples:store.complete,onClose:{ [weak win] in win?.close() })
        .environmentObject(library).preferredColorScheme(.dark))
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
