import AppKit
import SwiftUI
import Vision

struct BGPool: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var tier = 1
  @State private var tribe = ""
  @State private var mode = 0   // 0 Cards, 1 Mechanics, 2 Comps
  @State private var expanded = ""
  var turn: Int
  var races: [String]
  private var mechanics: [(String, Int)] {
    var counts: [String: Int] = [:]
    for m in lib.minions where m.isBaconPool {
      for k in (m.mechanics ?? []) { counts[k, default: 0] += 1 }
    }
    return counts.sorted { a,b in a.value == b.value ? a.key < b.key : a.value > b.value }.map { ($0.key, $0.value) }
  }
  private var groups: [String: [RefMinion]] {
    Dictionary(
      grouping: lib.minions.filter { m in
        let names = (m.races ?? []).map(BGStore.tribe)
        return m.isBaconPool && (tier == 0 || m.tier == tier)
          && (tribe.isEmpty || names.contains(tribe))
          && (races.isEmpty || names.isEmpty || names.contains("All")
            || !Set(names).isDisjoint(with: races))
      }, by: { ($0.races ?? []).map(BGStore.tribe).first ?? "No tribe" })
  }
  var body: some View {
    VStack(spacing: 4) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Turn \(turn)").bold()
        HStack(spacing: 2) {
          ForEach(0..<3, id: \.self) { i in
            Button(["Cards", "Mechanics", "Comps"][i]) { mode = i }
              .font(FSFont.ui(11, weight: mode == i ? .semibold : .regular))
              .padding(.horizontal, 6).padding(.vertical, 3)
              .background(mode == i ? FS.accent.opacity(0.28) : Color.black.opacity(0.2),
                          in: RoundedRectangle(cornerRadius: 3))
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(6).background(FS.surface)
      if mode == 0 {
        HStack(spacing: 0) {
          ForEach(1...6, id: \.self) { i in
            Button {
              tier = tier == i ? 0 : i
            } label: {
              ZStack {
                Image(systemName: "star.fill").foregroundStyle(
                  i == tier ? FS.accent : FS.accentDeep
                ).font(.system(size: 23))
                Text(String(i)).foregroundStyle(FS.rail).bold()
              }
            }.frame(maxWidth: .infinity)
          }
        }
        let display = races.isEmpty ? BGStore.tribes : races
        LazyVGrid(
          columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 5), spacing: 3
        ) {
          ForEach(display, id: \.self) { race in
            Button {
              tribe = tribe == race ? "" : race
            } label: {
              BGTribeBadge(tribe: race, size: 25).opacity(tribe.isEmpty || tribe == race ? 1 : 0.4)
            }
          }
        }
      }
      ScrollView {
        LazyVStack(spacing: 1) {
          if mode == 1 {
            ForEach(mechanics, id: \.0) { key, count in
              HStack {
                Text(key.replacingOccurrences(of: "_", with: " ").capitalized)
                Spacer(minLength: 1)
                Text(String(count)).foregroundStyle(FS.tabInactive)
              }.padding(.horizontal, 5).frame(height: 22)
            }
          } else if mode == 2 {
            ForEach(store.external.comps ?? []) { entry in
              Button {
                expanded = expanded == entry.id ? "" : entry.id
              } label: {
                HStack {
                  Text(entry.name ?? entry.id)
                  Spacer()
                  Image(systemName: "chevron.down")
                }.padding(6).background(FS.surface)
              }
              if expanded == entry.id {
                Text(entry.strategy ?? "").padding(4)
                ForEach(entry.cards ?? [], id: \.self) { row($0) }
              }
            }
            if store.external.comps?.isEmpty != false {
              Text("Last warbands").foregroundStyle(FS.accent)
              ForEach(store.complete.prefix(6)) { g in
                DisclosureGroup(lib.bgName(g.hero) + " #" + String(g.placement ?? 0)) {
                  ForEach(g.last) { u in row(u.card) }
                }
              }
            }
          } else {
            let grouped = groups
            ForEach(grouped.keys.sorted(), id: \.self) { name in
              Text(name).frame(maxWidth: .infinity).padding(3).background(FS.surfaceRaised)
              ForEach(grouped[name] ?? []) { m in row(m.id) }
            }
          }
        }
      }
      .scrollIndicators(.hidden)
      Button("↻ Reset") {
        tier = 1
        tribe = ""
        store.pinned = []
      }.foregroundStyle(FS.tabInactive)
    }.background(FS.rail.opacity(0.82)).foregroundStyle(FS.textBright).font(FSFont.ui(11))
      .buttonStyle(.plain)
  }
  func row(_ id: String) -> some View {
    Button {
      if !store.pinned.insert(id).inserted { store.pinned.remove(id) }
    } label: {
      HStack {
        Text(lib.bgName(id)).lineLimit(1).padding(.leading, 5)
        Spacer(minLength: 1)
        if store.pinned.contains(id) { Image(systemName: "pin.fill").foregroundStyle(FS.accent) }
        CardArtView(cardID: id, height: 24).frame(width: 50)
      }.background(Color.black.opacity(0.65))
    }.help(refPlainText(lib.minions.first { $0.id == id }?.text))
  }
}

struct BGTimeline: View {
  let game: BGGame
  var body: some View {
    let rounds = Array(game.rounds.suffix(14))
    VStack(spacing: 2) {
      ForEach(rounds) { r in
        let rival = r.players.first { $0.id == r.rival }?.hero
          ?? game.players.first { $0.id == r.rival }?.hero ?? ""
        ZStack(alignment: .topLeading) {
          BGPortrait(hero: rival, width: 38, hp: 0)
          Text(String(r.id))
            .font(FSFont.ui(11, weight: .bold)).monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(Color(hex: 0x6A5A32), in: Capsule())
            .offset(x: -4, y: -5)
        }.frame(width: 44, height: 46, alignment: .center)
      }
    }
  }
}


struct BGAPMView: View {
  var actions: Int
  var peak: Double
  var avg: Double
  var body: some View {
    VStack(spacing: 2) {
      HStack { Text("ACTIONS THIS TURN").foregroundStyle(FS.accent); Spacer(); Text(String(actions)) }
      HStack { Text("PEAK APM").foregroundStyle(FS.accent); Spacer(); Text(String(format: "%.1f", peak)) }
      HStack { Text("AVERAGE APM").foregroundStyle(FS.accent); Spacer(); Text(String(format: "%.1f", avg)) }
    }
    .font(FSFont.ui(9, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright)
    .padding(.horizontal, 8).padding(.vertical, 6)
    .frame(width: 180)
    .background(LinearGradient(colors: [FS.accentDeep.opacity(0.92), FS.surface.opacity(0.92)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 3))
    .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.3), lineWidth: 1))
  }
}

struct BGHeroSelectionWindow: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var game: BGGame
  @State private var ratingOnly = false
  @State private var tribesOnly = false
  @ObservedObject private var strategyStore = BGStrategyStore.shared
  @ObservedObject private var curveStore = BGHeroCurveStore.shared

  private var stats: [BGImport.Stat] { store.external.heroes ?? [] }
  private func stat(_ id: String) -> BGImport.Stat? { stats.first { $0.id == id } }
  private var totalGames: Int { stats.reduce(0) { $0 + ($1.games ?? 0) } }
  private func localPlaces(_ id: String) -> [Int] {
    store.complete.filter { $0.hero == id }.compactMap(\.placement)
  }
  private func distribution(_ id: String) -> [Double] {
    if let d = stat(id)?.distribution, d.count == 8 { return d }
    let places = localPlaces(id)
    if places.isEmpty { return [Double](repeating: 0, count: 8) }
    return (1...8).map { rank in 100.0 * Double(places.filter { $0 == rank }.count) / Double(places.count) }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Text("Firestone").font(FSFont.ui(13, weight: .bold)).foregroundStyle(FS.accent)
        ForEach(["Hero selection", "Opponent", "Live stats", "Battles"], id: \.self) { label in
          Text(label).font(FSFont.ui(11, weight: label == "Hero selection" ? .semibold : .regular))
            .foregroundStyle(label == "Hero selection" ? FS.textBright : FS.tabInactive)
        }
        Spacer()
        Text("Show/Hide  Alt + B").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
        Image(systemName: "gearshape").font(.system(size: 11)).foregroundStyle(FS.tabInactive)
      }.padding(.horizontal, 12).frame(height: 27).background(FS.rail.opacity(0.85))
      Divider().opacity(0.4)
      HStack(spacing: 10) {
        Text("Hero selection").font(FSFont.ui(14, weight: .semibold))
        Spacer()
        filterChip("Rating filter", ratingOnly) { ratingOnly.toggle() }
        filterChip("Tribes filter", tribesOnly) { tribesOnly.toggle() }
        Text("Heroes tier list (\(totalGames) matches)").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
      }.padding(.horizontal, 12).padding(.top, 5).padding(.bottom, 2)
      GeometryReader { geo in
        HStack(alignment: .top, spacing: 8) {
          HStack(alignment: .top, spacing: 5) {
            ForEach(game.offers, id: \.self) { id in
              heroCard(id).frame(maxWidth: .infinity, alignment: .top)
            }
          }.frame(maxWidth: .infinity)
          Divider().opacity(0.35)
          ScrollView(.vertical, showsIndicators: false) { tierList }
            .frame(width: min(270, geo.size.width * 0.24))
        }.padding(.horizontal, 8).padding(.bottom, 6)
      }
    }
    .background(LinearGradient(colors: [FS.rail.opacity(0.98), FS.surface.opacity(0.98), FS.background.opacity(0.98)], startPoint: .top, endPoint: .bottom))
    .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.accent.opacity(0.40), lineWidth: 1))
    .clipShape(RoundedRectangle(cornerRadius: 8))
    .font(FSFont.ui(11)).foregroundStyle(FS.textBright)
  }

  private func filterChip(_ label: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 3) {
        Text(on ? "◉" : "○").foregroundStyle(on ? FS.accent : FS.textDim)
        Text(label)
      }.font(FSFont.ui(10)).foregroundStyle(FS.text)
    }.buttonStyle(.plain)
  }

  private func heroCard(_ id: String) -> some View {
    let s = stat(id)
    let places = localPlaces(id)
    let avg = s?.average ?? bgAvg(places)
    let dist = distribution(id)
    let peak = max(dist.max() ?? 1, 1)
    let pick = s?.pickRate
    let games = s?.games ?? places.count
    let achievements = s?.achievements ?? []
    let strategy = strategyStore.tips[id] ?? refPlainText(s?.strategy).trimmingCharacters(in: .whitespacesAndNewlines)
    return VStack(spacing: 3) {
      Text(lib.bgName(id)).font(FSFont.ui(12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
      BGPortrait(hero: id, width: 74, hp: 30).frame(height: 86)
      Text("Finishes").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
      HStack(alignment: .bottom, spacing: 2) {
        ForEach(0..<8, id: \.self) { i in
          VStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 1).fill(FS.accent.opacity(0.9))
              .frame(width: 15, height: max(2, CGFloat(dist[i]) / CGFloat(peak) * 44))
            Text(String(i + 1)).font(FSFont.ui(7)).foregroundStyle(FS.tabInactive)
          }
        }
      }
      Text("Average position: \(avg.map { bgNum($0) } ?? "–")  ↓")
      Text("Pick rate: \(pick.map { String(format: "%.1f%%", $0) } ?? "–")")
      Text("Matches played \(games)")
      if !achievements.isEmpty { Text(achievements.joined(separator: "  ")).font(FSFont.ui(9)).foregroundStyle(FS.accent) }
      Spacer(minLength: 2)
      Divider().opacity(0.3)
      Text("Strategies").font(FSFont.ui(10, weight: .semibold))
      Text(strategy.isEmpty ? "Click to see recommended strategies" : strategy)
        .font(FSFont.ui(8)).lineLimit(4).foregroundStyle(FS.text.opacity(0.9))
      curveBlock(id)
    }.padding(6)
     .background(FS.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
     .overlay(RoundedRectangle(cornerRadius: 6).stroke(FS.accent.opacity(0.22), lineWidth: 1))
  }

  @ViewBuilder private func curveBlock(_ id: String) -> some View {
    if let g = curveStore.guide(for: id) {
      VStack(alignment: .leading, spacing: 1) {
        HStack {
          Text("Recommended curves").font(FSFont.ui(9)).foregroundStyle(FS.accent)
          Spacer(minLength: 0)
          Text("Tier \(g.fromTier ?? 3) → \(g.toTier ?? 4)").font(FSFont.ui(8)).foregroundStyle(FS.textDim)
        }
        if let b = g.best {
          Text("Best  T2 \(turn(b,0)) · T3 \(turn(b,1)) · T4 \(turn(b,2))" + (b.vsAverage.map { String(format: "  %+.2f", $0) } ?? "")).font(FSFont.ui(8))
        }
        if let m = g.mostPlayed, m != g.best {
          Text("Popular T2 \(turn(m,0)) · T3 \(turn(m,1)) · T4 \(turn(m,2))" + (m.playedPercent.map { String(format: "  %.0f%%", $0) } ?? "")).font(FSFont.ui(8)).foregroundStyle(FS.text.opacity(0.8))
        }
        if let reaches = g.reaches, !reaches.isEmpty {
          let rows = reaches.compactMap { k, v in Int(k).map { ($0, v) } }.sorted { $0.0 < $1.0 }
          Text("T4: " + rows.map { "\($0.0) \(Int($0.1.rounded()))%" }.joined(separator: " · "))
            .font(FSFont.ui(7)).foregroundStyle(FS.textDim).lineLimit(2)
        }
        Text(g.source == "local-derived" ? "自动：本地对局 \(g.notes ?? "")" : "来源：\(g.source ?? "local")")
          .font(FSFont.ui(7)).foregroundStyle(FS.textDim)
      }
    } else {
      Text("Recommended curves").font(FSFont.ui(9)).foregroundStyle(FS.accent)
    }
  }
  private func turn(_ line: BGHeroCurveLine, _ index: Int) -> String {
    index < line.turns.count ? String(line.turns[index]) : "–"
  }

  private var tierList: some View {
    let rows = lib.heroes.map { ($0, stat($0.id)) }
      .filter { $0.1?.average != nil }
      .sorted { ($0.1?.average ?? 99) < ($1.1?.average ?? 99) }
    let cols = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)
    return LazyVGrid(columns: cols, spacing: 3) {
      ForEach(rows, id: \.0.id) { row in
        VStack(spacing: 1) {
          Text(lib.bgName(row.0.id)).font(FSFont.ui(8, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
          Text(String(format: "%.2f", row.1?.average ?? 0)).font(FSFont.ui(7)).foregroundStyle(FS.textDim)
        }.frame(maxWidth: .infinity).padding(.vertical, 3).padding(.horizontal, 1)
         .background(FS.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 3))
      }
    }
  }
}

struct BGHeadsUp: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var frame: BGFrame
  var hover: Int?
  var showOdds: Bool
  var turnStarted: Date? = nil
  @AppStorage("bgShowRatings") var ratings = true
  @AppStorage("bgShowTribes") var races = true
  @AppStorage("bgHeroSelectWindow") var heroSelectWindow = true
  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let h = geo.size.height
      let cx = w / 2
      let game = frame.game
      if frame.turn == 0 {
        ForEach(Array(game.offers.enumerated()), id: \.offset) { idx, id in
          let sample = store.complete.filter { $0.hero == id }.compactMap(\.placement)
          let achievements = store.external.heroes?.first { $0.id == id }?.achievements ?? []
          VStack(spacing: 2) {
            Text(lib.bgName(id)).bold()
            Text("Top 4  " + bgRate(sample, 4) + "  ·  " + bgNum(bgAvg(sample)))
            if !achievements.isEmpty {
              Text(achievements.joined(separator: "  ")).foregroundStyle(FS.accent)
            }
          }.padding(5).background(FS.rail.opacity(0.92), in: RoundedRectangle(cornerRadius: 5))
            .position(
              x: cx + (CGFloat(idx) - CGFloat(game.offers.count - 1) / 2) * h * 0.322, y: h * 0.77)
        }
        if heroSelectWindow {
          BGHeroSelectionWindow(store: store, game: game)
            .frame(width: min(w - 20, h * 1.5), height: h * 0.84)
            .position(x: cx, y: h * 0.47)
        }
      } else {
        if showOdds && store.odds.count > 0 {
          BGOddsView(odds: store.odds).position(x: cx, y: h * 0.048)
        }
        if !game.rounds.isEmpty {
          BGTimeline(game: game).position(x: h * 0.155, y: h * 0.64)
        }
        if frame.turn > 0 && !frame.combat {
          BGAPMView(actions: frame.actions, peak: frame.peakApm, avg: frame.avgApm)
            .position(x: h * 0.20, y: h * 0.135)
        }
        if !frame.combat && frame.turn > 0, let turnStarted {
          TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = max(0, 60 - Int(ctx.date.timeIntervalSince(turnStarted)))
            Text("\(left)秒")
              .font(FSFont.ui(19, weight: .bold)).monospacedDigit()
              .foregroundStyle(.white)
              .padding(.horizontal, 7).padding(.vertical, 1)
              .background(FS.rail.opacity(0.70), in: RoundedRectangle(cornerRadius: 4))
          }.position(x: cx + h * 0.43, y: h * 0.48)
        }
        if races && !game.tribes.isEmpty {
          HStack(spacing: 2) {
            ForEach(game.tribes, id: \.self) { BGTribeBadge(tribe: $0, size: h * 0.038) }
          }.position(x: cx + h * 0.365, y: h * 0.112)
        }
        if ratings {
          ForEach(game.players) { p in
            if let rating = p.rating ?? store.external.opponents?[p.hero], (1...8).contains(p.rank)
            {
              Text(String(rating) + " MMR").font(FSFont.ui(10)).padding(2).background(
                FS.rail.opacity(0.87)
              )
              .position(x: cx - h * 0.618, y: h * (0.21 + CGFloat(p.rank - 1) * 0.089))
            }
          }
        }
        if let hover, let p = game.players.first(where: { $0.rank == hover }) {
          let seen = game.rounds.last(where: { $0.rival == p.id })
          HStack(spacing: 15) {
            BGPortrait(hero: p.hero, width: 44, hp: p.health)
            VStack(alignment: .leading) {
              Text(lib.bgName(p.hero)).foregroundStyle(FS.accent)
              if let r = seen {
                Text("Board as seen \(frame.turn-r.id) turns ago")
                BGLineup(units: r.theirs, size: 35)
              } else {
                Text("You have not fought this player yet")
              }
            }
            Divider()
            Text("★ \(p.tier)  ·  Triples \(p.triples)")
            Text(p.quest ?? "No quest rewards")
          }.padding(8).frame(height: 92).background(FS.surface.opacity(0.95)).border(
            FS.accent.opacity(0.4)
          )
          .position(x: cx, y: h * 0.17)
        }
        if !frame.combat && !frame.shop.isEmpty {
          ForEach(Array(frame.shop.enumerated()), id: \.element.id) { i, m in
            if store.pinned.contains(m.card) {
              Image(systemName: "bookmark.fill").font(.system(size: 24)).foregroundStyle(
                FS.tabInactive
              )
              .position(
                x: cx + (CGFloat(i) - CGFloat(frame.shop.count - 1) / 2) * h * 0.123, y: h * 0.30)
            }
          }
        }
        VStack {
          ForEach(frame.counters.keys.sorted(), id: \.self) { key in
            Text(
              key.replacingOccurrences(of: "_", with: " ") + "  " + String(frame.counters[key] ?? 0)
            )
            .padding(5).background(FS.surfaceRaised)
          }
        }.position(x: cx - h * 0.40, y: h * 0.65)
      }
    }.font(FSFont.ui(12)).foregroundStyle(FS.textBright)
  }
}

@MainActor final class BGOverlay {
  private var windows = [Int: NSPanel]()
  private var last = "", closed = false
  private var hover: Int?
  private var lastFrame: BGFrame?
  private var lastArea = CGRect.zero
  private var lastOdds = false
  private var turnClockKey = ""
  private var turnClockStart: Date?
  private var ocr: Task<Void, Never>?
  private var lastOCR = Date.distantPast
  private let store = BGStore.shared
  private func show<V: View>(_ id: Int, _ rect: CGRect, _ pass: Bool, _ view: V) {
    let p =
      windows[id]
      ?? NSPanel(
        contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
    if windows[id] == nil {
      if id == 1 { p.isMovableByWindowBackground = true }
      p.isOpaque = false
      p.backgroundColor = .clear
      p.level = .floating
      p.animationBehavior = .none
      p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
      p.hasShadow = false
      p.hidesOnDeactivate = false
      let host = NSHostingView(rootView: view)
      host.sizingOptions = []
      p.contentView = host
      windows[id] = p
    } else if let host = p.contentView as? NSHostingView<V> {
      host.rootView = view
    }
    p.ignoresMouseEvents = pass
    if p.frame != rect { p.setFrame(rect, display: true) }
    if !p.isVisible { p.orderFrontRegardless() }
  }
  func update(_ rect: CGRect?, scene: String, library: ReferenceLibraryBackend, locked: Bool) {
    guard let rect, store.overlays, scene == "BACON" || store.live != nil else {
      windows.values.filter(\.isVisible).forEach { $0.orderOut(nil) }
      lastFrame = nil
      lastArea = .zero
      return
    }
    let title: CGFloat = NSScreen.screens.contains(where: { rect.contains($0.frame) }) ? 0 : 28
    let area = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - title)
    let h = area.height
    let frame = scene == "BACON" ? nil : store.live
    let clockKey = frame.map { "\($0.game.id)|\($0.turn)|\($0.combat)" } ?? ""
    if clockKey != turnClockKey { turnClockKey = clockKey; turnClockStart = Date() }
    let prefs = UserDefaults.standard
    func enabled(_ key: String) -> Bool { prefs.object(forKey: key) as? Bool ?? true }
    if last != (frame?.game.id ?? "") {
      last = frame?.game.id ?? ""
      closed = false
    }
    let width = min(178, max(128, (area.width - h * 1.33) / 2 - 8))
    if !closed && enabled("bgShowRecap") {
      let defaultRecap = CGRect(
        x: area.minX + 5, y: area.maxY - min(h - 10, 500) - 5, width: width,
        height: min(h - 10, 500))
      // Keep the user's dragged position instead of snapping back to the top-left.
      let recapRect = windows[1]?.isVisible == true ? windows[1]!.frame : defaultRecap
      show(
        1,
        recapRect, locked,
        BGRecap(
          store: store,
          close: { [weak self] in
            self?.closed = true
            self?.windows[1]?.orderOut(nil)
          }
        )
        .environmentObject(library).frame(maxHeight: .infinity, alignment: .top))
    } else {
      windows[1]?.orderOut(nil)
    }
    guard let frame, !frame.game.ended else {
      windows[0]?.orderOut(nil)
      windows[2]?.orderOut(nil)
      return
    }
    if frame.turn == 0 && frame.game.tribes.isEmpty && ocr == nil
      && Date().timeIntervalSince(lastOCR) > 2
    {
      lastOCR = Date()
      let key = frame.game.id
      ocr = Task {
        defer { ocr = nil }
        let found = await Task.detached(priority: .utility) { () -> [String] in
          guard let cg = await DeckSelectOCR.captureWindow() else { return [] }
          return BGTribeVision.read(cg)
        }.value
        if found.count >= 5, var current = store.live?.game, current.id == key {
          current.tribes = found
          store.record(current)
        }
      }
    }
    if enabled("bgShowPool") && frame.turn > 0 {
      show(
        2,
        CGRect(x: area.maxX - width - 6, y: area.minY + h * 0.10, width: width, height: h * 0.80),
        locked,
        BGPool(store: store, turn: frame.turn, races: frame.game.tribes).environmentObject(library))
    } else {
      windows[2]?.orderOut(nil)
    }
    let cursor = NSEvent.mouseLocation
    let x = (cursor.x - area.midX) / h
    let y = (area.maxY - cursor.y) / h
    let rank =
      (-0.69 ... -0.55).contains(x) && (0.14...0.86).contains(y) ? Int((y - 0.14) / 0.09) + 1 : nil
    let odds =
      enabled("bgShowOdds") && (frame.combat || Date().timeIntervalSince(store.combatAt) < 18)
    if frame != lastFrame || rank != hover || area != lastArea || odds != lastOdds
      || windows[0]?.isVisible != true
    {
      lastFrame = frame
      hover = rank
      lastArea = area
      lastOdds = odds
      show(
        0, area, true,
        BGHeadsUp(store: store, frame: frame, hover: rank, showOdds: odds,
                  turnStarted: turnClockStart).environmentObject(
          library))
    }
  }
}
enum BGTribeVision {
  static func read(_ image: CGImage) -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    request.usesLanguageCorrection = false
    request.regionOfInterest = CGRect(x: 0.20, y: 0.69, width: 0.60, height: 0.24)
    try? VNImageRequestHandler(cgImage: image).perform([request])
    let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined()
      .lowercased()
    let names = ["野兽", "恶魔", "龙", "元素", "机械", "鱼人", "纳迦", "海盗", "野猪人", "亡灵", "畸变怪"]
    return zip(names, BGStore.tribes).compactMap {
      text.contains($0) || text.contains($1.lowercased()) ? $1 : nil
    }
  }
}
