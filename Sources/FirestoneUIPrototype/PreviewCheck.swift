#if DEBUG
  import SwiftUI
  import AppKit

  @MainActor enum PreviewCheck {
    static func run(_ path: String) async throws {
      let lib = ReferenceLibraryBackend()
      await lib.loadIfNeeded()
      let root = URL(fileURLWithPath: path)
      func save<V: View>(_ view: V, _ file: String, _ w: CGFloat, _ h: CGFloat) async throws {
        let r = CGRect(x: -12000, y: -12000, width: w, height: h)
        let window = NSPanel(
          contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
          defer: false)
        let host = NSHostingView(rootView: view.environmentObject(lib).preferredColorScheme(.dark))
        host.sizingOptions = []
        window.contentView = host
        window.backgroundColor = .clear
        window.isOpaque = false
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(nanoseconds: 400_000_000)
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(
          to: root.appendingPathComponent(file + ".png"))
      }
      if CommandLine.arguments.contains("--arena-ai-only") {
        try await save(AIWorkspace(mode:.arena,initial:ArenaAI.demo()), "arena-ai", 1190, 760)
        return
      }
      try await save(VStack(alignment:.leading,spacing:0) {
        BGManualDisconnectButton(title:"单击重新连接",disabled:false,action:{})
          .frame(width:92,height:23)
        BGReconnectOptions().frame(width:173,height:52)
      }, "manual-button",173,75)
      try await save(VStack(spacing: 4) {
        ForEach(["Standard","Wild"],id: \.self) { mode in
          HStack(spacing: 10) {
            ForEach(["Bronze 10","Silver 2","Gold 7","Platinum 3","Diamond 5","Diamond 1","Legend 3251"],id: \.self) { rank in
              LadderMedal(rank:rank,mode:mode)
            }
          }
        }
      }.padding(6).background(Color(hex:0x281829)), "ladder", 366, 100)
      try await save(HStack(spacing: 7) {
        BGRatingMedal(score:3000,duos:false)
        BGRatingMedal(score:12056,duos:true)
        ForEach(1...7,id: \.self) { BGTierShield(tier:$0,size:26) }
        BGShopPrice(price:1,size:26)
        BGShopPrice(price:2,size:26)
      }.background(Color(hex:0x281829)), "crowns", 410, 45)
      try await save(HStack(spacing: 3) {
        ArenaEmblem(underground:false)
        ArenaEmblem(underground:true)
        ForEach(0...12,id: \.self) { ArenaWinsMedal(wins:$0) }
      }.background(Color(hex:0x281829)), "keys", 524, 44)
      let model = LiveOverlay()
      model.configureExample(lib)
      try await save(OpeningGuide(model: model, lobby: true), "guide", 240, 718)
      model.state.scene = "GAMEPLAY"
      model.state.match.phase = .mulligan
      try await save(OpeningGuide(model: model, lobby: false), "guide2", 240, 530)
      let store = BGStore.shared
      let offers = Array((store.external.heroes ?? []).prefix(4).map(\.id))
      var g = BGGame(id: "preview", start: Date(), mode: "GT_BATTLEGROUNDS", offers: offers)
      g.tribes = ["Mechs", "Elementals", "Murlocs", "Undead", "Quilboar"]
      try await save(BGHeroSelectionWindow(store: store, game: g, minimize: {}, close: {}), "heroes", 1180, 688)
      try await save(
        BGPool(store: store, turn: 4, races: g.tribes, currentTier: 3), "pool", 214, 680)
      try await save(BGHeroRecommendationView(value:.resolve(id:"a",stat:nil,scale:BGHeroScale([]),history:[],tribes:[]),restore:{}),"header",168,36)
      try await save(BGHeroMedals(places:[2],duo:false),"medals",110,28)
      try await save(BGCounterWidget(rows:BGCounterItem.rows(["NUM_TRIPLES":1,"TAVERN_CASTS":3],settings:SettingsCenterBackend.shared),folded:false,toggle:{}),"counters",103,80)
      try await save(BGRecap(store: store, close: {}), "recap", 162, 350)
      try await save(ArenaRecap(book: DraftBook(), catalog: [:], close: {}), "arena", 194, 368)
      let guide = BGHeroCurveGuide(
        heroId: "fixture", fromTier: 3, toTier: 4,
        best: .init(turns: [2, 3, 4], vsAverage: -0.23, playedPercent: 6),
        mostPlayed: .init(turns: [2, 4, 5], vsAverage: -0.02, playedPercent: 40),
        reaches: ["4": 3, "5": 37, "6": 50, "7": 9, "8": 1])
      try await save(
        BGCurveTooltip(name: "Ambassador Faelin", guide: guide, turn: 5), "curve", 350, 226)
      var odds = BGForecast(
        wins: 12300, losses: 0, ties: 37699, dealt: 49200, dealtMin: 4, dealtMax: 4)
      odds.engine = "Firestone"
      try await save(BGOddsView(odds: odds), "odds", 312, 44)
    }
  }
#endif
