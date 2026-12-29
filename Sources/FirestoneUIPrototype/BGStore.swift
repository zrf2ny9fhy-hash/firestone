import SQLite3
import SwiftUI

// Each snapshot contains ordered warbands, players, combat outcomes and attack
// traces. One atomic upsert per match also supports replay after a restart.
final class BGDatabase {
  private var db: OpaquePointer?
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  private var failure: NSError {
    NSError(
      domain: "Battlegrounds", code: 1,
      userInfo: [
        NSLocalizedDescriptionKey: db.map { String(cString: sqlite3_errmsg($0)) }
          ?? "Database unavailable"
      ])
  }
  init(url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard sqlite3_open(url.path, &db) == SQLITE_OK else { throw failure }
    sqlite3_busy_timeout(db, 2000)
    guard
      sqlite3_exec(
        db,
        """
        CREATE TABLE IF NOT EXISTS bg_games(
          id TEXT PRIMARY KEY, started REAL NOT NULL, mode TEXT NOT NULL, hero TEXT NOT NULL,
          placement INTEGER, mmr_before INTEGER, mmr_after INTEGER, ended INTEGER, snapshot BLOB NOT NULL);
        CREATE INDEX IF NOT EXISTS bg_start ON bg_games(started DESC);
        """, nil, nil, nil) == SQLITE_OK
    else { throw failure }
  }
  deinit { sqlite3_close(db) }
  func save(_ game: BGGame) throws {
    var st: OpaquePointer?
    defer { sqlite3_finalize(st) }
    guard
      sqlite3_prepare_v2(
        db, "INSERT OR REPLACE INTO bg_games VALUES(?,?,?,?,?,?,?,?,?)", -1, &st, nil) == SQLITE_OK
    else { throw failure }
    sqlite3_bind_text(st, 1, game.id, -1, transient)
    sqlite3_bind_double(st, 2, game.start.timeIntervalSince1970)
    sqlite3_bind_text(st, 3, game.mode, -1, transient)
    sqlite3_bind_text(st, 4, game.hero, -1, transient)
    for (i, x) in [game.placement, game.before, game.after].enumerated() {
      if let x { sqlite3_bind_int64(st, Int32(i + 5), Int64(x)) }
    }
    sqlite3_bind_int(st, 8, game.ended ? 1 : 0)
    let data = try JSONEncoder().encode(game)
    _ = data.withUnsafeBytes {
      sqlite3_bind_blob(st, 9, $0.baseAddress, Int32(data.count), transient)
    }
    guard sqlite3_step(st) == SQLITE_DONE else { throw failure }
  }
  func read() throws -> [BGGame] {
    var st: OpaquePointer?
    defer { sqlite3_finalize(st) }
    guard
      sqlite3_prepare_v2(db, "SELECT snapshot FROM bg_games ORDER BY started DESC", -1, &st, nil)
        == SQLITE_OK
    else { throw failure }
    var list = [BGGame]()
    while true {
      let result = sqlite3_step(st)
      if result == SQLITE_DONE { return list }
      guard result == SQLITE_ROW, let blob = sqlite3_column_blob(st, 0) else { throw failure }
      list.append(
        try JSONDecoder().decode(
          BGGame.self, from: Data(bytes: blob, count: Int(sqlite3_column_bytes(st, 0)))))
    }
  }
}

struct BGTribeImpact: Codable, Identifiable {
  let tribe: String
  let impactAveragePosition: Double?
  var observations: Int?
  var id: String { tribe }
  var improvement: Double { max(0, -(impactAveragePosition ?? 0)) }

  func fraction(maximum: Double) -> Double {
    maximum > 0 ? min(1, improvement / maximum) : 0
  }

  static func best(imported: BGImport.Stat?, samples: [BGGame]) -> [Self] {
    if let values = imported?.tribeStats, !values.isEmpty {
      return topThree(values)
    }
    if let names = imported?.tribes, !names.isEmpty {
      var seen = Set<String>()
      return names.filter { seen.insert($0).inserted }.prefix(3).map {
        Self(tribe: $0, impactAveragePosition: nil)
      }
    }
    // Treat an unobserved lobby as unknown, not as a lobby missing every tribe.
    let known = samples.filter { !$0.tribes.isEmpty && $0.placement != nil }
    guard let baseline = bgAvg(known.compactMap(\.placement)) else { return [] }
    var places = [String: [Int]]()
    var order = [String]()
    for game in known {
      guard let place = game.placement else { continue }
      var seen = Set<String>()
      for name in game.tribes where seen.insert(name).inserted {
        if places[name] == nil { order.append(name) }
        places[name, default: []].append(place)
      }
    }
    let values = order.map { name in
      let ranks = places[name] ?? []
      let delta = ranks.count < known.count ? bgAvg(ranks).map { $0 - baseline } : nil
      return Self(tribe: name, impactAveragePosition: delta)
    }
    // Preserve the observed icons until we have a comparison for this hero.
    return values.allSatisfy { $0.impactAveragePosition == nil } ? Array(values.prefix(3)) : topThree(values)
  }

  private static func topThree(_ values: [Self]) -> [Self] {
    var seen = Set<String>()
    let sorted = values.filter { $0.improvement > 0 }.sorted { $0.improvement > $1.improvement }
    return Array(sorted.filter { seen.insert($0.id).inserted }.prefix(3))
  }
}

struct BGImport: Codable {
  struct Stat: Codable, Identifiable {
    var id: String
    var name: String?
    var games: Int?
    var average: Double?
    var impact: Double?
    var tier: String?
    var distribution: [Double]?
    var tribes: [String]?
    var tribeStats: [BGTribeImpact]?
    var strategy: String?
    var achievements: [String]?
    var rating: Int?
    var cards: [String]?
    var pickRate: Double?
    var totalOffered: Int?
    var totalPicked: Int?
    var region: String?
    var duos: Bool?
    var rank: Int?
    var addons: [String]?
    var difficulty, author, patch: String?
    var conservative: Double?
    var combatByTurn: [Int:Double]?
    var strengthByTurn: [Int:Double]?
  }
  var heroes: [Stat]?, cards: [Stat]?, quests: [Stat]?, rewards: [Stat]?, comps: [Stat]?,
    leaderboard: [Stat]?
  var opponents: [String: Int]?
  var seasonStart: Date?
  var games: [BGGame]?
}

@MainActor final class BGStore: ObservableObject {
  static let shared = BGStore()
  @Published private(set) var games = [BGGame]()
  @Published private(set) var live: BGFrame?
  @Published private(set) var external = BGImport()
  @Published private(set) var statsConfig = BGStatsFeed.Config()
  @Published private(set) var statsLabel = "本机战绩"
  @Published private(set) var statsError = ""
  @Published private(set) var fetchingStats = false
  private var imported = BGImport()
  private var snapshot: BGStatsFeed.Snapshot?
  @Published private var duoSnapshot:BGStatsFeed.Snapshot?
  @Published private var heroIssues = [Bool:String]()
  @Published private(set) var heroRequests = Set<Bool>()
  private var pickRefreshID:String?
  private var sourceGeneration = 0
  private var adjustedHeroes = [Bool:(Date,[BGImport.Stat])]()
  func sourcesChanged() {
    sourceGeneration += 1
    heroRequests.removeAll()
    adjustedHeroes.removeAll()
    heroIssues.removeAll()
    useStats()
    if let game = live?.game, !game.ended, !game.offers.isEmpty, game.rounds.isEmpty {
      Task { await self.refreshHeroes(duo:game.duos) }
    }
  }
  private var overrideSolo:BGStatsFeed.Snapshot?
  private let heroFixtures:Bool
  var firestoneHeroes:Bool {
    IndependentStats.shared.uses(.battlegrounds) || ((FirestoneAccess.battlegrounds.enabled || heroFixtures) && statsConfig.source == .firestone)
  }
  func heroSnapshot(duo:Bool) -> BGStatsFeed.Snapshot? {
    guard firestoneHeroes else { return nil }
    let result = duo ? duoSnapshot : (statsConfig.source != .firestone ? overrideSolo : snapshot)
    guard let result, result.config.source == .firestone,
          heroFixtures || FirestoneFeed.recent(result.updated ?? .distantPast) else { return nil }
    return result
  }
  func heroIssue(duo:Bool) -> String { heroIssues[duo] ?? "" }
  func usingFallback(duo:Bool) -> Bool {
    IndependentStats.shared.independent || (IndependentStats.shared.uses(.battlegrounds) && heroSnapshot(duo:duo) == nil)
  }
  func selectionStats(duo:Bool) -> [BGImport.Stat] {
    if usingFallback(duo:duo) { return IndependentStats.shared.heroes(duo) }
    guard firestoneHeroes else { return duo ? [] : external.heroes ?? [] }
    guard let latest = heroSnapshot(duo:duo) else { return [] }
    if let hit = adjustedHeroes[duo], hit.0 == latest.fetched { return hit.1 }
    let rows = BGHeroScope.adjusted(latest.stats.heroes ?? [],conservative:true,tribes:[])
    adjustedHeroes[duo] = (latest.fetched,rows)
    return rows
  }
  func recommendationSource(duo:Bool) -> String? {
    IndependentStats.shared.independent || firestoneHeroes ? selectionLabel(duo:duo) : nil
  }
  func selectionLabel(duo:Bool) -> String {
    if usingFallback(duo:duo) {
      let reason = firestoneHeroes ? (heroRequests.contains(duo) ? "加载中 · " : "备用 · ") : ""
      return reason + IndependentStats.shared.bg(duo).label + (duo ? " · 双人" : " · 单人")
    }
    guard firestoneHeroes else { return duo ? "双打 · 本机战绩" : statsLabel }
    let date = heroSnapshot(duo:duo).map { ($0.updated ?? $0.fetched).formatted(date:.numeric,time:.shortened) }
    return "Firestone · " + (duo ? "双打" : "单人") + " · 最新补丁 · 不限分段 · " +
      (date ?? "暂无统计") + " " + heroIssue(duo:duo)
  }
  private var duoFile:URL { root.appendingPathComponent("bg-stats-duos.json") }

  func refreshHeroes(duo:Bool, age:TimeInterval = 300,
      fetch:(BGHeroScope) async throws -> BGStatsFeed.Snapshot = { try await $0.fetch() }) async {
    guard IndependentStats.shared.legacy, firestoneHeroes, !heroRequests.contains(duo),
          Date().timeIntervalSince(heroSnapshot(duo:duo)?.fetched ?? .distantPast) >= age else { return }
    let generation = sourceGeneration
    heroRequests.insert(duo)
    defer { if generation == sourceGeneration { heroRequests.remove(duo) } }
    do {
      let next = try await fetch(BGHeroScope(duo:duo,rank:"不限分段",time:"最新补丁"))
      guard generation == sourceGeneration, firestoneHeroes, !Task.isCancelled, next.config.source == .firestone else { return }
      if let prior = heroSnapshot(duo:duo) {
        guard (next.updated ?? next.fetched) >= (prior.updated ?? prior.fetched) else { throw BGStatsFeed.Failure.older }
      }
      if !duo && statsConfig.source != .firestone { overrideSolo = next; heroIssues[duo] = nil; objectWillChange.send(); return }
      let file = duo ? duoFile : cacheFile
      let bytes = try await Task.detached(priority:.utility) { try JSONEncoder().encode(next) }.value
      guard generation == sourceGeneration, !Task.isCancelled else { return }
      try? bytes.write(to:file,options:.atomic)
      if duo { duoSnapshot = next }
      else { snapshot = next; useStats() }
      heroIssues[duo] = nil
    } catch {
      if generation == sourceGeneration && !Task.isCancelled {
        heroIssues[duo] = heroSnapshot(duo:duo) == nil ? "获取失败" : "更新失败，显示缓存"
      }
    }
  }
  private var scheduler: Task<Void,Never>?
  private var configFile: URL { root.appendingPathComponent("bg-stats-source.json") }
  private var cacheFile: URL { root.appendingPathComponent("bg-stats-cache.json") }

  private func useStats() {
    if statsConfig.source == .firestone && !firestoneHeroes { external = BGImport(); statsLabel = FirestoneAccess.pending; return }
    switch statsConfig.source {
    case .file: external = imported; statsLabel = "手动导入 · battlegrounds.json"
    case .local: external = BGImport(); statsLabel = "本机战绩"
    case .firestone, .custom:
      if let value = snapshot, value.config == statsConfig,
         statsConfig.source != .firestone || heroFixtures || FirestoneFeed.recent(value.updated ?? .distantPast) {
        external = value.stats
        // Keep imported categories unless a live aggregate is available.
        if statsConfig.source == .firestone {
          var base = imported
          base.heroes = value.stats.heroes
          external = base
        }
        statsLabel = value.label
      } else {
        external = BGImport()
        statsLabel = "暂无网络统计"
      }
    }
  }

  func startStats() {
    guard scheduler == nil else { return }
    scheduler = Task { [weak self] in
      while !Task.isCancelled {
        // Firestone heroes load when opening the leaderboard or picking a hero.
        // Never poll both modes or refresh a hidden card feed during a battle.
        if let self, IndependentStats.shared.source(.battlegrounds) == .legacy,
           self.statsConfig.source == .custom, self.statsConfig.url != nil,
           self.snapshot?.config != self.statsConfig || Date().timeIntervalSince(self.snapshot?.fetched ?? .distantPast) >= 21600 {
          await self.refreshStats(self.statsConfig)
        }
        do { try await Task.sleep(for:.seconds(300)) } catch { return }
      }
    }
  }

  func refreshStats(_ config: BGStatsFeed.Config,
                    fetch:(BGStatsFeed.Config) async throws -> BGStatsFeed.Snapshot = BGStatsFeed.fetch) async {
    guard !fetchingStats else { return }
    if config.source == .firestone && !FirestoneAccess.battlegrounds.enabled { statsError = FirestoneAccess.pending; return }
    fetchingStats = true
    defer { fetchingStats = false }
    let prior = statsConfig
    let generation = sourceGeneration
    do {
      var choice = config
      if choice.source != .custom { choice.address = "" }
      if choice.source == .firestone || choice.source == .custom {
        let value = try await fetch(choice)
        guard generation == sourceGeneration, prior == statsConfig, value.config == choice else { return }
        if snapshot?.config == choice, let last = snapshot?.updated, let next = value.updated, next < last {
          throw BGStatsFeed.Failure.older
        }
        if choice.source == .firestone && !FirestoneAccess.battlegrounds.enabled { return }
        try JSONEncoder().encode(value).write(to:cacheFile,options:.atomic)
        snapshot = value
      }
      try JSONEncoder().encode(choice).write(to:configFile,options:.atomic)
      statsConfig = choice
      if choice.source == .firestone { heroIssues[false] = nil }
      statsError = ""
      useStats()
    } catch {
      guard generation == sourceGeneration else { return }
      statsError = "更新失败，继续使用上方数据。请检查网络、接口地址及格式。"
    }
  }

  @Published private(set) var odds = BGForecast()
  @Published private(set) var lobbyRating: Int?
  @Published private(set) var ratingStatus = "等待大厅分数"
  private var sampledAt = Date.distantPast
  private var pendingSettlement: String?
  private var lastScene = ""
  private var lobbyEntered = Date.distantPast
  var currentRating: Int? {
    if let g = live?.game { return g.ratingAfter ?? g.ratingBefore }
    return lobbyRating ?? results.first?.ratingAfter
  }
  func ratingUnavailable(_ message:String) {
    if message != ratingStatus { ratingStatus = message }
  }

  func lobbyScore(_ value:Int, now:Date = Date()) {
    // After a concession the client can show the lobby rating while LoadingScreen
    // still reports GAMEPLAY. pendingSettlement proves we are waiting for that score.
    guard (lastScene == "BACON" || pendingSettlement != nil), (0...30000).contains(value) else { return }
    if value != lobbyRating { lobbyRating = value }
    ratingUnavailable("大厅已识别")
    sampledAt = now
    guard let id = pendingSettlement, var game = games.first(where:{ $0.id == id && $0.ended }),
          game.after == nil, games.first?.id == id,
          now.timeIntervalSince(lobbyEntered) >= 0.65,
          (-5...900).contains(now.timeIntervalSince(game.start.addingTimeInterval(Double(game.duration)))) else { return }
    if let before = game.before {
      guard abs(value-before) <= 600 else { return }
      if value == before && now.timeIntervalSince(lobbyEntered) < 6 { return }
      if let delta = game.resultDelta, value != before+delta { return }
    }
    game.after = value
    if game.before == nil,let delta = game.resultDelta,(0...30000).contains(value-delta) {
      game.before = value-delta
    }
    record(game)
    pendingSettlement = nil
  }

  func settle(_ sample:BGRatingReading,gameID:String) {
    guard var game = games.first(where:{ $0.id == gameID && $0.ended }),
          gameID == live?.game.id || (lastScene == "BACON" && pendingSettlement == gameID) else { return }
    // A stable, centered result card supersedes a live leaderboard snapshot.
    if game.manualPlace != true, let p = sample.place, (1...(game.duos ? 4 : 8)).contains(p) {
      game.placement = p
      game.resultScreenPlace = true
      game.finalPlaceConfirmed = true
    }
    if game.before == nil, let after = game.after, sample.score == after, let change = sample.delta,
       (-600...600).contains(change), (0...30000).contains(after-change) {
      game.before = after-change
      game.resultDelta = change
    } else if game.after == nil, let delta = sample.delta, (-600...600).contains(delta) {
      if let before = game.before {
        if (0...30000).contains(before+delta), sample.score == nil || sample.score == before || sample.score == before+delta {
          game.resultDelta = delta
          game.after = before+delta
        }
      } else {
        game.resultDelta = delta
        if let score = sample.score, score >= 0, (0...30000).contains(score-delta) {
          game.before = score-delta
          game.after = score
        }
      }
    } else if game.after == nil, game.before == nil, let score = sample.score, (0...30000).contains(score) {
      game.after = score
      if let change = game.resultDelta, (0...30000).contains(score-change) { game.before = score-change }
    } else if game.after == nil, let score = sample.score, let before = game.before,
              score != before, abs(score-before) <= 600 {
      game.after = score
    }
    record(game)
    if game.after != nil { ratingUnavailable("结算已识别") }
  }
  @Published var problem: String?
  @Published var focusGame: String?
  @Published var shopHighlights = Set<String>()
  @Published var pinned = Set<String>() {
    didSet { UserDefaults.standard.set(Array(pinned), forKey: "bgPins") }
  }
  @Published var overlays = UserDefaults.standard.object(forKey: "bgHUD") as? Bool ?? true {
    didSet { UserDefaults.standard.set(overlays, forKey: "bgHUD") }
  }
  private var db: BGDatabase?
  private var simulation: Task<Void, Never>?
  private var recentKey = ""
  private struct CombatInput: Equatable {
    let me: Int
    let tribes: [String]
    let rival: Int
    let firstFriendly: Int?
    let friendlyReserve, enemyReserve: BGReserve?
    let mine, theirs: [BGUnit]
    let friendly, enemy: BGSideEffects?
    let players: [BGPlayer]
    let cap: Int
    let anomalies: [String]
    init(_ g: BGGame, _ r: BGRound) {
      me = g.me
      tribes = g.tribes
      rival = r.rival
      firstFriendly = r.firstFriendly
      friendlyReserve = r.friendlyReserve
      enemyReserve = r.enemyReserve
      mine = r.mine
      theirs = r.theirs
      friendly = r.friendlyEffects
      enemy = r.enemyEffects
      players = r.players.sorted { $0.id < $1.id }
      cap = r.cap
      anomalies = r.anomalies ?? []
    }
  }
  private var recentInput: CombatInput?
  private var settlementVisibleID: String?

  // The server can end a game long before the client finishes combat playback.
  // Only dismiss the final forecast on the rating screen, never on rank alone.
  func observeSettlement(gameID:String) {
    guard let frame = live, frame.game.id == gameID, frame.game.ended else { return }
    settlementVisibleID = gameID
  }

  func overlayOdds(for frame:BGFrame, onlyRecruit:Bool, hideRecruit:Bool) -> BGForecast? {
    let game = frame.game
    if game.ended {
      guard game.id != settlementVisibleID, !onlyRecruit,
            let round = game.rounds.last, round.id == frame.turn else { return nil }
      if recentKey == game.id + "-" + String(round.id), odds.count > 0 { return odds }
      if let saved = round.forecast, saved.count > 0 { return saved }
      return nil
    }
    guard !(frame.showingCombat ? onlyRecruit : hideRecruit) else { return nil }
    return game.rounds.isEmpty ? BGForecast() : odds
  }

  func resetSimulation() {
    simulation?.cancel()
    recentKey = ""
    recentInput = nil
    odds = BGForecast()
  }
  func reloadHistory() throws {
    guard let db else { throw CocoaError(.fileReadUnknown) }
    var rows = try db.read()
    let merged = Set(rows.flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
    rows.removeAll { merged.contains($0.id) }
    games = rows
  }
  private(set) var combatAt = Date.distantPast
  private let root: URL
  var results: [BGGame] { games.filter(\.hasResult) }
  var complete: [BGGame] { games.filter { $0.ended && $0.placement != nil } }
  var selected: BGGame? { games.first { $0.id == focusGame } ?? live?.game ?? games.first }
  nonisolated static let tribes = [
    "Beasts", "Demons", "Dragons", "Elementals", "Mechs", "Murlocs", "Naga", "Pirates", "Quilboar",
    "Undead", "Aberrations",
  ]
  nonisolated static func tribe(_ race: String) -> String {
    [
      "ABERRATION": "Aberrations", "BEAST": "Beasts", "PET": "Beasts", "MECHANICAL": "Mechs",
      "MECH": "Mechs", "NAGA": "Naga", "UNDEAD": "Undead", "QUILBOAR": "Quilboar",
      "DRAGON": "Dragons", "MURLOC": "Murlocs", "ELEMENTAL": "Elementals", "DEMON": "Demons",
      "PIRATE": "Pirates",
    ][race] ?? race.capitalized
  }
  init(root: URL = ReferenceLibraryCache.directoryURL,heroFixtures:Bool = false) {
    // Only the offline test store uses injected snapshots. HTTP gates stay closed.
    self.heroFixtures = heroFixtures && SettingsWindow.isDiagnostic
    self.root = root
    pinned = Set(UserDefaults.standard.stringArray(forKey: "bgPins") ?? [])
    do {
      db = try BGDatabase(url: root.appendingPathComponent("battlegrounds.sqlite"))
      games = try db?.read() ?? []
      let merged = Set(games.flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
      games.removeAll { merged.contains($0.id) }
      if let recent = games.first, recent.ended, recent.after == nil,
         (0...900).contains(Date().timeIntervalSince(recent.start)-Double(recent.duration)) {
        pendingSettlement = recent.id
      }
      let file = root.appendingPathComponent("battlegrounds.json")
      if FileManager.default.fileExists(atPath: file.path) { try load(file, copy: false) }
    } catch { problem = error.localizedDescription }
    let decoder = JSONDecoder()
    if let config = try? decoder.decode(BGStatsFeed.Config.self,from:Data(contentsOf:configFile)) {
      statsConfig = config
    }
    snapshot = try? decoder.decode(BGStatsFeed.Snapshot.self,from:Data(contentsOf:cacheFile))
    // Older caches were fixed to the top 50%. Never relabel those rows as all ranks.
    if snapshot?.config.source == .firestone && snapshot?.cutoffs == nil { snapshot = nil }
    duoSnapshot = try? decoder.decode(BGStatsFeed.Snapshot.self,from:Data(contentsOf:duoFile))
    useStats()
  }
  func load(_ url: URL, copy: Bool = true) throws {
    let bytes = try Data(contentsOf: url)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let value = try decoder.decode(BGImport.self, from: bytes)
    guard
      [value.heroes, value.cards, value.quests, value.rewards, value.comps, value.leaderboard]
        .contains(where: { $0 != nil }) || value.games != nil || value.seasonStart != nil
        || value.opponents != nil
    else { throw CocoaError(.fileReadCorruptFile) }
    if copy {
      try bytes.write(to: root.appendingPathComponent("battlegrounds.json"), options: .atomic)
    }
    imported = value
    if copy {
      let manual = BGStatsFeed.Config(source:.file)
      try JSONEncoder().encode(manual).write(to:configFile,options:.atomic)
      statsConfig = manual
      statsError = ""
    }
    useStats()
    for game in value.games ?? [] where !games.contains(where: { $0.id == game.id }) {
      record(game)
    }
  }
  func record(_ input: BGGame) {
    var game = input
    if game.clientBuild == nil {
      game.clientBuild = games.first(where:{ $0.id == input.id })?.clientBuild ?? DraftBook.clientBuild(at:game.start)
    }
    guard !game.id.isEmpty, game.mode.hasPrefix("GT_BATTLEGROUNDS"), let db else { return }
    if let old = games.first(where: { $0.id == game.id }), old == game { return }
    do {
      try db.save(game)
      var updated = games.filter { $0.id != game.id && game.segments?.contains($0.id) != true }
      updated.insert(game, at: updated.firstIndex { $0.start < game.start } ?? updated.count)
      games = updated
      if live?.game.id == game.id { live?.game = game }
    } catch { problem = error.localizedDescription }
  }
  func merge(_ input: BGGame) -> BGGame {
    var g = input
    if let old = games.first(where: { $0.id != g.id && g.resumes($0) &&
      (!$0.ended || $0.segments?.contains(g.id) == true) }),
      (g.lastTurn ?? 0) > 0 || old.lastTurn == 0 || old.reconnectRound != nil {
      g.appendTo(old)
    }
    if let old = games.first(where: { $0.id == g.id }) {
      if g.tribes.isEmpty { g.tribes = old.tribes }
      if old.ended && !g.ended { return old }
      g.reconnectRound = old.reconnectRound ?? g.reconnectRound
      if let turn = old.lastTurn { g.lastTurn = max(turn,g.lastTurn ?? 0) }
      if g.players.isEmpty { g.players = old.players }
      if g.hero.isEmpty { g.hero = old.hero }
      if g.offers.isEmpty { g.offers = old.offers }
      if g.seed == nil || g.seed == 0 { g.seed = old.seed }
      for i in g.rounds.indices {
        let r = g.rounds[i]
        guard let previous = old.rounds.first(where: { $0.id == r.id && $0.rival == r.rival }) else { continue }
        if CombatInput(g,r) == CombatInput(old,previous) {
          g.rounds[i].forecast = previous.forecast ?? r.forecast
        } else { g.rounds[i].forecast = nil }
        if r.hud == nil { g.rounds[i].hud = previous.hud }
      }
      g.before = old.before ?? g.before
      g.after = old.after ?? g.after
      g.resultDelta = old.resultDelta ?? g.resultDelta
      g.conceded = old.conceded ?? g.conceded
      if let ids = old.segments, ids.count > (g.segments?.count ?? 0) { g.segments = ids }
      g.region = old.region
      if old.ended && old.placement != nil && (old.manualPlace == true || old.resultScreenPlace == true || g.finalPlaceConfirmed != true) {
        g.placement = old.placement
        g.manualPlace = old.manualPlace
        g.resultScreenPlace = old.resultScreenPlace
        g.finalPlaceConfirmed = old.finalPlaceConfirmed
      }
    }
    return g
  }
  func recoverConcession(_ evidence:BGGame) {
    guard evidence.ended, evidence.conceded == true,
          var saved = games.first(where:{ $0.id == evidence.id }),
          !saved.ended, saved.segments == evidence.segments, saved.manualPlace != true else { return }
    saved.conceded = true
    saved.ended = true
    saved.duration = evidence.duration
    saved.placement = evidence.placement
    saved.finalPlaceConfirmed = evidence.finalPlaceConfirmed
    saved.lastTurn = max(saved.lastTurn ?? 0,evidence.lastTurn ?? 0)
    record(saved)
    if saved.after == nil, games.first?.id == saved.id,
       (-5...900).contains(Date().timeIntervalSince(saved.start)-Double(saved.duration)) {
      pendingSettlement = saved.id
    }
  }
  func markReconnect(gameID:String, round:Int) {
    guard var game = live?.game, game.id == gameID else { return }
    game.reconnectRound = round
    record(game)
  }

  func saveForecast(_ result:BGForecast,gameID:String,round:Int) {
    guard result.count > 0, var game = games.first(where: { $0.id == gameID }),
          let index = game.rounds.firstIndex(where: { $0.id == round }) else { return }
    game.rounds[index].forecast = result
    record(game)
  }

  func setLiveTribes(_ tribes:[String],gameID:String) {
    guard var frame = live, frame.game.id == gameID, !frame.game.ended else { return }
    frame.game.tribes = tribes
    update(LiveSnapshot(scene:"GAMEPLAY",battleground:frame))
  }
  func update(_ snapshot: LiveSnapshot) {
    let now = Date()
    if snapshot.scene == "BACON", lastScene != "BACON" {
      lobbyRating = nil
      sampledAt = .distantPast
      lobbyEntered = now
      ratingUnavailable("正在识别大厅分数")
    }
    if !["BACON","GAMEPLAY","GAMEPLAY_LOADING","LOADING"].contains(snapshot.scene) {
      lobbyRating = nil
      sampledAt = .distantPast
    }
    lastScene = snapshot.scene
    for g in snapshot.bgCompleted {
      let game = merge(g)
      record(game)
      if game.after == nil, games.first?.id == game.id { pendingSettlement = game.id }
    }
    guard var frame = snapshot.battleground, snapshot.scene == "GAMEPLAY" else {
      if live != nil {
        live = nil
        simulation?.cancel()
        recentKey = ""
        odds = BGForecast()
      }
      return
    }
    frame.game = merge(frame.game)
    if frame.game.ended { pendingSettlement = frame.game.after == nil ? frame.game.id : nil }
    else {
      if let pending = pendingSettlement, let score = lobbyRating, let prior = games.first,
         prior.id == pending, prior.duos == frame.game.duos, sampledAt >= lobbyEntered,
         prior.before == score, prior.resultDelta == nil, frame.game.start > sampledAt {
        var closed = prior
        closed.after = score
        record(closed)
      }
      pendingSettlement = nil
      if frame.game.before == nil, let rating = lobbyRating,
         (-2...600).contains(frame.game.start.timeIntervalSince(sampledAt)),
         now.timeIntervalSince(frame.game.start) < 120 {
        frame.game.before = rating
      }
      if frame.game.before == nil, let prior = games.first(where: { $0.id != frame.game.id }),
         prior.ended, prior.duos == frame.game.duos, let score = prior.ratingAfter,
         prior.id.split(separator:"-").first == frame.game.id.split(separator:"-").first,
         (0...600).contains(frame.game.start.timeIntervalSince(prior.start)-Double(prior.duration)) {
        frame.game.before = score
      }
    }
    // Client animation may replay a low turn while the new snapshot is loading.
    if let last = live, last.game.id == frame.game.id {
      if let turn = frame.animationTurn, turn < last.visibleTurn { frame.animationTurn = nil }
      frame.turn = max(frame.turn,last.visibleTurn)
      if frame.segmentID != last.segmentID && frame.turn < last.turn { frame.animationTurn = nil }
    }
    if let turn = frame.animationTurn {
      let minimum = max(frame.game.reconnectRound ?? 0,(frame.game.lastTurn ?? 0)-1)
      if turn < minimum { frame.animationTurn = nil }
    }
    frame.turn = max(frame.turn,frame.game.lastTurn ?? 0)
    if frame.counters["TAVERN_SPELLS_PLAYED_THIS_GAME"] == nil,
       let saved = frame.game.spellsByTurn, !saved.isEmpty {
      frame.counters["TAVERN_CASTS"] = saved.values.reduce(0) { $0+$1.count }
    }
    let g = frame.game
    if scheduler != nil, !g.ended, !g.offers.isEmpty, g.rounds.isEmpty, pickRefreshID != g.id {
      pickRefreshID = g.id
      Task { await self.refreshHeroes(duo:g.duos) }
    }
    let tracking = live?.game.id == g.id
    if settlementVisibleID != nil && settlementVisibleID != g.id { settlementVisibleID = nil }
    if !tracking && !shopHighlights.isEmpty { shopHighlights.removeAll() }
    if frame != live { live = frame; record(g) }
    else if g.rounds.isEmpty || (g.ended && recentKey.isEmpty) { return }
    let settings = SettingsCenterBackend.shared
    guard settings.flag("bgsEnableSimulation") else { return }
    // Keep the last fight running through WON/LOST and COMPLETE. A short
    // fight and its result can also arrive together in a single feed poll.
    guard let r = g.rounds.last, !g.ended || (tracking && r.id == frame.turn) else {
      resetSimulation()
      return
    }
    let key = g.id + "-" + String(r.id)
    let current = CombatInput(g,r)
    guard recentKey != key || recentInput != current else { return }
    recentInput = current
    recentKey = key
    combatAt = Date()
    simulation?.cancel()
    if let saved = r.forecast, saved.count > 0 {
      odds = saved
      return
    }
    odds = BGForecast()
    let budget = BGLiveBudget.current
    let count = Int(min(49999,max(700,settings.amount("bgsSimulatorNumberOfSims",budget.defaultTrials))))
    let seconds = min(20,max(2,settings.amount("bgsSimulatorMaxDurationInMillis",12000)/1000))
    simulation = Task(priority:.utility) {
      let result = await BGEngine.shared.run(r, me:g.me, tribes:g.tribes,trials:count,maxSeconds:seconds,partners:r.reserves,allowBasic:!g.duos,liveBudget:budget) { partial in
        await self.publish(partial,key:key)
      }
      if !Task.isCancelled && self.recentKey == key {
        self.odds = result
        self.saveForecast(result,gameID:g.id,round:r.id)
      }
    }
  }
  private func publish(_ partial:BGForecast,key:String) {
    if SettingsCenterBackend.shared.flag("bgsSimShowIntermediaryResults"), recentKey == key && !Task.isCancelled { odds = partial }
  }
}
