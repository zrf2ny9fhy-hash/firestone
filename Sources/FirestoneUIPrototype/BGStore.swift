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
  @Published private(set) var odds = BGForecast()
  @Published var problem: String?
  @Published var focusGame: String?
  @Published var pinned = Set<String>() {
    didSet { UserDefaults.standard.set(Array(pinned), forKey: "bgPins") }
  }
  @Published var overlays = UserDefaults.standard.object(forKey: "bgHUD") as? Bool ?? true {
    didSet { UserDefaults.standard.set(overlays, forKey: "bgHUD") }
  }
  private var db: BGDatabase?
  private var simulation: Task<Void, Never>?
  private var recentKey = ""
  private(set) var combatAt = Date.distantPast
  private let root: URL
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
  init(root: URL = ReferenceLibraryCache.directoryURL) {
    self.root = root
    pinned = Set(UserDefaults.standard.stringArray(forKey: "bgPins") ?? [])
    do {
      db = try BGDatabase(url: root.appendingPathComponent("battlegrounds.sqlite"))
      games = try db?.read() ?? []
      let file = root.appendingPathComponent("battlegrounds.json")
      if FileManager.default.fileExists(atPath: file.path) { try load(file, copy: false) }
    } catch { problem = error.localizedDescription }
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
    external = value
    for game in value.games ?? [] where !games.contains(where: { $0.id == game.id }) {
      record(game)
    }
  }
  func record(_ game: BGGame) {
    guard !game.id.isEmpty, game.mode.hasPrefix("GT_BATTLEGROUNDS"), let db else { return }
    if let old = games.first(where: { $0.id == game.id }), old == game { return }
    do {
      try db.save(game)
      games.removeAll { $0.id == game.id }
      games.insert(game, at: games.firstIndex { $0.start < game.start } ?? games.count)
      if live?.game.id == game.id { live?.game = game }
    } catch { problem = error.localizedDescription }
  }
  func merge(_ input: BGGame) -> BGGame {
    var g = input
    if let old = games.first(where: { $0.id == g.id }) {
      if old.ended && !g.ended { return old }
      g.reconnectRound = old.reconnectRound ?? g.reconnectRound
      for i in g.rounds.indices {
        let r = g.rounds[i]
        guard let previous = old.rounds.first(where: { $0.id == r.id && $0.rival == r.rival }) else { continue }
        if r.mine == previous.mine && r.theirs == previous.theirs &&
           r.friendlyEffects == previous.friendlyEffects && r.enemyEffects == previous.enemyEffects {
          g.rounds[i].forecast = previous.forecast ?? r.forecast
        }
        if r.hud == nil { g.rounds[i].hud = previous.hud }
      }
      g.before = old.before
      g.after = old.after
      g.region = old.region
      if g.tribes.isEmpty { g.tribes = old.tribes }
      if old.ended && old.placement != nil { g.placement = old.placement }
    }
    return g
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
    live = frame
    record(frame.game)
  }
  func update(_ snapshot: LiveSnapshot) {
    for g in snapshot.bgCompleted { record(merge(g)) }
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
    guard frame != live else { return }
    live = frame
    let g = frame.game
    record(g)
    guard !g.ended, let r = g.rounds.last else {
      recentKey = ""
      simulation?.cancel()
      odds = BGForecast()
      return
    }
    let key = g.id + "-" + String(r.id)
    guard recentKey != key else { return }
    recentKey = key
    combatAt = Date()
    simulation?.cancel()
    if let saved = r.forecast, saved.count > 0 {
      odds = saved
      return
    }
    odds = BGForecast()
    simulation = Task {
      let result = await BGEngine.shared.run(r, me:g.me, tribes:g.tribes) { partial in
        await self.publish(partial,key:key)
      }
      if !Task.isCancelled && self.recentKey == key {
        self.odds = result
        self.saveForecast(result,gameID:g.id,round:r.id)
      }
    }
  }
  private func publish(_ partial:BGForecast,key:String) {
    if recentKey == key && !Task.isCancelled { odds = partial }
  }
}
