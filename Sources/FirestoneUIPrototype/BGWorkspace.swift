import Charts
import SwiftUI
import UniformTypeIdentifiers

struct BGWorkspace: View {
  let tab: String
  @ObservedObject private var store = BGStore.shared
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var mode = "Battlegrounds"
  @State private var statsKind = "英雄"
  @State private var patch = "Patch 37.2.2"
  @State private var ranks = "All ranks"
  @State private var cardType = "Minions"
  @State private var cardTier = "Tavern Tier 1"
  @State private var turns = "All turns"
  @State private var showEachMatch = "Show each match"
  @State private var heroesFilter = "All heroes"
  @State private var cardsFilter = "All cards"
  @State private var compsFilter = "All comps"
  @State private var cardTribes = Set<String>()
  @State private var heroTribes = Set<String>()
  @State private var cardTiers = Set<Int>()
  @State private var time = "All time"
  @State private var region = "All regions"
  @State private var tribe = "All tribes"
  @State private var query = ""
  @State private var section = "Quests"
  @State private var selected = ""
  @State private var detail = "Combat winrate"
  @State private var sort = "Impact"
  @State private var showSettings = false
  @State private var showImport = false
  @State private var replay: BGGame?
  @State private var trueRank = false
  private var games: [BGGame] {
    let days =
      time == "Past 7 days" ? 7 : time == "Past 30 days" ? 30 : time == "Past 90 days" ? 90 : 0
    let start =
      days > 0
      ? Date().addingTimeInterval(-86400 * Double(days))
      : (time == "This season" ? store.external.seasonStart ?? .distantPast : .distantPast)
    return store.complete.filter {
      $0.duos == (mode == "Battlegrounds Duos") && $0.start >= start
        && (region == "All regions" || $0.region == region)
        && (tab == "personal-heroes" ? (heroTribes.isEmpty || $0.tribes.contains(where: { heroTribes.contains($0) })) : (tribe == "All tribes" || $0.tribes.contains(tribe)))
    }
  }
  var body: some View {
    VStack(spacing: 10) {
      controls.zIndex(50)
      if let issue = store.problem { Text(issue).foregroundStyle(FS.loss) }
      if tab == "simulator" {
        BGSimulator(store: store)
      } else if tab == "bg-live" {
        BGMonitor(store: store)
      } else if !selected.isEmpty {
        heroDetail
      } else if tab == "personal-rating" {
        rating
      } else if tab == "your-stats" {
        yourStats
      } else if tab == "personal-heroes" {
        heroes
      } else if tab == "perfect-games" {
        perfectGames
      } else if tab == "meta-comps" {
        compositions
      } else {
        statistics
      }
    }.font(FSFont.ui(13)).foregroundStyle(FS.text).padding(.horizontal, 24).padding(.bottom, 10)
      .background(FS.background)
      .task { await lib.loadIfNeeded() }
      .sheet(item: $replay) { g in BGReplay(game: g).environmentObject(lib) }
      .sheet(isPresented: $showSettings) { BGSettings(store: store) }
      .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { result in
        do {
          try store.load(result.get())
          store.problem = nil
        } catch { store.problem = error.localizedDescription }
      }
  }
  private var cardTribeOptions: [MetaMultiFilterOption] {
    ["Aberrations", "Beasts", "Demons", "Dragons", "Elementals", "Mechs", "Murlocs", "Naga", "Pirates", "Quilboar", "Undead"].map { t in
      MetaMultiFilterOption(id: t, label: t, icon: BGHeroArtStore.tribeImage(t))
    }
  }
  private var cardTierOptions: [MetaMultiFilterOption] {
    (1...7).map { MetaMultiFilterOption(id: String($0), label: "Tier \($0)", icon: BGTierArtStore.images[$0]) }
  }
  @ViewBuilder var controls: some View {
    HStack(spacing: 7) {
      if !selected.isEmpty {
        Button {
          selected = ""
        } label: {
          Label(lib.bgName(selected), systemImage: "chevron.left").foregroundStyle(FS.accent)
        }
      }
      if tab == "meta-quests" {
        FSFilterMenu(selection: $section, options: ["Quests", "Rewards"], width: 105)
      }
      if !["simulator", "bg-live"].contains(tab) {
        if tab == "your-stats" {
          FSFilterMenu(selection: $statsKind, options: ["英雄", "饰品"], width: 120)
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          FSFilterMenu(selection: $patch, options: ["Patch 37.2.2", "Patch 37.2.0", "Patch 37.0.0"], width: 140)
        } else if tab == "personal-heroes" {
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          FSFilterMenu(selection: $patch, options: ["Patch 37.2.2", "Patch 37.2.0", "Patch 37.0.0"], width: 140)
          MetaMultiFilterMenu(selection: $heroTribes, options: cardTribeOptions, width: 120, menuWidth: 210, emptyLabel: "All tribes")
          FSFilterMenu(selection: $ranks, options: ["All ranks", "Top 500 (5700+)", "Top 2500 (6700+)", "Top 10% (7800+)"], width: 150)
        } else if tab == "meta-comps" {
          FSFilterMenu(selection: $patch, options: ["Patch 37.2.2", "Patch 37.2.0", "Patch 37.0.0"], width: 140)
          FSFilterMenu(selection: $ranks, options: ["All ranks", "Top 500 (5700+)", "Top 2500 (6700+)", "Top 10% (7800+)"], width: 150)
          FSFilterMenu(selection: $time, options: ["All time", "Past 30 days", "Past 7 days", "Past 3 days"], width: 126)
        } else if tab == "meta-cards" {
          FSFilterMenu(selection: $patch, options: ["全部版本", "Patch 37.2.2", "Past 30 days", "Past 7 days", "Past 3 days", "This season"], width: 140)
          FSFilterMenu(selection: $cardType, options: ["Minions", "Spells", "Timewarped cards"], width: 170)
          MetaMultiFilterMenu(selection: $cardTribes, options: cardTribeOptions, width: 120, menuWidth: 210, emptyLabel: "All tribes")
          MetaMultiFilterMenu(selection: Binding(get: { Set(cardTiers.map(String.init)) }, set: { cardTiers = Set($0.compactMap(Int.init)) }), options: cardTierOptions, width: 140, menuWidth: 160, emptyLabel: "All tiers")
          FSFilterMenu(selection: $turns, options: ["All turns"] + (1...10).map { "Turn \($0)" }, width: 115)
          FSFilterMenu(selection: $ranks, options: ["All ranks", "Top 50% (5700+)", "Top 25% (6700+)", "Top 10% (7800+)"], width: 150)
        } else if tab == "personal-rating" {
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          FSFilterMenu(selection: $patch, options: ["Patch 37.2.2", "Patch 37.2.0", "Patch 37.0.0"], width: 140)
          FSFilterMenu(selection: $showEachMatch, options: ["Show each match", "Group per day"], width: 160)
        } else if tab == "leaderboard" {
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          FSFilterMenu(selection: $region, options: ["Europe", "Americas", "Asia-Pacific"], width: 130)
        } else if tab == "perfect-games" {
          FSFilterMenu(selection: $heroesFilter, options: ["All heroes"] + (store.external.heroes ?? []).compactMap(\.name).sorted(), width: 130)
          FSFilterMenu(selection: $tribe, options: ["All tribes"] + BGStore.tribes, width: 120)
          FSFilterMenu(selection: $cardsFilter, options: ["All cards"] + (store.external.cards ?? []).compactMap(\.name).prefix(40).map { $0 }, width: 130)
          FSFilterMenu(selection: $compsFilter, options: ["All comps"] + (store.external.comps ?? []).map { $0.name ?? $0.id }, width: 130)
        } else if tab == "meta-quests" {
          FSFilterMenu(selection: $section, options: ["Quests", "Rewards"], width: 105)
        }
      } else {
        Text(tab == "simulator" ? "Simulator" : "Battlegrounds").font(FSFont.ui(17))
          .foregroundStyle(FS.accent)
      }
      Spacer()
      if tab == "personal-heroes" {
        Toggle("True rank", isOn: $trueRank).toggleStyle(.switch).controlSize(.small).tint(
          FS.accentDeep)
      }
      if ["meta-cards", "meta-quests", "personal-heroes", "leaderboard"].contains(tab)
        && selected.isEmpty
      {
        TextField(tab == "personal-heroes" ? "Search hero..." : tab == "meta-cards" ? "Search card..." : tab == "leaderboard" ? "Search player..." : "Search…", text: $query).textFieldStyle(.plain).padding(6).frame(maxWidth: 146)
          .background(Color.white.opacity(0.06)).border(FS.lineStrong)
      }
      Button {
        showImport = true
      } label: {
        Image(systemName: "square.and.arrow.down")
      }.help("Import Battlegrounds JSON")
      Button {
        showSettings = true
      } label: {
        Image(systemName: "gearshape")
      }.help("Overlays and results")
    }.buttonStyle(.plain)
  }
  var rating: some View {
    let points = games.reversed().compactMap { $0.ratingAfter.map(Double.init) }
    let recent = games.first
    return HStack(alignment: .top, spacing: 14) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Rating / Matches").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
        BGSeries(values: points, label: "").frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      VStack(alignment: .leading, spacing: 6) {
        Text("Last \(games.isEmpty ? 0 : 1) replays").font(FSFont.ui(13)).foregroundStyle(FS.textBright)
        if let g = recent {
          HStack(spacing: 8) {
            Text(g.after.map(String.init) ?? g.before.map(String.init) ?? "–")
              .font(FSFont.ui(12, weight: .semibold)).monospacedDigit()
              .padding(.horizontal, 5).padding(.vertical, 4)
              .background(Color(hex: 0xc0689e))
            BGPortrait(hero: g.hero, width: 30)
            Text(String(g.rounds.count)).font(FSFont.ui(12))
            Button("Watch") { replay = g }.buttonStyle(.plain).font(FSFont.ui(12))
              .padding(.horizontal, 6).padding(.vertical, 3).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
            Button("Copy link") {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString("firestone://bg/\(g.id)", forType: .string)
            }.buttonStyle(.plain).font(FSFont.ui(12))
          }
        } else {
          Text("No replays").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
        }
        Spacer(minLength: 0)
      }
      .padding(10).frame(width: 300, alignment: .topLeading)
      .background(FS.surface.opacity(0.35))
      .overlay(Rectangle().stroke(FS.line.opacity(0.6), lineWidth: 1))
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
  func stat(_ title: String, _ value: String, _ color: Color = FS.accent) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).foregroundStyle(FS.text)
      Text(value).foregroundStyle(color).font(FSFont.ui(17, weight: .medium))
    }
    .frame(maxWidth: .infinity, alignment: .leading).padding(10).background(
      Color.white.opacity(0.055))
  }
  struct Row: Identifiable {
    let id: String, name: String
    var games: Int
    var avg: Double?
    var values: [Double]
    var tribes: [BGTribeImpact]
    var change: Int?
    var tier: String
    var pickRate: Double? = nil
  }
  private var rows: [Row] {
    let personal = tab == "your-stats"
    let grouped = Dictionary(grouping: games, by: { $0.hero })
    let imported =
      personal || time != "All time" || mode == "Battlegrounds Duos" ? [] : store.external.heroes ?? []
    let ids = Set(grouped.keys).union(imported.map(\.id)).union(
      personal ? [] : lib.heroes.map(\.id))
    return ids.compactMap { id -> Row? in
      let ext = imported.first { $0.id == id }
      let name = ext?.name ?? lib.bgName(id)
      let samples = grouped[id] ?? []
      let places = samples.compactMap(\.placement)
      let counts = (1...8).map { v in
        Double(places.filter { $0 == v }.count) * 100 / Double(max(places.count, 1))
      }
      let deltas = samples.compactMap(\.change)
      let avg = ext?.average ?? bgAvg(places)
      let tribes = BGTribeImpact.best(imported: ext, samples: samples)
      if tribe != "All tribes" && !tribes.contains(where: { $0.tribe == tribe }) && samples.isEmpty {
        return nil
      }
      let tier = ext?.tier ?? (avg == nil ? "Unranked" : "Local")
      return Row(
        id: id, name: name, games: ext?.games ?? places.count, avg: avg,
        values: ext?.distribution ?? counts,
        tribes: tribes, change: deltas.isEmpty ? nil : deltas.reduce(0, +), tier: tier,
        pickRate: ext?.pickRate)
    }.sorted { a, b in
      if personal && a.games != b.games { return a.games > b.games }
      return (a.avg ?? 99, a.name) < (b.avg ?? 99, b.name)
    }
  }
  var yourStats: some View {
    let seconds = games.reduce(0) { $0 + $1.duration }
    let best = games.compactMap(\.after).max().map(String.init) ?? "–"
    let data = statsKind == "英雄" ? rows : []
    return VStack(spacing: 10) {
      HStack(spacing: 8) {
        stat("Highest Rating", best).frame(width: 150).overlay(Rectangle().stroke(FS.accent.opacity(0.35), lineWidth: 1))
        stat("Matches", String(games.count)).frame(width: 150).overlay(Rectangle().stroke(FS.accent.opacity(0.35), lineWidth: 1))
        stat("Time played", "\(seconds/3600)h \(seconds/60%60)m").frame(width: 150).overlay(Rectangle().stroke(FS.accent.opacity(0.35), lineWidth: 1))
        Rectangle().fill(Color.white.opacity(0.04)).frame(width: 150, height: 63).overlay(Rectangle().stroke(FS.accent.opacity(0.18), lineWidth: 1))
        Spacer(minLength: 0)
      }.padding(.top, 6)
      HStack {
        Text("Hero").frame(width: 226, alignment: .leading)
        Text("Placement").frame(width: 115, alignment: .leading)
        Text("Games played").frame(width: 100, alignment: .leading)
        Text("Net Rating").frame(width: 88, alignment: .leading)
        Text("Placement Distribution").frame(maxWidth: .infinity, alignment: .leading)
      }.font(FSFont.ui(12)).foregroundStyle(FS.textDim).padding(.horizontal, 10).padding(.top, 8)
      if data.isEmpty {
        Spacer(minLength: 0)
        VStack(spacing: 10) {
          Image(systemName: "shield.lefthalf.filled").font(.system(size: 74)).foregroundStyle(FS.accent.opacity(0.8))
          Text("暂无记录").font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent)
          Text("当前筛选条件下没有数据。如果你试图获取饰品数据，请进入“设置-通用-数据”删除缓存以刷新数据。")
            .font(FSFont.ui(12)).foregroundStyle(FS.textDim).multilineTextAlignment(.center).frame(maxWidth: 500)
        }.frame(maxWidth: .infinity)
        Spacer(minLength: 0)
      } else {
        FSPageScroll {
          LazyVStack(spacing: 2) {
            ForEach(data) { row in
              HStack {
                HStack(spacing: 8) {
                  BGPortrait(hero: row.id, width: 34, hp: lib.heroes.first { $0.id == row.id }?.health ?? 0)
                  Text(row.name).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.accent)
                }.frame(width: 226, alignment: .leading)
                Text(bgNum(row.avg)).frame(width: 115, alignment: .leading)
                Text(String(row.games)).frame(width: 100, alignment: .leading)
                Text(bgDelta(row.change)).foregroundStyle((row.change ?? 0) < 0 ? FS.loss : FS.win).frame(width: 88, alignment: .leading)
                BGDistribution(values: row.values).frame(maxWidth: .infinity)
              }.padding(.horizontal, 10).frame(height: 56).background(Color.white.opacity(0.06))
            }
          }
        }
      }
      Spacer(minLength: 0)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
  var heroes: some View {
    let personal = tab == "your-stats"
    let allRows = rows
    let maximum = allRows.flatMap(\.tribes).map(\.improvement).max() ?? 0
    let data = allRows.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    let seconds = games.reduce(0) { $0 + $1.duration }
    return VStack(spacing: 6) {
      if personal {
        HStack {
          stat("Highest Rating", games.compactMap(\.after).max().map(String.init) ?? "–")
          stat("Matches", String(games.count))
          stat("Time played", "\(seconds/3600)h \(seconds/60%60)m")
          BGDistribution(
            values: (1...8).map { v in
              Double(games.filter { $0.placement == v }.count) * 100 / Double(max(1, games.count))
            })
        }
      }
      HStack {
        Text("Hero").frame(width: 226, alignment: .leading)
        Text("Placement").frame(width: 115)
        if !personal { Text("Pick rate").frame(width: 74) }
        if personal {
          Text("Games played").frame(width: 100)
          Text("Net Rating").frame(width: 88)
        }
        Text("Placement Distribution").frame(maxWidth: .infinity)
        if !personal {
          Text("Strongest when in Lobby").frame(width: 150)
          Text("Net Rating").frame(width: 80)
          Text("Games played").frame(width: 80)
        }
      }.padding(10)
      FSPageScroll {
        LazyVStack(spacing: 2) {
          if data.isEmpty { Text("No recorded games").padding(30) }
          ForEach(Array(data.enumerated()), id: \.element.id) { i, row in
            if !personal && !trueRank && (i == 0 || data[i - 1].tier != row.tier) {
              Text(row.tier).font(FSFont.ui(18)).foregroundStyle(FS.accent).frame(
                maxWidth: .infinity, alignment: .leading
              ).padding(.vertical, 7)
            }
            Button {
              selected = row.id
            } label: {
              HStack {
                HStack {
                  BGPortrait(
                    hero: row.id, width: personal ? 34 : 42,
                    hp: lib.heroes.first { $0.id == row.id }?.health ?? 0)
                  VStack(alignment: .leading) {
                    Text(row.name).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.accent)
                    if !personal { Text(row.games == 1 ? "1 game" : "\(row.games) games").font(FSFont.ui(11)) }
                  }
                }.frame(width: 226, alignment: .leading)
                Text(bgNum(row.avg)).frame(width: 115)
                if !personal {
                  Text(row.pickRate.map { String(format: "%.1f%%", $0) } ?? "–").frame(width: 74)
                }
                if personal {
                  Text(String(row.games)).frame(width: 100)
                  Text(bgDelta(row.change)).foregroundStyle(
                    (row.change ?? 0) < 0 ? FS.loss : FS.win
                  ).frame(width: 88)
                }
                BGDistribution(values: row.values).frame(maxWidth: .infinity)
                if !personal {
                  HStack(spacing: 5) {
                    ForEach(row.tribes) { stat in
                      BGTribeBadge(
                        tribe: stat.tribe, size: 43, progress: stat.fraction(maximum: maximum),
                        impact: stat.impactAveragePosition)
                    }
                  }.frame(width: 150)
                  Text(bgDelta(row.change)).frame(width: 80)
                  Text(String(row.games)).frame(width: 80)
                }
              }.padding(.horizontal, 10).frame(height: personal ? 58 : 53)
                .background {
                  Color.white.opacity(personal && i % 2 == 1 ? 0.025 : 0.075)
                    .padding(.trailing, -24)
                }
            }.buttonStyle(.plain)
          }
        }
      }
    }
  }
  var heroDetail: some View {
    let samples = games.filter { $0.hero == selected }
    let places = samples.compactMap(\.placement)
    let delta = samples.compactMap(\.change)
    let current = samples.first?.rounds ?? []
    let combat = detail == "Combat winrate"
    let byTurn = Dictionary(grouping: samples.flatMap(\.rounds), by: { $0.id })
    let avg = byTurn.keys.sorted().map { turn in
      bgAvg((byTurn[turn] ?? []).map { combat ? (($0.damage ?? 0) > 0 ? 100 : 0) : $0.strength })
        ?? 0
    }
    return FSPageScroll {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          BGPortrait(
            hero: selected, width: 96, hp: lib.heroes.first { $0.id == selected }?.health ?? 0)
          VStack(alignment: .leading) {
            Text("General stats").font(FSFont.ui(20)).foregroundStyle(FS.accent)
            HStack {
              stat("Games played", String(samples.count))
              stat("Avg. position", bgNum(bgAvg(places)))
              stat("Top 1", bgRate(places, 1))
              stat("Top 4", bgRate(places, 4))
              stat("Avg. net MMR", bgNum(bgAvg(delta), 1))
            }
            HStack {
              stat("Avg. MMR gain", bgNum(bgAvg(delta.filter { $0 > 0 }), 1), FS.win)
              stat("Avg. MMR loss", bgNum(bgAvg(delta.filter { $0 < 0 }), 1), FS.loss)
            }
          }
        }.padding(12).background(FS.surface.opacity(0.6)).border(FS.accent.opacity(0.45))
        HStack(spacing: 24) {
          ForEach(["Strategies", "Combat winrate", "Warband stats", "Last warbands"], id: \.self) {
            name in
            Button(name) { detail = name }.buttonStyle(.plain).foregroundStyle(
              name == detail ? FS.accent : FS.tabInactive
            ).padding(.vertical, 6)
              .overlay(alignment: .bottom) {
                if name == detail { Rectangle().fill(FS.accent).frame(height: 1) }
              }
          }
        }
        if detail == "Strategies" {
          Text(
            store.external.heroes?.first { $0.id == selected }?.strategy ?? lib.heroes.first {
              $0.id == selected
            }?.heroPower?.text.map { refPlainText($0) } ?? "–")
          ForEach(store.external.comps ?? []) { Text($0.name ?? $0.id).foregroundStyle(FS.accent) }
        } else if detail == "Last warbands" {
          gameRows(samples)
        } else {
          BGSeries(
            values: current.map { combat ? (($0.damage ?? 0) > 0 ? 100 : 0) : Double($0.strength) },
            comparison: avg
          ).frame(height: 355)
        }
      }
    }
  }
  var perfectGames: some View {
    let list = games.filter(\.perfect)
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM d, yyyy"
    let groups = Dictionary(grouping: list, by: { f.string(from: $0.start) })
      .sorted { ($0.value.first?.start ?? .distantPast) > ($1.value.first?.start ?? .distantPast) }
    return FSPageScroll {
      LazyVStack(alignment: .leading, spacing: 4) {
        if list.isEmpty { Text("No perfect games yet").foregroundStyle(FS.textDim).padding(20) }
        ForEach(groups, id: \.key) { day, rows in
          Text(day).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.textBright).padding(.top, 8).padding(.bottom, 4)
          ForEach(rows) { g in
            HStack(spacing: 10) {
              BGPortrait(hero: g.hero, width: 28)
              Text("Perfect!").font(FSFont.ui(13, weight: .semibold)).foregroundStyle(FS.accent).frame(width: 70, alignment: .leading)
              Text(lib.bgName(g.hero)).font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.accent).frame(width: 120, alignment: .leading)
              BGLineup(units: g.last, size: 26)
              Spacer(minLength: 0)
              Button("Watch") { store.focusGame = g.id; replay = g }.buttonStyle(.plain).font(FSFont.ui(12))
                .padding(.horizontal, 6).padding(.vertical, 3).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
              Button("Copy link") {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString("firestone://bg/\(g.id)", forType: .string)
              }.buttonStyle(.plain).font(FSFont.ui(12))
            }.padding(.horizontal, 10).frame(height: 52).background(Color.white.opacity(0.06))
          }
        }
      }
    }
  }
  var matches: some View {
    let perfect = tab == "perfect-games"
    let list =
      perfect
      ? games.filter(\.perfect)
      : games.sorted {
        ($0.rounds.map(\.strength).max() ?? 0) > ($1.rounds.map(\.strength).max() ?? 0)
      }
    return FSPageScroll { gameRows(list) }
  }
  func gameRows(_ list: [BGGame]) -> some View {
    LazyVStack(alignment: .leading, spacing: 4) {
      if list.isEmpty { Text("No matching games").padding(20) }
      ForEach(list) { g in
        HStack(spacing: 12) {
          Text("#" + String(g.placement ?? 0)).font(FSFont.ui(22, weight: .bold)).foregroundStyle(
            FS.win)
          BGPortrait(hero: g.hero)
          Text(g.perfect ? "Perfect" : lib.bgName(g.hero)).frame(width: 100)
          BGLineup(units: g.last)
          Spacer()
          VStack {
            Text(g.start, style: .date)
            Text("Turn " + String(g.lastTurn ?? g.rounds.last?.id ?? g.rounds.count))
          }
          Text(bgDelta(g.change)).foregroundStyle(FS.accent)
          Button {
            store.focusGame = g.id
            replay = g
          } label: {
            Label("Watch", systemImage: "play.fill")
          }.buttonStyle(.bordered)
        }.padding(10).background(Color.white.opacity(0.06))
      }
    }
  }
  var compositions: some View {
    let list=(store.external.comps ?? []).filter { query.isEmpty || ($0.name ?? $0.id).localizedCaseInsensitiveContains(query) }
    return VStack(spacing: 8) {
      HStack(spacing: 20) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Powered by Experts").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
          Text("Comps and tips are crafted by top Battlegrounds players.").foregroundStyle(FS.textDim)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.white.opacity(0.05)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
        VStack(alignment: .leading, spacing: 4) {
          Text("Slyders").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
          Text("Multiple leaderboard #1").foregroundStyle(FS.textDim)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.white.opacity(0.05)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
      }
      HStack {
        Text("Composition").frame(maxWidth: .infinity, alignment: .leading)
        Text("Rating").frame(width: 70); Text("Difficulty").frame(width: 90)
        Text("Core cards").frame(width: 260); Text("Add-ons").frame(maxWidth: .infinity, alignment: .leading)
      }.padding(.horizontal, 12).padding(.vertical, 8)
      FSPageScroll {
        LazyVStack(alignment: .leading, spacing: 4) {
          if list.isEmpty { Text("No composition data · Import a Battlegrounds JSON file").foregroundStyle(FS.textDim).padding(20) }
          ForEach(list) { item in
            HStack(spacing: 10) {
              Text(item.name ?? item.id).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.accent).frame(maxWidth: .infinity, alignment: .leading)
              Text((item.tier ?? "-")).frame(width: 70)
              Text(item.strategy ?? itemsRow(item)).frame(width: 90)
              Text((item.cards ?? []).prefix(5).joined(separator: ", ")).font(FSFont.ui(11)).foregroundStyle(FS.textDim).frame(width: 260, alignment: .leading)
              Text("Add-ons").foregroundStyle(FS.textDim).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 12).padding(.vertical, 8).background(Color.white.opacity(0.04))
          }
        }
      }
    }
  }
  func itemsRow(_ s: BGImport.Stat) -> String { s.achievements?.first ?? "-" }

  @ViewBuilder var statistics: some View {
    if tab == "meta-cards" {
      BGCardCatalogView(query: query, tribes: cardTribes, tiers: cardTiers, patch: patch, external: store.external, games: games, turns: turns)
    } else {
      BGTable(
        tab: tab, category: section, query: query, sort: sort, games: games,
        external: time == "All time" && mode == "Battlegrounds" ? store.external : BGImport())
    }
  }
}
