import Foundation
import SwiftUI

/// Read-only aggregate feeds. Personal games are never sent or accepted here.
enum BGStatsFeed {
  static let standard = "https://static.zerotoheroes.com/api/bgs/hero-stats/mmr-100/last-patch/overview-from-hourly.gz.json"
  static let limit = 8 * 1024 * 1024
  enum Source: String, Codable, CaseIterable {
    case firestone = "Firestone"
    case custom = "自定义 API"
    case file = "手动导入"
    case local = "仅本机战绩"
  }
  struct Config: Codable, Equatable {
    var source: Source = .firestone
    var address = ""
    var url: URL? {
      guard source == .firestone || source == .custom,
            let url = URL(string:source == .firestone ? BGStatsFeed.standard : address),
            url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
            url.user == nil, url.password == nil, url.fragment == nil else { return nil }
      return url
    }
  }
  struct Snapshot: Codable {
    let config: Config
    let fetched: Date
    let updated: Date?
    var stats: BGImport
    var cutoffs:[Int:Int]?
    var cardFetched:Date?
    var label: String {
      let title = config.source == .firestone ? "Firestone · mmr-100 · last-patch" : config.url?.host ?? "API"
      return title + (updated == nil ? " · 获取于 " : " · 更新于 ") +
        (updated ?? fetched).formatted(date:.abbreviated,time:.shortened)
    }
  }
  private struct Response: Decodable {
    struct Rank: Decodable { let rank:Int; let percentage:Double }
    struct Tribe: Decodable { let tribe:Int; let impactAveragePosition:Double?; let dataPoints, dataPointsOnMissingTribe:Int? }
    struct Turn: Decodable {
      let turn:Int
      let winrate, averageStats:Double?
    }
    struct Hero: Decodable {
      let combatWinrate, warbandStats:[Turn]?
      let heroCardId:String
      let dataPoints, totalOffered, totalPicked:Int
      let averagePosition:Double
      let conservativePositionEstimate:Double?
      let placementDistribution:[Rank]
      let tribeStats:[Tribe]?
    }
    let lastUpdateDate:String
    struct Cutoff:Decodable { let percentile, mmr:Int }
    let mmrPercentiles:[Cutoff]?
    let heroStats:[Hero]
    let dataPoints:Int
  }
  private struct CardResponse: Decodable {
    struct Card: Decodable {
      let cardId:String
      let totalPlayed:Int
      let averagePlacement:Double?
      let averagePlacementOther:Double?
    }
    let cardStats:[Card]
    let lastUpdateDate:String
    let dataPoints:Int
  }
  static let tribes = [11:"Undead",14:"Murlocs",15:"Demons",17:"Mechs",18:"Elementals",
                               20:"Beasts",23:"Pirates",24:"Dragons",43:"Quilboar",92:"Naga",126:"Aberrations"]
  enum Failure: Error { case invalid, unavailable, older }
  static func decode(_ data:Data, config:Config, now:Date = Date()) throws -> Snapshot {
    guard data.count <= limit, config.url != nil else { throw Failure.invalid }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    var stats:BGImport
    var date:Date?
    var cutoffs = [Int:Int]()
    if config.source == .firestone {
      let raw = try decoder.decode(Response.self,from:data)
      for item in raw.mmrPercentiles ?? [] { cutoffs[item.percentile] = item.mmr }
      let iso = ISO8601DateFormatter()
      iso.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
      date = iso.date(from:raw.lastUpdateDate) ?? ISO8601DateFormatter().date(from:raw.lastUpdateDate)
      guard date != nil, raw.dataPoints > 0 else { throw Failure.invalid }
      let rows = try raw.heroStats.map { row -> BGImport.Stat in
        func points(_ entries:[Response.Turn]?, _ field: KeyPath<Response.Turn,Double?>, maxValue:Double) -> [Int:Double] {
          var result = [Int:Double]()
          for entry in entries ?? [] where (1...100).contains(entry.turn) {
            guard let v = entry[keyPath:field], (0...maxValue).contains(v) else { continue }
            result[entry.turn] = v
          }
          return result
        }
        let ranks = row.placementDistribution.sorted { $0.rank < $1.rank }
        guard ranks.map(\.rank) == Array(1...8), (1...1_000_000_000).contains(row.dataPoints) else { throw Failure.invalid }
        let effects = row.tribeStats?.compactMap { entry -> BGTribeImpact? in
          guard let name = tribes[entry.tribe] else { return nil }
          if let n = entry.dataPoints, let absent = entry.dataPointsOnMissingTribe,
             n <= row.dataPoints / 20 || absent <= n / 20 { return nil }
          return BGTribeImpact(tribe:name,impactAveragePosition:entry.impactAveragePosition,observations:entry.dataPoints)
        }
        return .init(id:row.heroCardId,games:row.dataPoints,average:row.averagePosition,
          distribution:ranks.map(\.percentage),tribeStats:effects,
          totalOffered:row.totalOffered,totalPicked:row.totalPicked,
          conservative:row.conservativePositionEstimate,
          combatByTurn:points(row.combatWinrate,\.winrate,maxValue:100),
          strengthByTurn:points(row.warbandStats,\.averageStats,maxValue:1e12))
      }
      guard rows.reduce(0, { $0 + ($1.games ?? 0) }) == raw.dataPoints else { throw Failure.invalid }
      stats = BGImport(heroes:rows)
    } else {
      stats = try decoder.decode(BGImport.self,from:data)
      guard stats.games == nil, stats.opponents == nil, stats.seasonStart == nil else { throw Failure.invalid }
    }
    let groups = [stats.heroes,stats.cards,stats.quests,stats.rewards,stats.comps,stats.leaderboard].compactMap { $0 }
    guard !groups.isEmpty else { throw Failure.invalid }
    for rows in groups {
      guard !rows.isEmpty, Set(rows.map(\.id)).count == rows.count else { throw Failure.invalid }
      for row in rows {
        guard !row.id.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, row.id.count <= 150,
              (0...1_000_000_000).contains(row.games ?? 0), (0...100).contains(row.pickRate ?? 0),
              (0...1_000_000).contains(row.rating ?? 0), (row.rank ?? 1) > 0,
              (0...1_000_000_000).contains(row.totalOffered ?? 0),
              (0...(row.totalOffered ?? 0)).contains(row.totalPicked ?? 0)
        else { throw Failure.invalid }
        if let d = row.distribution {
          guard d.count == 8, d.allSatisfy({ (0...100).contains($0) }),
                abs(d.reduce(0,+) - 100) < 1 else { throw Failure.invalid }
        }
      }
    }
    if var heroes = stats.heroes {
      for i in heroes.indices {
        guard heroes[i].duos != true, (1...8).contains(heroes[i].average ?? 1),
              heroes[i].games != 0, heroes[i].average != nil || heroes[i].pickRate != nil ||
              heroes[i].totalPicked != nil || heroes[i].distribution != nil || heroes[i].tier != nil
        else { throw Failure.invalid }
        if let n = heroes[i].totalOffered, n > 0, let picked = heroes[i].totalPicked {
          heroes[i].pickRate = 100 * Double(picked) / Double(n)
        }
      }
      stats.heroes = heroes
    }
    return Snapshot(config:config,fetched:now,updated:date,stats:stats,cutoffs:cutoffs)
  }

  static func fetch(_ config:Config) async throws -> Snapshot {
    guard let url = config.url, FirestoneAccess.permits(url) else { throw Failure.invalid }
    let options = URLSessionConfiguration.ephemeral
    options.httpShouldSetCookies = false
    options.urlCredentialStorage = nil
    options.timeoutIntervalForResource = 50
    let client = URLSession(configuration:options)
    defer { client.invalidateAndCancel() }
    var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:35)
    request.setValue("application/json",forHTTPHeaderField:"Accept")
    let (stream,response) = try await client.bytes(for:request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
          http.url?.scheme == "https", http.expectedContentLength <= limit else { throw Failure.unavailable }
    var data = Data()
    for try await byte in stream {
      guard data.count < limit else { throw Failure.invalid }
      data.append(byte)
    }
    var snapshot = try decode(data,config:config)
    if config.source == .firestone,
       let cu = URL(string: url.absoluteString.replacingOccurrences(of:"/hero-stats/", with:"/card-stats/")) {
      var cr = URLRequest(url:cu,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
      cr.setValue("application/json",forHTTPHeaderField:"Accept")
      if let (stream, response) = try? await client.bytes(for:cr),
         let http = response as? HTTPURLResponse, http.statusCode == 200 {
        var cd = Data()
        var ok = true
        do { for try await byte in stream { guard cd.count < limit else { ok = false; break }; cd.append(byte) } }
        catch { ok = false }
        if ok, let cards = try? JSONDecoder().decode(CardResponse.self, from:cd), !cards.cardStats.isEmpty {
          snapshot.cardFetched = Date()
          snapshot.stats.cards = cards.cardStats.compactMap { c -> BGImport.Stat? in
            guard c.totalPlayed > 0, let average = c.averagePlacement, (1...8).contains(average) else { return nil }
            let impact = c.averagePlacementOther.flatMap { (1...8).contains($0) ? $0 - average : nil }
            return BGImport.Stat(id:c.cardId, games:c.totalPlayed, average:c.averagePlacement, impact:impact)
          }
        }
      }
    }
    return snapshot
  }
}

struct BGStatsSettings: View {
  @ObservedObject var store: BGStore
  @State private var draft = BGStatsFeed.Config()
  var body: some View {
    VStack(alignment:.leading,spacing:12) {
      Text("战棋数据来源").font(.headline)
      Text("本机 · 已结算 \(store.results.count) 局，其中 \(store.complete.count) 局有名次")
      Text("本机日志持续记录，统计接口仅读取汇总数据，不上传对局。").font(.caption)
      Picker("选将与环境统计",selection:$draft.source) {
        ForEach(BGStatsFeed.Source.allCases,id:\.self) { Text($0.rawValue).tag($0) }
      }
      if draft.source == .custom {
        TextField("https://…",text:$draft.address).textFieldStyle(.roundedBorder)
        Text("使用公开 HTTPS 地址，按 BGImport 格式返回 JSON。请勿填写密钥。").font(.caption)
      } else if draft.source == .firestone {
        Text("Firestone · 最新补丁 · 英雄榜与选将每 5 分钟检查，卡牌每 6 小时检查").font(.caption)
      }
      Divider()
      Text(store.statsLabel).font(.callout)
      if !store.statsError.isEmpty { Text(store.statsError).foregroundStyle(.orange).font(.caption) }
      HStack {
        Spacer()
        Button(store.fetchingStats ? "更新中…" : (draft.url == nil ? "应用" : "应用并更新")) {
          Task { await store.refreshStats(draft) }
        }.disabled(store.fetchingStats || (draft.source == .custom && draft.url == nil))
      }
    }.padding(18).frame(width:425).onAppear { draft = store.statsConfig }
  }
}
