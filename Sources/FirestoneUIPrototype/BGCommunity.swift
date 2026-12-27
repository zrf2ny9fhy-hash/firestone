import SwiftUI

// Public records stay outside the local game database and cloud sync.
struct BGHighlight: Identifiable {
  let id: String
  let date: Date
  let hero: String
  let rating: Int
  let tribes: [String]
  let comp: String?
  let board: [BGUnit]
  var url: URL? {
    guard UUID(uuidString:id) != nil else { return nil }
    return URL(string:"https://replays.firestoneapp.com/?reviewId="+id)
  }
}

enum BGCommunityFeed: String, CaseIterable {
  case solo, duo, perfect, strats
  var url:URL {
    let path: String
    switch self {
    case .solo: path = "api/bgs/leaderboards/global.gz.json"
    case .duo: path = "api/bgs/duo/leaderboards/global.gz.json"
    case .perfect: path = "api/bgs/bgs-perfect-games.json"
    case .strats: path = "hearthstone/data/battlegrounds-strategies/bgs-comps-strategies.gz.json"
    }
    return URL(string:"https://static.zerotoheroes.com/"+path)!
  }
  struct Batch {
    var rows = [BGImport.Stat]()
    var games = [BGHighlight]()
    var updated:Date?
  }
  private struct Ranking: Decodable {
    struct Region: Decodable {
      struct Entry:Decodable { let accountId:String; let rank,rating:Int }
      let region:String
      let entries:[Entry]
    }
    let leaderboards:[Region]
    let lastUpdate:String
  }
  private struct Advice:Decodable {
    struct Card:Decodable { let cardId:String; let status:String? }
    struct Tip:Decodable { let language, tip,author:String? }
    let compId,name:String
    struct Patch:Decodable {
      let text:String
      init(from decoder:Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let str = try? value.decode(String.self) { text = str }
        else { text = String(try value.decode(Int.self)) }
      }
    }
    let difficulty,powerLevel:String?
    let patchNumber:Patch?
    let cards:[Card]
    let tips:[Tip]?
  }
  private struct Review:Decodable {
    struct Stats:Decodable {
      struct History:Decodable {
        struct Minion: Decodable {
          struct Tags: Decodable { let ATK,HEALTH,PREMIUM,TAUNT,DIVINE_SHIELD,TECH_LEVEL:Int? }
          let cardID:String
          let tags:Tags
        }
        let board:[Minion]
      }
      let boardHistory:[History]
    }
    let reviewId,playerCardId,playerRank:String?
    let creationTimestamp:Int64?
    let bgsAvailableTribes:[Int]?
    let bgsCompArchetype:String?
    let postMatchStats:Stats?
  }
  func decode(_ data:Data) throws -> Batch {
    let decoder = JSONDecoder()
    var batch = Batch()
    var seen = Set<String>()
    switch self {
    case .solo,.duo:
      let rankings = try decoder.decode(Ranking.self,from:data)
      let iso = ISO8601DateFormatter()
      iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
      batch.updated = iso.date(from:rankings.lastUpdate) ?? ISO8601DateFormatter().date(from:rankings.lastUpdate)
      for region in rankings.leaderboards {
        for (i,entry) in region.entries.enumerated() where !entry.accountId.isEmpty && entry.rank > 0 {
          let key = rawValue+"-"+region.region+"-"+String(i)
          batch.rows.append(.init(id:key,name:entry.accountId,rating:entry.rating,region:region.region,duos:self == .duo,rank:entry.rank))
        }
      }
    case .strats:
      for item in try decoder.decode([Advice].self,from:data) {
        let id = item.compId.trimmingCharacters(in:.whitespacesAndNewlines)
        let cards = item.cards.filter { !$0.cardId.isEmpty && $0.cardId != "#N/A" }
        let core = cards.filter { $0.status == "CORE" }.map(\.cardId)
        guard !id.isEmpty, !item.name.isEmpty, !core.isEmpty, seen.insert(id).inserted else { continue }
        let tip = item.tips?.first { $0.language == "zhCN" } ?? item.tips?.first
        var row = BGImport.Stat(id:id,name:item.name,tier:item.powerLevel,strategy:tip?.tip,cards:core)
        row.addons = cards.filter { $0.status == "ADDON" }.map(\.cardId)
        row.difficulty = item.difficulty
        row.author = tip?.author
        row.patch = item.patchNumber?.text
        batch.rows.append(row)
      }
    case .perfect:
      for r in try decoder.decode([Review].self,from:data) {
        guard let id = r.reviewId, UUID(uuidString:id) != nil, let rating = r.playerRank.flatMap(Int.init),
              let time = r.creationTimestamp, let hero = r.playerCardId, !hero.isEmpty, seen.insert(id).inserted else { continue }
        let units:[BGUnit] = (r.postMatchStats?.boardHistory.last?.board ?? []).prefix(7).enumerated().compactMap { i,m in
          guard let attack = m.tags.ATK, let health = m.tags.HEALTH else { return nil }
          var u = BGUnit(id:i,card:m.cardID,attack:attack,health:health,tier:m.tags.TECH_LEVEL ?? 1)
          u.golden = m.tags.PREMIUM == 1
          u.taunt = m.tags.TAUNT == 1
          u.shield = m.tags.DIVINE_SHIELD == 1
          return u
        }
        batch.games.append(BGHighlight(id:id,date:Date(timeIntervalSince1970:Double(time)/1000),hero:hero,rating:rating,
          tribes:(r.bgsAvailableTribes ?? []).compactMap { BGStatsFeed.tribes[$0] },comp:r.bgsCompArchetype,board:units))
      }
      batch.games.sort { $0.date > $1.date }
    }
    guard !batch.rows.isEmpty || !batch.games.isEmpty else { throw BGStatsFeed.Failure.invalid }
    return batch
  }

  // One independent cache per channel. A failing service never clears the others.
  func read(refresh:Bool) async throws -> (Batch,Bool) {
    var result = try await CommunityCache.read(url:url,key:rawValue,refresh:refresh,decode:decode)
    if result.0.updated == nil { result.0.updated = CommunityCache.modified(rawValue) }
    return result
  }
}

enum CommunityCache {
  private static let root = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("FirestoneUIPrototype/community")
  static func modified(_ key:String) -> Date? {
    try? root.appendingPathComponent(key+".json").resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
  }
  static func read<T>(url:URL,key:String,refresh:Bool,decode:(Data)throws->T) async throws -> (T,Bool) {
    guard FirestoneAccess.permits(url) else { throw URLError(.noPermissionsToReadFile) }
    let file = root.appendingPathComponent(key+".json")
    let modified = try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
    func cached() -> T? {
      guard let data = try? Data(contentsOf:file), data.count <= BGStatsFeed.limit, let value = try? decode(data) else { return nil }

      return value
    }
    if !refresh, let modified, Date().timeIntervalSince(modified) < 3600, let value = cached() { return (value,false) }
    do {
      let (data,response):(Data,URLResponse)
      if url.host == "static.zerotoheroes.com", url.path.hasPrefix("/api/") {
        (data,response) = try await FirestoneFeed.shared.read(url,force:refresh)
      } else {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 50
        let session = URLSession(configuration:config)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:35)
        do {
          (data,response) = try await session.data(for:request)
        } catch let problem as URLError where [.timedOut,.networkConnectionLost].contains(problem.code) {
          try Task.checkCancellation()
          (data,response) = try await session.data(for:request)
        }
      }
      try Task.checkCancellation()
      guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            http.url?.scheme == "https", data.count <= BGStatsFeed.limit else { throw BGStatsFeed.Failure.unavailable }
      let value = try decode(data)
      try? FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
      try? data.write(to:file,options:.atomic)
      return (value,false)
    } catch {
      try Task.checkCancellation()
      if let old = cached() { return (old,true) }
      throw error
    }
  }
}

@MainActor final class BGCommunity:ObservableObject {
  static let shared = BGCommunity()
  @Published private(set) var results = [BGCommunityFeed:BGCommunityFeed.Batch]()
  @Published private(set) var loading = Set<BGCommunityFeed>()
  @Published private(set) var failed = Set<BGCommunityFeed>()
  private var fetched = [BGCommunityFeed:Date]()
  func load(_ feed:BGCommunityFeed,refresh:Bool = false) async {
    guard !loading.contains(feed), refresh || Date().timeIntervalSince(fetched[feed] ?? .distantPast) >= 3600 else { return }
    loading.insert(feed)
    defer { loading.remove(feed) }
    do {
      let (value,stale) = try await Task.detached(priority:.utility) { try await feed.read(refresh:refresh) }.value
      results[feed] = value
      if stale { failed.insert(feed) }
      else { failed.remove(feed); fetched[feed] = Date() }
    } catch { failed.insert(feed) }
  }
}

struct BGCommunityPage:View {
  let tab:String
  @Binding var showSettings:Bool
  @Binding var showImport:Bool
  @Binding var personal:Bool
  @ObservedObject private var source = BGCommunity.shared
  @EnvironmentObject private var lib:ReferenceLibraryBackend
  @State private var mode = "酒馆战棋"
  @State private var region = "欧洲"
  @State private var hero = "所有英雄"
  @State private var ranks = "所有分段"
  @State private var comp = "所有流派"
  @State private var tribes = Set<String>()
  @State private var query = ""
  @State private var difficulty = "全部难度"
  @State private var power = "全部评级"
  @State private var sort = "评级"
  @State private var ascending = true
  @State private var expanded:String?
  @State private var copied:String?
  private let regions = ["欧洲":"EU","美洲":"US","亚太":"AP","中国":"CN"]
  private var feed:BGCommunityFeed {
    if tab == "meta-comps" { return .strats }
    if tab == "perfect-games" { return .perfect }
    return mode == "酒馆战棋" ? .solo : .duo
  }
  private var rows:[BGImport.Stat] { source.results[feed]?.rows ?? [] }
  private var highlights:[BGHighlight] { source.results[.perfect]?.games ?? [] }
  private var names:[String:String] {
    Dictionary(uniqueKeysWithValues:(source.results[.strats]?.rows ?? []).map { ($0.id, $0.compositionTitle) })
  }
  @ViewBuilder private var controls:some View {
    switch feed {
    case .solo,.duo:
      FSFilterMenu(selection:$mode,options:["酒馆战棋","双打战棋"],width:166)
      FSFilterMenu(selection:$region,options:["欧洲","美洲","亚太","中国"],width:154)
      search("搜索玩家…")
    case .perfect:
      let map = names
      let options = Set(highlights.compactMap { $0.comp.map { map[$0] ?? BGCompositionText.title(id:$0) } }).sorted()
      FSFilterMenu(selection:$hero,options:["所有英雄"]+Set(highlights.map {lib.bgName($0.hero)}).sorted(),width:175)
      MetaMultiFilterMenu(selection:$tribes,options:BGStore.tribes.sorted().map { MetaMultiFilterOption(id:$0,label:$0,icon:BGHeroArtStore.tribeImage($0)) },width:160,menuWidth:210,emptyLabel:"所有种族")
      FSFilterMenu(selection:$ranks,options:["所有分段","5700+","6700+","7800+","9000+"],width:160)
      FSFilterMenu(selection:$comp,options:["所有流派"]+options,width:210)
    case .strats:
      FSFilterMenu(selection:$power,options:["全部评级"]+Set(rows.compactMap(\.tier)).sorted(),width:148)
      FSFilterMenu(selection:$difficulty,options:["全部难度","简单","中等","困难"],width:156)
      search("搜索流派或卡牌…")
    }
  }
  private func search(_ placeholder:String) -> some View {
    HStack {
      Image(systemName:"magnifyingglass")
      TextField(placeholder,text:$query).textFieldStyle(.plain)
      if !query.isEmpty { Button {query=""} label: {Image(systemName:"xmark.circle.fill")} }
    }.padding(7).frame(width:207).background(Color.black.opacity(0.2)).border(FS.lineStrong)
  }
  var body:some View {
    VStack(spacing:8) {
      HStack(spacing:12) {
        controls
        Spacer()
        if feed == .perfect { Button("本机战绩") { personal = true } }
        Button { showImport = true } label: { Image(systemName:"square.and.arrow.down") }.help("导入数据")
        Button { showSettings = true } label: { Image(systemName:"gearshape") }.help("数据源设置")
        if source.loading.contains(feed) { ProgressView().controlSize(.small) }
        if source.failed.contains(feed) { Text(source.results[feed] == nil ? "加载失败" : "更新失败，显示缓存").foregroundStyle(FS.loss) }
        if let date = source.results[feed]?.updated {
          Text("Firestone · "+date.formatted(date:.abbreviated,time:.shortened)).foregroundStyle(FS.textDim)
        }
        Button { Task { await source.load(feed,refresh:true) } } label: { Image(systemName:"arrow.clockwise") }
          .disabled(source.loading.contains(feed)).help("刷新公开数据")
      }.buttonStyle(.plain).zIndex(30)
      if source.results[feed] == nil {
        VStack(spacing:12) {
          if source.failed.contains(feed) { Text("暂时无法读取公开数据，请稍后刷新。") }
          else { ProgressView(); Text("正在加载…") }
        }.foregroundStyle(FS.textDim).frame(maxWidth:.infinity,maxHeight:.infinity)
      } else if feed == .perfect {
        games
      } else if feed == .strats {
        strategies
      } else {
        BGTable(tab:"leaderboard",category:"",query:query,sort:"",games:[],
                external:BGImport(leaderboard:rows),region:regions[region] ?? "EU",duos:feed == .duo)
      }
    }
    .task(id:feed) {
      let channel = feed
      if channel == .perfect {
        async let strategies:Void = source.load(.strats)
        await source.load(channel)
        await strategies
      } else { await source.load(channel) }
    }
  }
  private var games:some View {
    let map = names
    let threshold = Int(ranks.dropLast()) ?? 0
    let list = highlights.filter { game in
      game.rating >= threshold && (hero == "所有英雄" || lib.bgName(game.hero) == hero)
        && tribes.isSubset(of:game.tribes)
        && (comp == "所有流派" || game.comp.map { map[$0] ?? BGCompositionText.title(id:$0) } == comp)
    }
    let groups = Dictionary(grouping:list) { Calendar.current.startOfDay(for:$0.date) }
    return FSPageScroll {
      LazyVStack(alignment:.leading,spacing:4) {
        if list.isEmpty { Text("没有符合筛选条件的精彩对局").padding(15) }
        ForEach(groups.keys.sorted(by:>),id:\.self) { date in
          Text(date.formatted(date:.long,time:.omitted)).font(FSFont.ui(18)).foregroundStyle(FS.accent).padding(.vertical,8)
          ForEach(groups[date] ?? []) { game in
            gameRow(game,title:game.comp.map { map[$0] ?? BGCompositionText.title(id:$0) } ?? "–")
          }
        }
      }
    }
  }
  private func gameRow(_ game:BGHighlight,title:String) -> some View {
    HStack(spacing:12) {
      BGRatingMedal(score:game.rating,duos:false)
      BGPortrait(hero:game.hero,width:34).help(lib.bgName(game.hero))
      Text("完胜").foregroundStyle(FS.accent)
      Divider()
      HStack(spacing:-5) {
        ForEach(game.tribes,id:\.self) { tribe in
          if let image = BGHeroArtStore.tribeImage(tribe) {
            Image(nsImage:image).resizable().scaledToFill().frame(width:28,height:28).clipShape(Circle()).help(tribe)
          }
        }
      }.frame(width:128)
      Divider()
      Text(title).frame(width:164).lineLimit(2)
      BGLineup(units:game.board,size:40,replay:true)
      Spacer()
      if let url = game.url {
        Button { NSWorkspace.shared.open(url) } label: { Label("观看",systemImage:"play.rectangle") }
        Divider()
        Button {
          NSPasteboard.general.clearContents()
          if NSPasteboard.general.setString(url.absoluteString,forType:.string) { copied=game.id }
        } label: { Label(copied == game.id ? "已复制" : "复制链接",systemImage:"doc.on.doc") }
      }
    }.buttonStyle(.plain).padding(.horizontal,15).frame(height:61)
      .background(LinearGradient(colors:[FS.win.opacity(0.14),Color.white.opacity(0.035)],startPoint:.leading,endPoint:.trailing))
      .overlay(alignment:.leading) { Rectangle().fill(FS.win).frame(width:4) }
  }
  private func level(_ row:BGImport.Stat)->String {
    row.compositionDifficulty
  }
  private func sortHeader(_ title:String)->some View {
    Button(title + (sort == title ? (ascending ? " ▴" : " ▾") : " ↕")) {
      if sort == title { ascending.toggle() } else { sort=title;ascending=true }
    }.buttonStyle(.plain).frame(width:82)
  }
  private func weight(_ row:BGImport.Stat)->Int {
    let values = sort == "评级" ? ["S","A","B","C","D"] : ["简单","中等","困难"]
    return values.firstIndex(of:sort == "评级" ? row.tier ?? "" : level(row)) ?? 10
  }
  private func matchesCard(_ row:BGImport.Stat) -> Bool {
    let cards = lib.compositionCards(row)
    return (cards.core + cards.addons).contains { lib.bgName($0).localizedCaseInsensitiveContains(query) }
  }
  private var strategies:some View {
    let list = rows.filter { r in
      (power == "全部评级" || power == r.tier) && (difficulty == "全部难度" || difficulty == level(r)) &&
        (query.isEmpty || r.matchesComposition(query)
        || matchesCard(r))
    }.sorted { a,b in
      let l = weight(a), r = weight(b)
      return l == r ? a.id < b.id : (ascending ? l < r : l > r)
    }
    return VStack(spacing:8) {
      HStack(spacing:18) {
        VStack(alignment:.leading,spacing:8) {
          Text("流派攻略").foregroundStyle(FS.accent).font(FSFont.ui(17,weight:.bold))
          Text("点击流派查看攻略，悬停卡牌查看效果。")
        }.padding(18).frame(width:405,alignment:.leading).border(FS.lineStrong)
        VStack(spacing:8) {
          Text(Set(rows.compactMap(\.author)).sorted().joined(separator:" · ")).foregroundStyle(FS.accent).font(FSFont.ui(17,weight:.bold))
          Text(Set(rows.compactMap(\.patch)).sorted().joined(separator:" · "))
        }.padding(18).frame(width:288).border(FS.lineStrong)
      }.padding(.vertical,15)
      HStack(spacing:12) {
        Text("流派").frame(width:175)
        sortHeader("评级"); sortHeader("难度")
        Text("核心卡牌").frame(width:330)
        Text("补充卡牌").frame(maxWidth:.infinity)
      }.padding(10)
      FSPageScroll {
        LazyVStack(alignment:.leading,spacing:5) {
          if list.isEmpty { Text("无匹配流派").padding(12) }
          ForEach(list) { row in
            let cards = lib.compositionCards(row)
            Button { expanded = expanded == row.id ? nil : row.id } label: {
              HStack(spacing:12) {
                Text(row.compositionTitle).foregroundStyle(FS.accent).frame(width:175,alignment:.leading)
                Text(row.tier ?? "–").frame(width:82).foregroundStyle(FS.textBright)
                Text(level(row)).foregroundStyle(row.difficulty == "Hard" ? FS.loss : row.difficulty == "Easy" ? FS.win : FS.accent).frame(width:82)
                pieces(cards.core).frame(width:330,alignment:.leading)
                pieces(cards.addons).frame(maxWidth:.infinity,alignment:.leading)
              }.padding(10).background(Color.white.opacity(expanded == row.id ? 0.12 : 0.055)).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if expanded == row.id {
              if cards.incomplete { Text("已隐藏未在当前战棋卡池核实的卡牌").foregroundStyle(FS.textDim) }
              BGCompositionGuide(entry:row).id(row.id).textSelection(.enabled).padding(16)
            }
          }
        }
      }
    }
  }
  private func pieces(_ ids:[String])->some View {
    HStack(spacing:3) {
      ForEach(Array(ids.enumerated()),id:\.element) { i,id in
        Group {
          if let card = lib.minions.first(where:{$0.id == id}) {
            BGPiece(unit:BGUnit(card,id:i),size:48)
          } else { BGMinionCircle(cardID:id,size:47) }
        }.help(lib.bgName(id)+"\n"+refPlainText(lib.bgText(id,fallback:OfficialCardCatalog.shared.byID[id]?.text)))
      }
    }
  }
}
