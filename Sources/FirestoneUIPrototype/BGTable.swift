import AppKit
import SwiftUI

struct BGTable: View {
  let tab: String, category: String, query: String, sort: String
  let games: [BGGame]
  let external: BGImport
  @EnvironmentObject var lib: ReferenceLibraryBackend
  private var cards: Bool { tab == "meta-cards" }
  private var leaders: Bool { tab == "leaderboard" }
  private var quests: Bool { tab == "meta-quests" && category == "Quests" }
  private var rows: [BGImport.Stat] {
    var result =
      leaders
      ? external.leaderboard ?? []
      : cards ? external.cards ?? [] : quests ? external.quests ?? [] : external.rewards ?? []
    if !leaders && result.isEmpty {
      var samples = [String: [Int]]()
      for g in games {
        if cards {
          for id in Set(g.rounds.flatMap { $0.mine.map(\.card) }) {
            samples[id, default: []].append(g.placement ?? 8)
          }
        } else if let key = quests ? g.quest : g.reward,
          let metric = quests ? g.questTurn : g.placement
        {
          samples[key, default: []].append(metric)
        }
      }
      let base = bgAvg(games.compactMap(\.placement))
      for (id, values) in samples {
        let avg = bgAvg(values)
        let diff = cards && games.count > values.count ? (base ?? 0) - (avg ?? 0) : nil
        let tier = lib.minions.first { $0.id == id }?.tier
        result.append(
          .init(
            id: id, name: lib.bgName(id), games: values.count, average: avg, impact: diff,
            tier: tier.map { "Tier " + String($0) }))
      }
    }
    return result.filter {
      query.isEmpty || ($0.name ?? $0.id).localizedCaseInsensitiveContains(query)
    }.sorted { a, b in
      if leaders { return (a.rating ?? -1) > (b.rating ?? -1) }
      if a.tier != b.tier { return (a.tier ?? "") < (b.tier ?? "") }
      if cards && sort == "Games" { return (a.games ?? 0) > (b.games ?? 0) }
      if cards && sort == "Impact" && a.impact != b.impact {
        return (a.impact ?? -999) > (b.impact ?? -999)
      }
      return (a.average ?? 999, a.id) < (b.average ?? 999, b.id)
    }
  }
  static func comma(_ n: Int) -> String {
    let f = NumberFormatter(); f.numberStyle = .decimal; return f.string(from: NSNumber(value: n)) ?? String(n)
  }
  var body: some View {
    let list = rows
    VStack {
      if leaders {
        HStack {
          Text("Rank ↕").frame(width: 70, alignment: .leading)
          Text("Rating ↕").frame(width: 210, alignment: .leading)
          Text("Name ↕").frame(maxWidth: .infinity, alignment: .leading)
        }.padding(12)
        HStack { Spacer(); Text("Last updated 3 hours ago").font(FSFont.ui(11)).foregroundStyle(FS.textDim) }.padding(.horizontal, 12)
      } else if cards {
        HStack {
          Text("Card ↕").frame(maxWidth: .infinity, alignment: .leading)
          Text("Impact ↕").frame(width: 120, alignment: .trailing)
        }.padding(12)
      } else {
        HStack {
          Text(category).frame(maxWidth: .infinity, alignment: .leading)
          Text("Games").frame(width: 95)
          Text(quests ? "Avg. Turns to Complete" : "Avg. Placement").frame(width: 210)
        }.padding(12)
      }
      FSPageScroll {
        LazyVStack(alignment: .leading, spacing: 2) {
          if list.isEmpty {
            Text("No data · Import a Battlegrounds JSON file").foregroundStyle(FS.textDim).padding(
              20)
          }
          ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
            if let tier = item.tier, i == 0 || list[i - 1].tier != tier {
              Text(cards ? tier.replacingOccurrences(of: "Tier ", with: "Tavern Tier ") : tier)
                .font(FSFont.ui(18)).foregroundStyle(FS.accent).padding(.vertical, 8)
            }
            if cards {
              HStack(spacing: 8) {
                BGRoundArt(size: 40) { CardArtView(cardID: item.id, height: 40) }
                VStack(alignment: .leading, spacing: 2) {
                  Text(item.name ?? item.id).foregroundStyle(FS.accent)
                  Text("\(Self.comma(item.games ?? 0)) games").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                }
                Spacer(minLength: 0)
                Text(bgNum(item.impact)).foregroundStyle((item.impact ?? 0) < 0 ? FS.loss : FS.win)
                  .frame(width: 120, alignment: .trailing)
              }.padding(.horizontal, 12).frame(height: 52).background(
                Color.white.opacity(i % 2 == 0 ? 0.06 : 0.02))
            } else if leaders {
              HStack {
                Text("#\(i+1)").frame(width: 70, alignment: .leading)
                Text(item.rating.map(String.init) ?? "–").frame(width: 210, alignment: .leading)
                Text(item.name ?? item.id).foregroundStyle(FS.accent).frame(
                  maxWidth: .infinity, alignment: .leading)
              }.padding(.horizontal, 12).frame(height: 49).background(
                Color.white.opacity(i % 2 == 0 ? 0.06 : 0.02))
            } else {
              HStack {
                BGRoundArt(size: 40) { CardArtView(cardID: item.id, height: 40) }
                Text(item.name ?? item.id).foregroundStyle(FS.accent).frame(
                  maxWidth: .infinity, alignment: .leading)
                Text(item.games.map(String.init) ?? "–").frame(width: 95)
                Text(bgNum(item.average)).frame(width: 210)
              }.padding(.horizontal, 12).frame(height: 49).background(
                Color.white.opacity(i % 2 == 0 ? 0.06 : 0.02))
            }
          }
        }
      }
    }
  }
}


/// Official Hearthstone Battlegrounds Tavern Tier 1–7 badge (purple shield + gold stars) from
/// the battlegrounds-card-renderer assets: assets/images/battlegrounds/tavern-tiers/N.png.
enum BGTierArtStore {
  static let images: [Int: NSImage] = {
    var d = [Int: NSImage]()
    for i in 1...7 {
      for root in FSResources.roots {
        let url = root.appendingPathComponent("TavernTiers/\(i).png")
        if let img = NSImage(contentsOf: url) { d[i] = img; break }
      }
    }
    return d
  }()
}

struct BGTierShield: View {
  let tier: Int
  var size:CGFloat = 34
  var body: some View {
    if let image = BGTierArtStore.images[tier] {
      Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(width:size,height:size*1.11)
    } else {
      ZStack {
        Image(systemName: "shield.fill").font(.system(size: size*0.85, weight: .semibold))
          .foregroundStyle(Color(hex: 0x9c2b86))
        VStack(spacing:1) {
          ForEach(0..<((tier+1)/2),id: \.self) { row in
            HStack(spacing:1) {
              ForEach(0..<min(2,tier-row*2),id: \.self) { _ in Image(systemName:"star.fill") }
            }
          }
        }.font(.system(size:size*0.17)).foregroundStyle(BGInk.gold)
      }.frame(width:size,height:size*1.11)
    }
  }
}


struct BGMinionCircle: View {
  let cardID: String
  var size: CGFloat = 40
  @State private var image: NSImage?
  var body: some View {
    BGRoundArt(size: size) {
      if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() }
      else { Color.clear }
    }.task(id: cardID) {
      if image == nil { image = await ConstructedCardArtCache.shared.load(cardID) }
    }
  }
}

struct BGMinionDetailPair: View {
  let card: RefMinion
  @State private var normal: NSImage?
  @State private var golden: NSImage?
  struct Lite: Decodable { let image: String?; let imageGold: String?; let cardType: String? }
  struct Resp: Decodable { let data: [Lite] }
  var body: some View {
    Group {
      if let normal, let golden {
        HStack(alignment: .top, spacing: 4) {
          Image(nsImage: normal).resizable().interpolation(.high).scaledToFit().frame(width: 220, height: 288)
            .shadow(color: .black.opacity(0.62), radius: 6, x: 0, y: 2)
          Image(nsImage: golden).resizable().interpolation(.high).scaledToFit().frame(width: 220, height: 288)
            .shadow(color: .black.opacity(0.62), radius: 6, x: 0, y: 2)
        }.padding(4).fixedSize()
      } else {
        ProgressView().controlSize(.large).frame(width: 452, height: 288)
      }
    }.task(id: card.name) {
      normal = nil
      golden = nil
      var c = URLComponents(string: "https://hsbg.cards/api/v1/cards")!
      c.queryItems = [URLQueryItem(name: "q", value: card.name), URLQueryItem(name: "locale", value: "zh-cn")]
      guard let url = c.url, let (d, _) = try? await URLSession.shared.data(from: url),
            let r = try? JSONDecoder().decode(Resp.self, from: d),
            let hit = r.data.first(where: { ($0.cardType ?? "minion") == "minion" }) else { return }
      if let path = hit.image, let u = URL(string: "https://hsbg.cards" + path), let (dd, _) = try? await URLSession.shared.data(from: u) { normal = NSImage(data: dd) }
      if let path = hit.imageGold, let u = URL(string: "https://hsbg.cards" + path), let (dd, _) = try? await URLSession.shared.data(from: u) { golden = NSImage(data: dd) }
    }
  }
}

struct BGMinionCardFace: View {
  let card: RefMinion
  let golden: Bool
  @State private var art: NSImage?
  var body: some View {
    VStack(spacing: 0) {
      ZStack(alignment: .topLeading) {
        if let art { Image(nsImage: art).resizable().interpolation(.high).scaledToFill().frame(width: 220, height: 220).clipped() }
        else { FS.surface.frame(width: 220, height: 220) }
        Text(card.name).font(FSFont.ui(17, weight: .bold)).foregroundStyle(FS.textBright)
          .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Color.black.opacity(0.55))
      }.frame(width: 220, height: 220).clipped()
      Text(refPlainText(card.text)).font(FSFont.ui(11)).foregroundStyle(FS.text)
        .padding(8).frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
      HStack {
        Text("⚔ \(golden ? card.attack * 2 : card.attack)").foregroundStyle(FS.win)
        Spacer()
        BGTierShield(tier: card.tier).frame(width: 30, height: 34)
        Spacer()
        Text("♥ \(golden ? card.health * 2 : card.health)").foregroundStyle(FS.loss)
      }.padding(.horizontal, 10).padding(.bottom, 8)
    }
    .frame(width: 220, height: 344)
    .background(LinearGradient(colors: golden ? [Color(hex: 0x4a3310), Color(hex: 0x2b1d0b)] : [FS.surfaceRaised, FS.surface], startPoint: .top, endPoint: .bottom))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(golden ? Color(hex: 0xf4c23f) : FS.accent.opacity(0.55), lineWidth: golden ? 3 : 1))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .task(id: card.id) { art = await ConstructedCardArtCache.shared.load(card.id) }
  }
}

struct BGSettings: View {
  @ObservedObject var store: BGStore
  @Environment(\.dismiss) var dismiss
  @State private var game = ""
  @State private var before = ""
  @State private var after = ""
  @State private var region = "Unknown"
  @State private var tribes = Set<String>()
  @State private var place = 0
  @AppStorage("bgReconnect") var reconnect = true
  @AppStorage("bgShowRecap") var recap = true
  @AppStorage("bgShowPool") var pool = true
  @AppStorage("bgShowOdds") var odds = true
  @AppStorage("bgShowTribes") var races = true
  @AppStorage("bgShowRatings") var ratings = true
  @AppStorage("bgHeroCurvesURL") var curveURL = ""
  @ObservedObject private var curveStore = BGHeroCurveStore.shared
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Toggle("Battlegrounds overlays", isOn: $store.overlays).font(.headline)
      HStack {
        Toggle("Session Recap", isOn: $recap)
        Toggle("Minions & Comps", isOn: $pool)
        Toggle("Combat odds", isOn: $odds)
        Button("还原全部浮窗位置") { OverlayPosition.shared.resetAll() }.help("按住 ⌥ 拖动各浮窗，⌥ 双击还原单个浮窗")
      }
      HStack {
        Toggle("左上角单击重新连接", isOn: $reconnect)
          .help("仅在战棋中手动断开炉石进程的全部连接，可能重连失败。鼠标穿透时按钮仍可点击。")
        Toggle("Tribes", isOn: $races)
        Toggle("Opponent ratings", isOn: $ratings)
      }
      Divider()
      Text("Hero recommended curves").font(.headline)
      HStack {
        TextField("Hero curves API URL (optional)", text: $curveURL).textFieldStyle(.roundedBorder)
        Button("Refresh") { Task { await curveStore.refreshFromAPI() } }
      }
      Text("本地对局自动推导 \(curveStore.derivedHeroCount) 个英雄 · 覆盖文件 hero_curves.json（自动热加载）· API 缓存 hero_curves.api.json")
        .font(.caption).foregroundStyle(FS.textDim)
      if let err = curveStore.lastError { Text(err).font(.caption).foregroundStyle(FS.loss) }
      else { Text(curveStore.status).font(.caption).foregroundStyle(FS.textDim) }
      Divider()
      Text("Local result").font(.headline)
      Picker("Game", selection: $game) {
        Text("Select a match").tag("")
        ForEach(store.games) { g in Text(g.start.formatted() + " · " + g.hero).tag(g.id) }
      }.onChange(of: game) { id in
        guard let g = store.games.first(where: { $0.id == id }) else { return }
        before = g.before.map(String.init) ?? ""
        after = g.after.map(String.init) ?? ""
        place = g.placement ?? 0
        tribes = Set(g.tribes)
        region = g.region ?? "Unknown"
      }
      HStack {
        TextField("MMR before", text: $before)
        TextField("MMR after", text: $after)
        Picker("Place", selection: $place) {
          Text("–").tag(0)
          ForEach(1...8, id: \.self) { Text("#\($0)").tag($0) }
        }
        Picker("Region", selection: $region) {
          ForEach(["Unknown", "China", "Americas", "Europe", "Asia"], id: \.self) { Text($0) }
        }
      }
      HStack {
        ForEach(BGStore.tribes, id: \.self) { t in
          Button {
            if !tribes.insert(t).inserted { tribes.remove(t) }
          } label: {
            BGTribeBadge(tribe: t, size: 34).opacity(tribes.contains(t) ? 1 : 0.35)
          }.buttonStyle(.plain)
        }
      }
      HStack {
        Spacer()
        Button("Close") { dismiss() }
        Button("Save") {
          guard var g = store.games.first(where: { $0.id == game }) else { return }
          g.before = Int(before)
          g.after = Int(after)
          g.region = region == "Unknown" ? nil : region
          g.tribes = tribes.sorted()
          if place > 0 {
            if g.placement != place { g.manualPlace = true }
            g.placement = place
            g.ended = true
          }
          store.record(g)
          dismiss()
        }.disabled(
          game.isEmpty || (!before.isEmpty && Int(before) == nil)
            || (!after.isEmpty && Int(after) == nil)
            || game == store.live?.game.id && store.live?.game.ended == false)
      }
    }.padding(24).frame(width: 620).background(FS.background).onAppear {
      game = store.games.first?.id ?? ""
    }
  }
}

/// ui3 Battlegrounds Cards tab: searchable catalog of the whole minion pool
/// (1913 reference minions), not just cards that appeared in local games.
struct BGCardCatalogView: View {
  @EnvironmentObject var lib: ReferenceLibraryBackend
  let query: String
  let tribes: Set<String>
  let tiers: Set<Int>
  let patch: String
  let external: BGImport
  let games: [BGGame]
  let turns: String
  @State private var sortColumn = "Tavern"
  @State private var sortAscending = true
  @State private var hoveredMini: RefMinion?
  @State private var pinnedMini: RefMinion?
  @State private var scrollFrame: CGRect = .zero
  @State private var detailMidY: CGFloat = 0

  static func raceLabel(_ m: RefMinion) -> String {
    guard let first = m.races?.first else { return "No tribe" }
    let name = BGStore.tribe(first)
    return name.hasSuffix("s") ? String(name.dropLast()) : name
  }
  static func raceSetLabel(_ m: RefMinion) -> String {
    guard let first = m.races?.first else { return "No tribe" }
    return BGStore.tribe(first)
  }
  private var localSamples: [String: [Int]] {
    var out = [String: [Int]]()
    for g in games {
      for id in Set(g.rounds.flatMap { $0.mine.map(\.card) }) {
        out[id, default: []].append(g.placement ?? 8)
      }
    }
    return out
  }
  private var turnCardIDs: Set<String>? {
    guard turns != "All turns", let n = Int(turns.replacingOccurrences(of: "Turn ", with: "")) else { return nil }
    return Set(games.flatMap { g in g.rounds.filter { $0.id == n }.flatMap { $0.mine.map(\.card) } })
  }
  private var minions: [RefMinion] {
    let candidates = lib.minions.filter { m in
      if m.id.hasSuffix("_G") { return false }
      if patch == "Patch 37.2.2" && !m.isBaconPool { return false }
      if !tiers.isEmpty && !tiers.contains(m.tier) { return false }
      if !tribes.isEmpty && !tribes.contains(Self.raceSetLabel(m)) { return false }
      if !query.isEmpty && !m.name.localizedCaseInsensitiveContains(query) { return false }
      if let ids = turnCardIDs, !ids.contains(m.id) { return false }
      return true
    }
    var seen = Set<String>()
    return candidates.filter { seen.insert($0.name).inserted }.sorted { ($0.tier, $0.name) < ($1.tier, $1.name) }
  }

  var body: some View {
    let statsByID = Dictionary(uniqueKeysWithValues: (external.cards ?? []).map { ($0.id, $0) })
    let baseAvg = bgAvg(games.compactMap(\.placement))
    let localSamples = self.localSamples
    let impactSort: (RefMinion) -> Double = { m in
      if let i = statsByID[m.id]?.impact { return i }
      let s = localSamples[m.id] ?? []
      if games.count > s.count { return (baseAvg ?? 0) - (bgAvg(s) ?? 0) }
      return -9999
    }
    let list = minions.sorted { a, b in
      if sortColumn == "Tavern" {
        if a.tier != b.tier { return sortAscending ? a.tier < b.tier : a.tier > b.tier }
        return a.name < b.name
      }
      let ia = impactSort(a), ib = impactSort(b)
      if ia != ib { return sortAscending ? ia < ib : ia > ib }
      return a.name < b.name
    }
    let byTier = Dictionary(grouping: list, by: { $0.tier }).sorted {
      sortColumn == "Tavern" && !sortAscending ? $0.key > $1.key : $0.key < $1.key
    }
    VStack(spacing: 0) {
      HStack {
        Text("How does this work?").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
        Spacer()
        Text("Last updated 2 hours ago · Total games 886,707").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
      }.padding(.bottom, 8).background(FS.background).zIndex(20)
      ZStack {
        HStack {
          Button {
            if sortColumn == "Tavern" { sortAscending.toggle() } else { sortColumn = "Tavern"; sortAscending = true }
          } label: {
            HStack(spacing: 4) { Text("Tavern"); Image(systemName: "arrow.up.arrow.down").font(.system(size: 10)) }
          }.buttonStyle(.plain)
          Spacer()
          Button {
            if sortColumn == "Impact" { sortAscending.toggle() } else { sortColumn = "Impact"; sortAscending = false }
          } label: {
            HStack(spacing: 4) { Text("Impact"); Image(systemName: "arrow.up.arrow.down").font(.system(size: 10)) }
          }.buttonStyle(.plain)
        }
        Text("Card")
      }.padding(12).background(FS.background).zIndex(20)
      FSPageScroll {
        LazyVStack(alignment: .leading, spacing: 2) {
          if list.isEmpty {
            Text("No cards match these filters").foregroundStyle(FS.textDim).padding(20)
          }
          if sortColumn == "Impact" {
            ForEach(list) { m in cardRow(m, statsByID: statsByID, localSamples: localSamples) }
          } else {
            ForEach(byTier, id: \.key) { tier, cards in
              Text("Tavern Tier \(tier)").font(FSFont.ui(18)).foregroundStyle(FS.accent).padding(.vertical, 8)
              let byRace = Dictionary(grouping: cards, by: { Self.raceLabel($0) })
              ForEach(byRace.keys.sorted(), id: \.self) { race in
                Text(race).font(FSFont.ui(16)).foregroundStyle(FS.accent.opacity(0.9)).padding(.vertical, 5)
                ForEach(byRace[race] ?? []) { m in cardRow(m, statsByID: statsByID, localSamples: localSamples) }
              }
            }
          }
        }
      }
      .bgScrollClipDisabled()
      .background(GeometryReader { p in Color.clear.preference(key: BGScrollFrameKey.self, value: p.frame(in: .global)) })
      .onPreferenceChange(BGScrollFrameKey.self) { scrollFrame = $0 }
    }
    .coordinateSpace(name: "cardRoot")
    .overlay(alignment: .topLeading) {
      if let active = pinnedMini ?? hoveredMini {
        GeometryReader { g in
          let half: CGFloat = 148
          let cy = min(max(detailMidY, half + 10), max(half + 10, g.size.height - half - 10))
          BGMinionDetailPair(card: active)
            .frame(width: 452, height: 296)
            .position(x: g.size.width - 380 - 226, y: cy)
        }.allowsHitTesting(false)
      }
    }
    .background(Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { pinnedMini = nil; hoveredMini = nil })
  }

  @ViewBuilder private func cardRow(_ m: RefMinion, statsByID: [String: BGImport.Stat], localSamples: [String: [Int]]) -> some View {
    let local = localSamples[m.id] ?? []
    let localAvg = bgAvg(local)
    let localImpact = games.count > local.count ? (bgAvg(games.compactMap(\.placement)) ?? 0) - (localAvg ?? 0) : nil
    let shownGames = (statsByID[m.id]?.games ?? 0) > 0 ? (statsByID[m.id]?.games ?? 0) : local.count
    let shownImpact = statsByID[m.id]?.impact ?? localImpact
    let isActive = (pinnedMini ?? hoveredMini)?.id == m.id
    HStack(spacing: 5) {
      BGTierShield(tier: m.tier).frame(width: 70, alignment: .leading)
      BGMinionCircle(cardID: m.id, size: 40)
      VStack(alignment: .leading, spacing: 2) {
        Text(m.name).foregroundStyle(FS.accent)
        Text("\(BGTable.comma(shownGames)) games").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
      }.padding(.leading, 6).frame(width: 375, alignment: .leading)
      Spacer(minLength: 0)
      if let impact = shownImpact {
        Text(bgNum(impact)).foregroundStyle(impact < 0 ? FS.loss : FS.win).frame(width: 120, alignment: .trailing)
      } else {
        Text("–").foregroundStyle(FS.textDim).frame(width: 120, alignment: .trailing)
      }
    }.padding(.horizontal, 12).frame(height: 52).background(Color.white.opacity(0.045))
      .zIndex(isActive ? 100 : 0)
      .onHover { inside in
        if inside { hoveredMini = m }
        else if hoveredMini?.id == m.id { hoveredMini = nil }
      }
      .onTapGesture {
        if pinnedMini?.id == m.id { pinnedMini = nil; hoveredMini = nil } else { pinnedMini = m }
      }
      .overlay(alignment: .trailing) {
        GeometryReader { geo in
          if isActive, m.tier > 0 {
            Color.clear.onAppear { detailMidY = geo.frame(in: .named("cardRoot")).midY }
          }
        }
      }
  }
}


private struct BGScrollFrameKey: PreferenceKey {
  static var defaultValue: CGRect = .zero
  static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private extension View {
  @ViewBuilder func bgScrollClipDisabled() -> some View {
    if #available(macOS 14.0, *) { self.scrollClipDisabled(true) } else { self }
  }
}


@MainActor final class BGMinionDetailPanel {
  static let shared = BGMinionDetailPanel()
  private var panel: NSPanel?
  private var cardID: String?

  func show(card: RefMinion, midY: CGFloat) {
    guard let main = NSApp.windows.first(where: { $0.title == "Firestone" }) ?? NSApp.mainWindow else { return }
    let screenH = (NSScreen.main ?? main.screen ?? NSScreen.screens[0]).frame.maxY
    let scale = min(1, main.frame.width / 1512)
    let size = NSSize(width: 452 * scale, height: 296 * scale)
    let x = main.frame.maxX - 380 * scale - size.width
    let y0 = screenH - midY - size.height / 2
    let screenFrame = (NSScreen.main ?? main.screen ?? NSScreen.screens[0]).visibleFrame
    let y = min(max(y0, screenFrame.minY + 10), max(screenFrame.minY + 10, screenFrame.maxY - size.height - 10))
    let w = panel ?? NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    if panel == nil {
      w.isOpaque = false
      w.backgroundColor = .clear
      w.hasShadow = false
      w.ignoresMouseEvents = true
      w.hidesOnDeactivate = false
      w.level = .floating
      w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      panel = w
    }
    if cardID != card.id {
      let v = BGMinionDetailPair(card: card).scaleEffect(scale, anchor: .topLeading)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
      w.contentView = NSHostingView(rootView: v)
      cardID = card.id
    }
    w.setFrame(CGRect(x: x, y: y, width: size.width, height: size.height), display: true)
    if !w.isVisible { w.orderFrontRegardless() }
  }
  func hide() { panel?.orderOut(nil); cardID = nil }
}
