import AppKit
import SwiftUI

struct BGTable: View {
  let tab: String, category: String, query: String, sort: String
  let games: [BGGame]
  let external: BGImport
  let region: String
  let duos: Bool
  @EnvironmentObject var lib: ReferenceLibraryBackend
  private var cards: Bool { tab == "meta-cards" }
  private var leaders: Bool { tab == "leaderboard" }
  private var quests: Bool { tab == "meta-quests" && category == "Quests" }
  private var rows: [BGImport.Stat] {
    var result =
      leaders
      ? external.leaderboard ?? []
      : cards ? external.cards ?? [] : quests ? external.quests ?? [] : external.rewards ?? []
    if leaders {
      result = result.filter { entry in
        (entry.duos ?? false) == duos && (region == "All regions" || entry.region == region)
      }
    }
    if cards { result = result.filter { ($0.duos ?? false) == duos && ($0.games ?? 0) > 0 } }
    if !leaders && result.isEmpty {
      let cohort = cards ? BGCardCatalogView.comparableGames(games,turn:nil,duos:duos) : games
      var samples = [String: [Int]]()
      for g in cohort {
        if cards {
          guard let place = g.placement else { continue }
          for id in Set(g.rounds.flatMap { $0.mine.map(\.card) }) {
            samples[id, default: []].append(place)
          }
        } else if let key = quests ? g.quest : g.reward,
          let metric = quests ? g.questTurn : g.placement
        {
          samples[key, default: []].append(metric)
        }
      }
      let base = bgAvg(cohort.compactMap(\.placement))
      for (id, values) in samples {
        let avg = bgAvg(values)
        let diff = cards ? BGCardCatalogView.impact(samples:values,baseline:base,count:cohort.count) : nil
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
      if leaders {
        if a.rating != b.rating { return (a.rating ?? -1) > (b.rating ?? -1) }
        return (a.rank ?? Int.max,a.id) < (b.rank ?? Int.max,b.id)
      }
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
          Text("排名").frame(width: 70, alignment: .leading)
          Text("积分").frame(width: 210, alignment: .leading)
          Text("玩家").frame(maxWidth: .infinity, alignment: .leading)
        }.padding(12)
        HStack { Spacer(); Text("共 " + String(list.count) + " 名玩家").font(FSFont.ui(11)).foregroundStyle(FS.textDim) }.padding(.horizontal, 12)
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
            Text(!query.isEmpty ? "未找到匹配记录" : "暂无数据").foregroundStyle(FS.textDim).padding(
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
                  Text((item.games.map(Self.comma) ?? "–") + " 场对局").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                }
                Spacer(minLength: 0)
                Text(bgNum(item.impact)).foregroundStyle((item.impact ?? 0) < 0 ? FS.loss : FS.win)
                  .frame(width: 120, alignment: .trailing)
              }.padding(.horizontal, 12).frame(height: 52).background(
                Color.white.opacity(i % 2 == 0 ? 0.06 : 0.02))
            } else if leaders {
              HStack {
                Text(item.rank.map { "#\($0)" } ?? "–").frame(width: 70, alignment: .leading)
                HStack(spacing:5) { BGCrown(duos:duos); Text(item.rating.map(String.init) ?? "–") }.frame(width: 210, alignment: .leading)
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
  let normalURL: URL?
  let goldenURL: URL?
  let cardID:String
  var width: CGFloat { goldenURL == nil ? 224 : 452 }
  init(card: RefMinion, official: BGTavernCard? = nil) {
    self.init(entry:official ?? BGTavernCard.bundled[card.id],showGolden:true,id:card.id)
  }
  @MainActor init(id:String, library:ReferenceLibraryBackend, showGolden:Bool) {
    self.init(entry:library.bgOfficial[id] ?? BGTavernCard.bundled[id],showGolden:showGolden,id:id)
  }
  init(entry:BGTavernCard?, showGolden:Bool, id:String = "") {
    cardID = id
    let bundled = BGTavernCard.bundled[id]
    normalURL = BGTavernCard.imageURL(entry?.normal) ?? BGTavernCard.imageURL(bundled?.normal)
      ?? BGTavernCard.localizedFace(id)
    goldenURL = showGolden && entry?.kind == 4
      ? BGTavernCard.imageURL(entry?.gold) ?? BGTavernCard.imageURL(bundled?.gold) : nil
  }
  var body: some View {
    HStack(spacing: 4) {
      if let normalURL { BGOfficialFace(url:normalURL,alternate:BGTavernCard.localizedFace(cardID)) }
      if let goldenURL { BGOfficialFace(url:goldenURL,alternate:BGTavernCard.localizedFace(cardID,golden:true)) }
    }.frame(width:width,height:296)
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
  @EnvironmentObject private var cloudLibrary: ReferenceLibraryBackend
  @ObservedObject var store: BGStore
  @Environment(\.dismiss) var dismiss
  @State private var sources = false
  @State private var game = ""
  @State private var before = ""
  @State private var after = ""
  @State private var region = "Unknown"
  @State private var tribes = Set<String>()
  @State private var place = 0
  @ObservedObject private var heroSettings = SettingsCenterBackend.shared
  @AppStorage("bgHeroCurvesURL") var curveURL = ""
  @ObservedObject private var curveStore = BGHeroCurveStore.shared
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Toggle("Battlegrounds overlays", isOn: heroSettings.heroBinding("bgHUD")).font(.headline)
        Spacer()
        Button("云端战绩") { CloudHistory.shared.show(cloudLibrary) }
        Button("数据来源…") { sources = true }.popover(isPresented:$sources) { BGStatsSettings(store:store) }
      }
      HStack {
        Toggle("Session Recap", isOn: heroSettings.heroBinding("bgShowRecap"))
        Toggle("Minions & Comps", isOn: heroSettings.heroBinding("bgShowPool"))
        Toggle("Combat odds", isOn: heroSettings.heroBinding("bgShowOdds"))
        Button("还原全部浮窗位置") { OverlayPosition.shared.resetAll() }.help("按住 ⌥ 拖动各浮窗，⌥ 双击还原单个浮窗")
      }
      HStack {
        Toggle("最小化后显示推荐", isOn: heroSettings.heroBinding("bgsShowHeroSelectionTiers"))
        Toggle("本机战绩徽章", isOn: heroSettings.heroBinding("bgsShowHeroSelectionAchievements"))
        Toggle("选将时自动展开", isOn: heroSettings.heroBinding("bgHeroSelectWindow"))
      }
      HStack {
        Toggle("左上角单击重新连接", isOn: heroSettings.heroBinding("bgManualDisconnect"))
          .help("单击直接拔线，悬停可设置自动重连。会断开炉石全部连接，可能需要重启炉石。")
        Toggle("Tribes", isOn: heroSettings.heroBinding("bgShowTribes"))
        Toggle("Opponent ratings", isOn: heroSettings.heroBinding("bgShowRatings"))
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
      Text("本机战绩").font(.headline)
      Picker("对局", selection: $game) {
        Text("选择对局").tag("")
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
        TextField("赛前积分", text: $before)
        TextField("赛后积分", text: $after)
        Picker("名次", selection: $place) {
          Text("–").tag(0)
          ForEach(1...(store.games.first { $0.id == game }?.duos == true ? 4 : 8), id: \.self) { Text("#\($0)").tag($0) }
        }
        Picker("地区", selection: $region) {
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
        if let a = Int(after), let b = Int(before), (0...30000).contains(a), (0...30000).contains(b) {
          Text("积分变化 " + bgDelta(a-b)).monospacedDigit()
        }
        Button("取消") { dismiss() }
        Button("保存") {
          guard var g = store.games.first(where: { $0.id == game }) else { return }
          if g.before != Int(before) || g.after != Int(after) { g.resultDelta = nil }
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
          game.isEmpty || (!before.isEmpty && !(0...30000).contains(Int(before) ?? -1))
            || (!after.isEmpty && !(0...30000).contains(Int(after) ?? -1))
            || game == store.live?.game.id && store.live?.game.ended == false)
      }
    }.padding(24).frame(width: 620).background(FS.background).onAppear {
      game = store.results.first?.id ?? ""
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
  let cardType: String
  let duos: Bool
  let external: BGImport
  let games: [BGGame]
  let turns: String
  @State private var sortColumn = "Tavern"
  @State private var sortAscending = true
  @State private var hoveredMini: RefMinion?
  @State private var pinnedMini: RefMinion?
  @State private var scrollFrame: CGRect = .zero
  @State private var detailMidY: CGFloat = 0

  static func impact(samples:[Int],baseline:Double?,count:Int) -> Double? {
    guard samples.count < count, let baseline, let average = bgAvg(samples), !samples.isEmpty else { return nil }
    return baseline - average
  }
  static func raceLabel(_ m: RefMinion) -> String {
    guard let first = m.races?.first else { return "No tribe" }
    let name = BGStore.tribe(first)
    return name.hasSuffix("s") ? String(name.dropLast()) : name
  }
  static func raceSetLabel(_ m: RefMinion) -> String {
    guard let first = m.races?.first else { return "No tribe" }
    return BGStore.tribe(first)
  }
  private var turn: Int? { Int(turns.replacingOccurrences(of:"Turn ",with:"")) }
  static func comparableGames(_ games:[BGGame],turn:Int?,duos:Bool) -> [BGGame] {
    games.filter { game in
      guard game.ended, game.duos == duos, let p = game.placement, (1...(duos ? 4 : 8)).contains(p) else { return false }
      guard let turn else { return true }
      return game.rounds.contains { $0.id == turn } || game.spellsByTurn?[turn] != nil
    }
  }
  private func localSamples(_ games:[BGGame]) -> [String: [Int]] {
    var out = [String: [Int]]()
    for game in games {
      guard let place = game.placement else { continue }
      for id in game.cardsSeen(turn:turn) { out[id,default:[]].append(place) }
    }
    return out
  }
  private func catalog(_ samples:[String:[Int]]) -> [RefMinion] {
    lib.bgCatalog(type:cardType,all:patch == "全部版本",duos:duos).filter { card in
      let races = Set((card.races ?? []).map(BGStore.tribe))
      return (tiers.isEmpty || tiers.contains(card.tier))
        && (tribes.isEmpty || !tribes.isDisjoint(with:races))
        && (query.isEmpty || card.name.localizedCaseInsensitiveContains(query))
        && (turn == nil || samples[card.id] != nil)
    }
  }

  var body: some View {
    let imported = (external.cards ?? []).filter {
      turn == nil && ($0.duos ?? false) == duos && ($0.games ?? 0) > 0
        && abs($0.impact ?? 0) <= (duos ? 3 : 7)
    }
    let statsByID = Dictionary(imported.map { ($0.id, $0) }, uniquingKeysWith: { a,_ in a })
    let cohort = Self.comparableGames(games,turn:turn,duos:duos)
    let places = cohort.compactMap(\.placement)
    let baseAvg = bgAvg(places)
    let localSamples = self.localSamples(cohort)
    let impactSort: (RefMinion) -> Double? = { m in
      if let row = statsByID[m.id] { return row.impact }
      return Self.impact(samples:localSamples[m.id] ?? [],baseline:baseAvg,count:places.count)
    }
    let list = catalog(localSamples).sorted { a, b in
      if sortColumn == "Tavern" {
        if a.tier != b.tier { return sortAscending ? a.tier < b.tier : a.tier > b.tier }
        return a.name < b.name
      }
      let ia = impactSort(a), ib = impactSort(b)
      if let ia, let ib, ia != ib { return sortAscending ? ia < ib : ia > ib }
      if (ia == nil) != (ib == nil) { return ib == nil }
      return a.name < b.name
    }
    let byTier = Dictionary(grouping: list, by: { $0.tier }).sorted {
      sortColumn == "Tavern" && !sortAscending ? $0.key > $1.key : $0.key < $1.key
    }
    VStack(spacing: 0) {
      HStack {
        Text("单卡影响（正值更好） · 本机按同模式、同回合的可比对局计算").help("本机用可比对局平均名次减去记录到该牌的平均名次。Firestone 用其他组平均名次减去使用组平均名次。缺少对照时显示横线。").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
        Spacer()
        Text("卡牌 " + String(list.count) + " · 本机对局 " + String(cohort.count)).font(FSFont.ui(11)).foregroundStyle(FS.textDim)
      }.padding(.bottom, 8).background(FS.background).zIndex(20)
      ZStack {
        HStack {
          Button {
            if sortColumn == "Tavern" { sortAscending.toggle() } else { sortColumn = "Tavern"; sortAscending = true }
          } label: {
            HStack(spacing: 4) { Text("酒馆等级"); Image(systemName: "arrow.up.arrow.down").font(.system(size: 10)) }
          }.buttonStyle(.plain)
          Spacer()
          Button {
            if sortColumn == "Impact" { sortAscending.toggle() } else { sortColumn = "Impact"; sortAscending = false }
          } label: {
            HStack(spacing: 4) { Text("影响"); Image(systemName: "arrow.up.arrow.down").font(.system(size: 10)) }
          }.buttonStyle(.plain)
        }
        Text("卡牌")
      }.padding(12).background(FS.background).zIndex(20)
      FSPageScroll {
        LazyVStack(alignment: .leading, spacing: 2) {
          if list.isEmpty {
            Text("没有符合筛选条件的卡牌").foregroundStyle(FS.textDim).padding(20)
          }
          if sortColumn == "Impact" {
            ForEach(list) { m in cardRow(m,statsByID:statsByID,localSamples:localSamples,shownImpact:impactSort(m)) }
          } else {
            ForEach(byTier, id: \.key) { tier, cards in
              Text("酒馆等级 \(tier)").font(FSFont.ui(18)).foregroundStyle(FS.accent).padding(.vertical, 8)
              let byRace = Dictionary(grouping: cards, by: { Self.raceLabel($0) })
              ForEach(byRace.keys.sorted(), id: \.self) { race in
                Text(race).font(FSFont.ui(16)).foregroundStyle(FS.accent.opacity(0.9)).padding(.vertical, 5)
                ForEach(byRace[race] ?? []) { m in cardRow(m,statsByID:statsByID,localSamples:localSamples,shownImpact:impactSort(m)) }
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
    .onChange(of:list.map(\.id)) { ids in
      if let p = pinnedMini, !ids.contains(p.id) { pinnedMini = nil }
      if let h = hoveredMini, !ids.contains(h.id) { hoveredMini = nil }
    }
    .overlay(alignment: .topLeading) {
      if let active = pinnedMini ?? hoveredMini {
        GeometryReader { g in
          let half: CGFloat = 148
          let cy = min(max(detailMidY, half + 10), max(half + 10, g.size.height - half - 10))
          BGMinionDetailPair(card: active, official:lib.bgOfficial[active.id])
            .frame(width: 452, height: 296)
            .position(x: max(226,g.size.width - 606), y: cy)
        }.allowsHitTesting(false)
      }
    }
    .background(Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { pinnedMini = nil; hoveredMini = nil })
  }

  @ViewBuilder private func cardRow(_ m: RefMinion, statsByID: [String: BGImport.Stat], localSamples: [String: [Int]],shownImpact:Double?) -> some View {
    let local = localSamples[m.id] ?? []
    let localAvg = bgAvg(local)
    let shownGames = statsByID[m.id] == nil ? local.count : statsByID[m.id]?.games
    let shownAverage = statsByID[m.id] == nil ? localAvg : statsByID[m.id]?.average
    let isActive = (pinnedMini ?? hoveredMini)?.id == m.id
    HStack(spacing: 5) {
      BGTierShield(tier: m.tier).frame(width: 70, alignment: .leading)
      BGPoolArt(id:m.id,url:BGTavernCard.imageURL(lib.bgOfficial[m.id]?.art),width:88,height:40)
        .clipShape(RoundedRectangle(cornerRadius:4))
      VStack(alignment: .leading, spacing: 2) {
        Text(m.name).foregroundStyle(FS.accent)
        Text((shownGames.map(BGTable.comma) ?? "–") + " 场对局"
             + (shownAverage.map { " · 平均排名 " + String(format: "%.2f", $0) } ?? ""))
          .font(FSFont.ui(11)).foregroundStyle(FS.textDim)
      }.padding(.leading, 6).frame(width: 375, alignment: .leading)
      Spacer(minLength: 0)
      if let impact = shownImpact {
        Text(bgNum(impact)).foregroundStyle(impact < 0 ? FS.loss : FS.win).frame(width: 120, alignment: .trailing)
          .help(statsByID[m.id] == nil ? "本机 · 可比对局平均名次减去含该牌对局平均名次" : "外部来源 · 按来源的对照组计算")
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
            let y = geo.frame(in:.named("cardRoot")).midY
            Color.clear.onAppear { detailMidY = y }.onChange(of:y) { detailMidY = $0 }
              .allowsHitTesting(false)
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
