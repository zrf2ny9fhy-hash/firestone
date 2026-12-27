import Charts
import SwiftUI
import UniformTypeIdentifiers

struct BGWorkspace: View {
  let tab: String
  @ObservedObject private var hub = IndependentStats.shared
  private var sharedHeroes:Bool { tab == "personal-heroes" && (hub.independent || (scope != nil && boardData == nil)) }
  private var duo:Bool { mode == "Battlegrounds Duos" }
  @ObservedObject private var store = BGStore.shared
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var mode = "Battlegrounds"
  @State private var statsKind = "英雄"
  @State private var patch = "当前卡池"
  @State private var ranks = "All ranks"
  @State private var cardType = "Minions"
  @State private var cardTier = "Tavern Tier 1"
  @State private var turns = "All turns"
  @State private var showEachMatch = "Show each match"
  @State private var heroesFilter = "All heroes"
  @State private var cardsFilter = "All cards"
  @State private var compsFilter = "所有流派"
  @State private var cardTribes = Set<String>()
  @State private var heroTribes = Set<String>()
  @State private var cardTiers = Set<Int>()
  @State private var time = "All time"
  @State private var region = "All regions"
  @State private var tribe = "All tribes"
  @State private var query = ""
  @State private var section = "Quests"
  @State private var selected = ""
  @State private var sort = "Impact"
  @State private var showSettings = false
  @State private var showImport = false
  @State private var replay: BGGame?
  @State private var trueRank = true
  @StateObject private var rankings = BattlegroundsHeroesBackend()
  @State private var heroTime = "最新补丁"
  @State private var heroRank = "不限分段"
  @State private var heroSearch = ""
  @State private var heroSort = "排名"
  @State private var heroAscending = true
  @State private var refreshNotice = ""
  private var refreshing:Bool {
    guard let scope else { return false }
    return scope.isLatest ? store.heroRequests.contains(scope.duo) : rankings.loading
  }
  private var scope:BGHeroScope? {
    guard !hub.independent, ["personal-heroes","your-stats"].contains(tab), store.firestoneHeroes else { return nil }
    return BGHeroScope(duo:mode == "Battlegrounds Duos",rank:heroRank,time:tab == "your-stats" ? time : heroTime)
  }
  private var boardData:BGStatsFeed.Snapshot? {
    if let scope, scope.isLatest { return store.heroSnapshot(duo:scope.duo) }
    guard let scope, rankings.scope == scope else { return nil }
    return rankings.data
  }
  private var metaRows:[BGImport.Stat] {
    if sharedHeroes { return hub.heroes(duo) }
    if let scope {
      return BGHeroScope.adjusted(boardData?.stats.heroes ?? [],conservative:trueRank,tribes:scope.duo ? [] : heroTribes)
    }
    return includeMeta ? store.external.heroes ?? [] : []
  }
  private var boardSource:String {
    if sharedHeroes { return (scope == nil ? "" : (refreshing ? "加载中 · " : "备用 · ")) + hub.bg(duo).label+" · "+String(hub.heroes(duo).reduce(0) { $0+($1.games ?? 0) })+" 场 · 满 3 场分级" }
    guard let scope else { return includeMeta ? store.statsLabel : "本机战绩" }
    let issue = scope.isLatest ? store.heroIssue(duo:scope.duo) : rankings.issue
    guard let data = boardData else { return issue.isEmpty ? "正在获取英雄统计…" : issue }
    let count = data.stats.heroes?.reduce(0) { $0 + ($1.games ?? 0) } ?? 0
    let date = (data.updated ?? data.fetched).formatted(date:.numeric,time:.shortened)
    let rank = scope.percentile == 100 ? "不限分段" : "前 \(scope.percentile)%"
    let status = refreshing ? "正在刷新…" : (issue.isEmpty ? refreshNotice : issue)
    return "Firestone · " + rank + " · 最近更新 " + date + " · 总对局数 " + BGTable.comma(count) + " " + status
  }
  private var minimumRating:Int {
    if let scope, scope.percentile != 100 { return boardData?.cutoffs?[scope.percentile] ?? Int.max }
    guard let suffix = ranks.split(separator:"(").last else { return 0 }
    return Int(suffix.prefix(while: { $0.isNumber })) ?? 0
  }
  private var includeMeta:Bool {
    time == "All time" && mode == "Battlegrounds" && minimumRating == 0
  }
  private var games: [BGGame] {
    let time = sharedHeroes ? "All time" : tab == "personal-heroes" && scope != nil ? heroTime : self.time
    let days =
      time == "Past 3 days" ? 3 : time == "Past 7 days" ? 7 : time == "Past 30 days" ? 30 : time == "Past 90 days" ? 90 : 0
    let start =
      days > 0
      ? Date().addingTimeInterval(-86400 * Double(days))
      : (time == "This season" ? store.external.seasonStart ?? .distantPast : .distantPast)
    let source = tab == "personal-rating" ? store.results : store.complete
    return source.filter {
      $0.duos == (mode == "Battlegrounds Duos") && $0.start >= start
        && (minimumRating == 0 || ($0.ratingBefore ?? -1) >= minimumRating)
        && (region == "All regions" || $0.region == region)
        && (tab == "personal-heroes" ? (sharedHeroes || mode != "Battlegrounds" || heroTribes.isEmpty || $0.tribes.contains(where: { heroTribes.contains($0) })) : (tribe == "All tribes" || $0.tribes.contains(tribe)))
    }
  }
  @State private var personalPerfect = false
  private var community:Bool {
    if tab == "perfect-games" && personalPerfect { return false }
    return store.statsConfig.source == .firestone && ["leaderboard","perfect-games","meta-comps"].contains(tab)
  }
  var body: some View {
    VStack(spacing: 10) {
      if tab != "simulator" && !community && selected.isEmpty {
        HStack {
          if tab == "perfect-games" && personalPerfect && store.statsConfig.source == .firestone {
            Button("公开对局") { personalPerfect = false }
          }
          controls
        }.zIndex(50)
      }
      if let issue = store.problem { Text(issue).foregroundStyle(FS.loss) }
      if community {
        BGCommunityPage(tab:tab,showSettings:$showSettings,showImport:$showImport,personal:$personalPerfect)
      } else if tab == "simulator" {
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
      .background {
        if selected.isEmpty && ["personal-heroes","your-stats","personal-rating","meta-cards","meta-comps","perfect-games","leaderboard"].contains(tab) { ModeArtwork().padding(.top,-8) }
        else { FS.background }
      }
      .task(id:scope) {
        refreshNotice = ""
        guard let key = scope else { return }
        while !Task.isCancelled {
          await loadLeaderboard(key)
          do { try await Task.sleep(for:.seconds(300)) } catch { return }
        }
      }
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
      if !["simulator", "bg-live"].contains(tab) {
        if tab == "your-stats" {
          FSFilterMenu(selection: $statsKind, options: ["英雄", "饰品"], width: 120)
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          FSFilterMenu(selection: $time, options: ["All time","Past 30 days","Past 7 days","Past 3 days"], width: 128)
        } else if tab == "personal-heroes" {
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          if hub.independent {
            Text("全部历史 · 不限分段").foregroundStyle(BGInk.light)
            Button { hub.reload() } label:{ Image(systemName:"arrow.clockwise") }.disabled(hub.busy)
          } else if scope != nil {
            FSFilterMenu(selection:$heroTime,options:["最新补丁","Past 7 days","Past 3 days"],width:157)
          } else {
            FSFilterMenu(selection:$time,options:["All time","Past 30 days","Past 7 days","Past 3 days"],width:145)
          }
          if !sharedHeroes && mode == "Battlegrounds" {
            MetaMultiFilterMenu(selection:$heroTribes,options:cardTribeOptions,width:158,menuWidth:210,emptyLabel:"不限随从类型")
          }
          if scope != nil {
            FSFilterMenu(selection:$heroRank,options:["不限分段","前 50%","前 25%","前 10%","前 1%"],width:157)
          }
        } else if tab == "meta-comps" {
          TextField("搜索流派…",text:$query).textFieldStyle(.plain).padding(6)
            .frame(width:210).background(Color.white.opacity(0.06)).border(FS.lineStrong)
        } else if tab == "meta-cards" {
          FSFilterMenu(selection: $patch, options: ["当前卡池","全部版本"], width: 140)
          FSFilterMenu(selection: $cardType, options: ["Minions", "Spells", "Timewarped cards"], width: 170)
          if cardType != "Spells" { MetaMultiFilterMenu(selection: $cardTribes, options: cardTribeOptions, width: 120, menuWidth: 210, emptyLabel: "不限随从类型") }
          MetaMultiFilterMenu(selection: Binding(get: { Set(cardTiers.map(String.init)) }, set: { cardTiers = Set($0.compactMap(Int.init)) }), options: cardTierOptions, width: 140, menuWidth: 160, emptyLabel: "不限等级")
          FSFilterMenu(selection: $turns, options: ["All turns"] + (1...10).map { "Turn \($0)" }, width: 115)
          FSFilterMenu(selection: $ranks, options: ["All ranks", "MMR (5700+)", "MMR (6700+)", "MMR (7800+)"], width: 150)
        } else if tab == "personal-rating" {
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          FSFilterMenu(selection: $time, options: ["All time","Past 30 days","Past 7 days","Past 3 days"], width: 128)
          FSFilterMenu(selection: $showEachMatch, options: ["Show each match", "Group per day"], width: 160)
        } else if tab == "leaderboard" {
          FSFilterMenu(selection: $mode, options: ["Battlegrounds", "Battlegrounds Duos"], width: 178)
          let regions = Set((store.external.leaderboard ?? []).compactMap(\.region))
          if !regions.isEmpty {
            FSFilterMenu(selection:$region,options:["All regions"]+regions.sorted(),width:130)
          }
        } else if tab == "perfect-games" {
          FSFilterMenu(selection: $heroesFilter, options: ["All heroes"] + Set(store.complete.filter(\.perfect).map { lib.bgName($0.hero) }).sorted(), width: 130)
          FSFilterMenu(selection: $tribe, options: ["All tribes"] + BGStore.tribes, width: 120)
          FSFilterMenu(selection: $cardsFilter, options: ["All cards"] + Set(store.complete.filter(\.perfect).flatMap { $0.cardsSeen().map(lib.bgName) }).sorted(), width: 130)
          if let comps = store.external.comps, !comps.isEmpty {
            FSFilterMenu(selection:$compsFilter, options:["所有流派"] + comps.map { $0.compositionTitle }, width:130)
          }
        } else if tab == "meta-quests" {
          FSFilterMenu(selection: $section, options: ["Quests", "Rewards"], width: 105)
        }
      } else {
        Text(tab == "simulator" ? "Simulator" : "Battlegrounds").font(FSFont.ui(17))
          .foregroundStyle(FS.accent)
      }
      Spacer()
      if tab == "personal-heroes" {
        Toggle("真实排名",isOn:$trueRank).toggleStyle(FirestoneSwitch(tint:BGInk.light))
          .help("按样本量修正平均位次。关闭后按原始平均位次排名。")
      }
      if ["meta-cards", "meta-quests", "leaderboard"].contains(tab)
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
  @State private var showAllResults = false
  var rating: some View {
    let rows = games
    let duo = mode == "Battlegrounds Duos"
    let latest = store.results.first { $0.duos == duo }?.ratingAfter
    let usesLive = store.live.map { $0.game.duos == duo } ?? (!duo && store.lobbyRating != nil)
    let score = usesLive ? store.currentRating : latest
    return VStack(alignment:.leading,spacing:10) {
      HStack(spacing:12) {
        BGCrown(duos:duo,width:34)
        Text("当前积分").foregroundStyle(FS.text)
        Text(score.map(String.init) ?? "–").font(FSFont.ui(20,weight:.bold)).foregroundStyle(FS.accent)
        Text(usesLive || latest == nil ? store.ratingStatus : "最近结算").foregroundStyle(FS.textDim)
        Spacer()
        Button(showAllResults ? "积分曲线" : "全部对局") { showAllResults.toggle() }
        Button("补录战绩") { showSettings = true }
      }
      if !showAllResults {
        BGRatingHistory(games:rows,byDay:showEachMatch == "Group per day",open:{ replay = $0 })
      } else {
      HStack(spacing:10) {
        Text("对局时间").frame(width:122,alignment:.leading)
        Text("英雄").frame(maxWidth:.infinity,alignment:.leading)
        ForEach(["排名","赛前","加减分","赛后"],id:\.self) { Text($0).frame(width:56) }
        Color.clear.frame(width:100,height:1)
      }.foregroundStyle(FS.textDim).padding(.horizontal,10)
      ScrollView {
        LazyVStack(spacing:3) {
          ForEach(rows) { g in
            HStack(spacing:10) {
              Text(g.start.formatted(date:.numeric,time:.shortened)).frame(width:122,alignment:.leading)
              BGPortrait(hero:g.hero,width:26)
              Text(lib.bgName(g.hero)).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
              Text(g.placement.map { "#\($0)" } ?? g.placementLabel).frame(width:56)
              HStack(spacing:2) { BGCrown(duos:g.duos,width:17); Text(g.ratingBefore.map(String.init) ?? "–") }.frame(width:60)
              Text(bgDelta(g.change)).foregroundStyle((g.change ?? 0) > 0 ? FS.win : ((g.change ?? 0) < 0 ? FS.loss : FS.textDim)).frame(width:56)
              Text(g.ratingAfter.map(String.init) ?? "–").foregroundStyle(FS.accent).frame(width:56)
              HStack(spacing:10) {
                Button("回放") { replay = g }
                Button("复制链接") {
                  NSPasteboard.general.clearContents()
                  NSPasteboard.general.setString("firestone://bg/\(g.id)",forType:.string)
                }
              }.disabled(g.rounds.isEmpty).frame(width:100).buttonStyle(.plain).foregroundStyle(FS.accent)
            }.padding(.horizontal,10).frame(height:40).background(FS.surface.opacity(0.55))
          }
          if rows.isEmpty { Text("暂无符合条件的对局").foregroundStyle(FS.textDim) }
        }
      }.frame(minHeight:100)
      }
    }.font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.textBright)
  }
  func stat(_ title:String, _ value:String) -> some View {
    VStack(spacing:6) {
      Text(title).font(FSFont.ui(13)).foregroundStyle(FS.text)
      Text(value).font(FSFont.ui(21,weight:.medium)).foregroundStyle(FS.accent)
    }.frame(maxWidth:210).frame(height:74).background(Color.white.opacity(0.045))
      .overlay(Rectangle().stroke(FS.accent.opacity(0.55)))
  }
  struct Row: Identifiable {
    let id: String, name: String
    var games: Int?
    var avg: Double?
    var values: [Double]
    var tribes: [BGTribeImpact]
    var change: Int?
    var tier: String
    var pickRate: Double? = nil
    var evidence:String?
    var localCount:Int?
  }
  private var rows: [Row] {
    let personal = tab == "your-stats"
    let grouped = Dictionary(grouping: games, by: { $0.hero })
    let imported = personal ? [] : metaRows
    let scale = BGHeroScale(imported)
    let ids = !personal && (scope != nil || sharedHeroes) ? imported.map(\.id) : Array(Set(grouped.keys).union(imported.map(\.id)))
    return ids.compactMap { id -> Row? in
      let ext = imported.first { $0.id == id }
      let name = lib.bgName(id) == id ? ext?.name ?? id : lib.bgName(id)
      let samples = grouped[id] ?? []
      let places = samples.compactMap(\.placement)
      let counts = (1...8).map { v in
        Double(places.filter { $0 == v }.count) * 100 / Double(max(places.count, 1))
      }
      let deltas = samples.compactMap(\.change)
      let avg = ext == nil ? bgAvg(places) : ext?.average
      let tribes = BGTribeImpact.best(imported: ext, samples: samples)
      if tribe != "All tribes" && !tribes.contains(where: { $0.tribe == tribe }) && samples.isEmpty {
        return nil
      }
      if !sharedHeroes && scope == nil && !heroTribes.isEmpty && samples.isEmpty && heroTribes.isDisjoint(with:tribes.map(\.tribe)) { return nil }
      let tier = ext == nil ? (avg == nil ? "Unranked" : "Local") : scale.grade(ext)
      return Row(
        id: id, name: name, games: ext == nil ? places.count : ext?.games, avg: avg,
        values: ext == nil ? counts : (ext?.distribution ?? []),
        tribes: tribes, change: deltas.isEmpty ? nil : deltas.reduce(0, +), tier: tier,
        pickRate: ext?.pickRate,evidence:sharedHeroes ? hub.bg(duo).detail(id) : nil,localCount:samples.isEmpty ? nil : samples.count)
    }.sorted { a, b in
      if personal && a.games != b.games { return (a.games ?? 0) > (b.games ?? 0) }
      return (a.avg ?? 99, a.name) < (b.avg ?? 99, b.name)
    }
  }
  private var trinketRows:[Row] {
    var history = [String:[BGGame]]()
    for game in games {
      for id in Set(game.rounds.flatMap { $0.friendlyEffects?.trinkets.map(\.card) ?? [] }) {
        history[id,default:[]].append(game)
      }
    }
    return history.map { id,list in
      let places = list.compactMap(\.placement)
      let values = (1...8).map { p in 100.0 * Double(places.filter { $0 == p }.count) / Double(list.count) }
      let deltas = list.compactMap(\.change)
      return Row(id:id,name:lib.bgName(id),games:list.count,avg:bgAvg(places),values:values,
                 tribes:[],change:deltas.isEmpty ? nil : deltas.reduce(0,+),tier:"")
    }.sorted { ($0.games ?? 0) > ($1.games ?? 0) }
  }
  var yourStats: some View {
    let seconds = games.reduce(0) { $0 + $1.duration }
    let best = games.compactMap(\.ratingAfter).max().map(String.init) ?? "–"
    let data = statsKind == "英雄" ? rows : trinketRows
    return VStack(spacing: 10) {
      HStack(spacing: 8) {
        stat("最高积分",best)
        stat("对战场数",String(games.count))
        stat("游戏时间","\(seconds/3600) 小时 \(seconds/60%60) 分")
        stat("净排名积分",bgDelta(games.contains { $0.change != nil } ? games.compactMap(\.change).reduce(0,+) : nil))
      }.padding(.top,6)
      if data.isEmpty {
        ModeEmptyState(arena:false,subtitle:statsKind == "英雄" ? "在酒馆战棋中完成对局以开启记录" : "本机战斗记录中暂无饰品")
      } else {
      HStack {
        Text(statsKind == "英雄" ? "英雄" : "饰品").frame(width: 226, alignment: .leading)
        Text("平均名次").frame(width: 115, alignment: .leading)
        Text("对战场数").frame(width: 100, alignment: .leading)
        Text("净排名积分").frame(width: 88, alignment: .leading)
        Text("排名分布").frame(maxWidth: .infinity, alignment: .leading)
      }.font(FSFont.ui(12)).foregroundStyle(FS.textDim).padding(.horizontal, 10).padding(.top, 8)
        FSPageScroll {
          LazyVStack(spacing: 2) {
            ForEach(data) { row in
              HStack {
                HStack(spacing: 8) {
                  if statsKind == "英雄" { BGPortrait(hero:row.id,width:34) }
                  else { BGPoolArt(id:row.id,url:BGTavernCard.imageURL(lib.bgOfficial[row.id]?.art),width:42,height:34) }
                  Text(row.name).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.accent)
                }.frame(width: 226, alignment: .leading)
                Text(bgNum(row.avg)).frame(width: 115, alignment: .leading)
                Text(row.games.map(String.init) ?? "–").frame(width: 100, alignment: .leading)
                Text(bgDelta(row.change)).foregroundStyle((row.change ?? 0) < 0 ? FS.loss : FS.win).frame(width: 88, alignment: .leading)
                BGDistribution(values: row.values).frame(maxWidth: .infinity)
              }.padding(.horizontal, 10).frame(height: 56).background(Color.white.opacity(0.06))
                .contentShape(Rectangle()).onTapGesture { if statsKind == "英雄" { selected = row.id } }
            }
          }
        }
      }
      Spacer(minLength: 0)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
  private func loadLeaderboard(_ key:BGHeroScope,force:Bool = false) async {
    if key.isLatest { await store.refreshHeroes(duo:key.duo,age:force ? 0 : 300) }
    else { await rankings.load(key,force:force) }
  }
  var heroes: some View {
    BGHeroLeaderboard(rows:rows,source:boardSource,refreshing:refreshing,refresh:scope.map { key in
      {
        let previous = boardData?.updated
        Task {
          await loadLeaderboard(key,force:true)
          guard key == scope, let data = boardData else { return }
          let result = data.updated == nil ? "已获取" : (previous == data.updated ? "数据未变" : "已更新")
          refreshNotice = result + " · 核对于 " + data.fetched.formatted(date:.omitted,time:.shortened)
        }
        return ()
      }
    },select:{ selected = $0 },search:$heroSearch,sort:$heroSort,ascending:$heroAscending)
  }
  var heroDetail: some View {
    let meta = metaRows.first { $0.id == selected }
    return BGHeroProfile(id:selected, samples:games.filter { $0.hero == selected },
      meta:meta, source:boardSource, back:{ selected = "" },
      watch:{ game in store.focusGame = game.id; replay = game }).id(selected)
  }
  var perfectGames: some View {
    let core = store.external.comps?.first { $0.compositionTitle == compsFilter }?.cards ?? []
    let list = games.filter { g in
      g.perfect && (heroesFilter == "All heroes" || lib.bgName(g.hero) == heroesFilter)
        && (cardsFilter == "All cards" || g.cardsSeen().contains { lib.bgName($0) == cardsFilter })
        && (compsFilter == "所有流派" || (!core.isEmpty && Set(core).isSubset(of:g.last.map(\.card))))
    }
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
              BGCrown(duos:g.duos,width:24)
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
    let list=(store.external.comps ?? []).filter { query.isEmpty || $0.matchesComposition(query) }
    return VStack(spacing: 8) {
      HStack(spacing: 20) {
        VStack(alignment: .leading, spacing: 4) {
          Text("战棋流派").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
          Text("与对局浮窗共用流派和核心卡牌。").foregroundStyle(FS.textDim)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.white.opacity(0.05)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
        VStack(alignment: .leading, spacing: 4) {
          Text("最近阵容").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
          Text("本机已结算 " + String(games.count) + " 局").foregroundStyle(FS.textDim)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.white.opacity(0.05)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
      }
      HStack {
        Text("流派").frame(maxWidth: .infinity, alignment: .leading)
        Text("评级").frame(width: 70); Text("难度").frame(width: 90)
        Text("核心卡牌").frame(width: 260); Text("补充卡牌").frame(maxWidth: .infinity, alignment: .leading)
      }.padding(.horizontal, 12).padding(.vertical, 8)
      FSPageScroll {
        LazyVStack(alignment: .leading, spacing: 4) {
          if list.isEmpty && !query.isEmpty { Text("无匹配流派").foregroundStyle(FS.textDim).padding(20) }
          if query.isEmpty {
            ForEach(games.prefix(6)) { g in
              Button { replay = g } label: {
                HStack(spacing:10) {
                  BGPortrait(hero:g.hero,width:32)
                  Text(lib.bgName(g.hero)).frame(width:125,alignment:.leading)
                  Text(g.placementLabel)
                  BGLineup(units:g.last,size:34)
                  Spacer()
                  Text(bgDelta(g.change)+" 分")
                  Text("观看 ›").foregroundStyle(FS.accent)
                }.padding(8).background(FS.surface.opacity(0.6))
              }.buttonStyle(.plain)
            }
          }
          ForEach(list) { item in
            let cards = lib.compositionCards(item)
            HStack(spacing: 10) {
              Text(item.compositionTitle).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.accent).frame(maxWidth: .infinity, alignment: .leading)
              Text((item.tier ?? "-")).frame(width: 70)
              Text(item.compositionDifficulty).frame(width: 90)
              Text(cards.core.isEmpty ? "暂无已核实卡牌" : cards.core.map(lib.bgName).joined(separator: "、")).font(FSFont.ui(11)).foregroundStyle(FS.textDim).frame(width: 260, alignment: .leading)
              Text(cards.addons.map(lib.bgName).joined(separator:"、")).font(FSFont.ui(11)).foregroundStyle(FS.textDim).frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 12).padding(.vertical, 8).background(Color.white.opacity(0.04))
          }
        }
      }
    }
  }


  @ViewBuilder var statistics: some View {
    if tab == "meta-cards" {
      BGCardCatalogView(query:query, tribes:cardType == "Spells" ? [] : cardTribes,
        tiers:cardTiers, patch:patch, cardType:cardType, duos:mode == "Battlegrounds Duos",
        external:includeMeta && turns == "All turns" && region == "All regions" && tribe == "All tribes" ? store.external : BGImport(),games:games,turns:turns)
    } else {
      BGTable(
        tab: tab, category: section, query: query, sort: sort, games: games,
        external: tab == "leaderboard" || includeMeta ? store.external : BGImport(),
        region:region,duos:mode == "Battlegrounds Duos")
    }
  }
}
