import SwiftUI

// The desktop leaderboard has its own population. Do not overwrite the
// separate hero-selection / live-overlay feed when a user changes a filter.
struct BGHeroScope: Equatable {
  var duo:Bool
  var percentile:Int
  var period:String

  init(duo:Bool, rank:String, time:String) {
    self.duo = duo
    percentile = Self.groups[rank] ?? 100
    period = time == "Past 3 days" ? "past-three" : time == "Past 7 days" ? "past-seven" : "last-patch"
  }
  static let groups = ["不限分段":100,"前 50%":50,"前 25%":25,"前 10%":10,"前 1%":1]
  var isLatest:Bool { percentile == 100 && period == "last-patch" }
  var url:URL {
    let mode = duo ? "duo/" : ""
    return URL(string:"https://static.zerotoheroes.com/api/bgs/\(mode)hero-stats/mmr-\(percentile)/\(period)/overview-from-hourly.gz.json")!
  }
  var cache:URL {
    let name = "hero-board-\(duo ? "duo" : "solo")-\(percentile)-\(period).json"
    return ReferenceLibraryCache.directoryURL.appendingPathComponent(name)
  }
  func fetch() async throws -> BGStatsFeed.Snapshot {
    guard FirestoneAccess.battlegrounds.enabled else { throw BGStatsFeed.Failure.unavailable }
    let request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:35)
    let session = URLSession(configuration:.ephemeral)
    defer { session.invalidateAndCancel() }
    let (data,response) = try await session.data(for:request)
    guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https" else {
      throw BGStatsFeed.Failure.unavailable
    }
    return try BGStatsFeed.decode(data,config:.init())
  }
  static func adjusted(_ rows:[BGImport.Stat], conservative:Bool, tribes:Set<String>) -> [BGImport.Stat] {
    rows.compactMap { raw in
      guard (raw.games ?? 0) >= 30 else { return nil }
      var result = raw
      if conservative { result.average = raw.conservative ?? raw.average }
      if !tribes.isEmpty && tribes.count < BGStatsFeed.tribes.count {
        let effects = (raw.tribeStats ?? []).filter { tribes.contains($0.tribe) }
        guard !effects.isEmpty else { return nil }
        result.tribeStats = effects
        let modifier = effects.compactMap(\.impactAveragePosition).reduce(0,+)
        result.average = result.average.map { $0 + modifier }
        if let n = raw.games { result.games = min(n,effects.compactMap(\.observations).reduce(0,+)) }
      }
      return result
    }
  }
}

@MainActor final class BattlegroundsHeroesBackend:ObservableObject {
  @Published private(set) var scope:BGHeroScope?
  @Published private(set) var data:BGStatsFeed.Snapshot?
  @Published private(set) var issue = ""
  @Published private(set) var loading = false
  private var generation = 0
  func load(_ key:BGHeroScope?, force:Bool = false) async {
    generation += 1
    let current = generation
    issue = ""
    loading = false
    if data != nil && scope != key { data = nil }
    scope = key
    guard let key else { return }
    if let bytes = try? Data(contentsOf:key.cache),
       let cached = try? JSONDecoder().decode(BGStatsFeed.Snapshot.self,from:bytes) {
      data = cached
      if !force, Date().timeIntervalSince(cached.fetched) < 300 { return }
    }
    loading = true
    defer { if generation == current { loading = false } }
    do {
      let fresh = try await key.fetch()
      try Task.checkCancellation()
      guard current == generation else { return }
      if let prior = data?.updated, let next = fresh.updated, next < prior { throw BGStatsFeed.Failure.older }
      data = fresh
      try JSONEncoder().encode(fresh).write(to:key.cache,options:.atomic)
    } catch {
      if current == generation && !Task.isCancelled {
        issue = data == nil ? "未能获取此分段的统计" : "刷新失败，显示已缓存的数据"
      }
    }
  }
}
