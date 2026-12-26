import Foundation

// Optional fields keep pre-0.7.12 saved games decodable.
struct BGEffect: Codable, Equatable {
  var id: Int
  var card: String
  var values: [Int:Int] = [:]
  var used = false
}
struct BGSideEffects: Codable, Equatable {
  var powers = [BGEffect]()
  var enchantments = [BGEffect]()
  var trinkets = [BGEffect]()
  var secrets = [BGEffect]()
  var rewards = [BGEffect]()
  var hand = [BGUnit]()
  var counters = [String:Int]()
}
struct BGUnit: Codable, Equatable, Identifiable {
  var id: Int
  var card: String
  var attack: Int
  var health: Int
  var tier = 1
  var shield = false, taunt = false, reborn = false, venom = false, poison = false
  var windfury = false, golden = false
  var maxHealth: Int?
  var stealth: Bool?
  var scripts: [Int:Int]?
  var enchantments: [BGEffect]?
  var strength: Int { attack + health }
  init(id: Int, card: String, attack: Int, health: Int, tier: Int = 1) {
    self.id = id
    self.card = card
    self.attack = attack
    self.health = health
    self.tier = tier
  }
  init(_ m: RefMinion, id: Int) {
    self.init(id: id, card: m.id, attack: m.attack, health: m.health, tier: m.tier)
    let tags = m.mechanics ?? []
    shield = tags.contains("DIVINE_SHIELD")
    taunt = tags.contains("TAUNT")
    reborn = tags.contains("REBORN")
    venom = tags.contains("VENOMOUS")
    poison = tags.contains("POISONOUS")
    stealth = tags.contains("STEALTH")
    windfury = tags.contains("WINDFURY")
  }
}
struct BGPlayer: Codable, Equatable, Identifiable {
  var id: Int
  var hero: String
  var health: Int
  var rank: Int
  var tier: Int
  var triples = 0
  var rating: Int?
  var quest: String?
  var power: String?
}
struct BGRoundHUD: Codable, Equatable {
  var actions: Int
  var peakApm: Double
  var avgApm: Double
  var counters: [String:Int]
}

struct BGRound: Codable, Equatable, Identifiable {
  var id: Int
  var rival: Int
  var mine: [BGUnit]
  var theirs: [BGUnit]
  var players: [BGPlayer]
  var cap: Int
  var firstFriendly: Int?
  var friendlyReserve: BGReserve?
  var enemyReserve: BGReserve?
  var forecast: BGForecast?
  var hud: BGRoundHUD?
  var friendlyEffects: BGSideEffects?
  var enemyEffects: BGSideEffects?
  var anomalies: [String]?
  var damage: Int?
  var damageToMine: Int?, damageToTheirs: Int?
  var attacks = [String]()
  var strength: Int { mine.reduce(0) { $0 + $1.strength } }
}
struct BGGame: Codable, Equatable, Identifiable {
  var id: String
  var start: Date
  var mode: String
  var me = 0
  var hero = ""
  var offers = [String]()
  var tribes = [String]()
  var players = [BGPlayer]()
  var rounds = [BGRound]()
  var placement: Int?
  var before: Int?, after: Int?
  var duration = 0
  var ended = false
  var conceded: Bool?
  var hasResult: Bool { ended && (placement != nil || conceded == true) }
  var region: String?
  var clientBuild: String?
  var reconnectRound: Int?
  var seed: Int?
  var segments: [String]?
  var finalPlaceConfirmed: Bool?
  var manualPlace: Bool?
  var resultScreenPlace: Bool?
  var resultDelta: Int?
  var lastTurn: Int?
  var spellsByTurn: [Int:[String]]?
  func cardsSeen(turn: Int? = nil) -> Set<String> {
    let minions = rounds.filter { turn == nil || $0.id == turn }.flatMap { $0.mine.map(\.card) }
    let spells = (spellsByTurn ?? [:]).filter { turn == nil || $0.key == turn }.flatMap(\.value)
    return Set(minions + spells)
  }
  var ratingBefore: Int? { before ?? after.flatMap { value in resultDelta.map { value - $0 } } }
  var ratingAfter: Int? { after ?? before.flatMap { value in resultDelta.map { value + $0 } } }
  var placementLabel: String {
    guard let p = placement else { return conceded == true ? "投降" : "–" }
    return String(p) + ([1:"st",2:"nd",3:"rd"][p] ?? "th")
  }
  func resumes(_ old:BGGame) -> Bool {
    guard mode == old.mode, me > 0, me == old.me, start >= old.start,
          start.timeIntervalSince(old.start) < 7200,
          hero.isEmpty || old.hero.isEmpty || hero == old.hero else { return false }
    if let seed, seed != 0, let previous = old.seed, previous != 0 { return seed == previous }
    // Some reconnect snapshots omit the seed. Do not join on timing or our hero alone.
    if old.segments?.contains(id) == true { return true }
    guard !old.ended, !hero.isEmpty, hero == old.hero, (old.lastTurn ?? 0) > 0 else { return false }
    var common = Set<Int>()
    for player in players where player.id != me && !player.hero.isEmpty {
      guard let prior = old.players.first(where: { $0.id == player.id && !$0.hero.isEmpty }) else { continue }
      guard prior.hero == player.hero else { return false }
      common.insert(player.id)
    }
    return common.count >= 3
  }

  mutating func appendTo(_ old:BGGame) {
    let current = self
    id = old.id
    start = old.start
    segments = (old.segments ?? [old.id])
    for piece in current.segments ?? [current.id] where segments?.contains(piece) != true {
      segments?.append(piece)
    }
    if current.ended { duration += max(0,Int(current.start.timeIntervalSince(old.start))) }
    if seed == nil || seed == 0 { seed = old.seed }
    if players.isEmpty { players = old.players }
    if hero.isEmpty { hero = old.hero }
    if offers.isEmpty { offers = old.offers }
    if tribes.isEmpty { tribes = old.tribes }
    before = old.before ?? current.before
    after = current.after ?? old.after
    resultDelta = current.resultDelta ?? old.resultDelta
    region = old.region ?? current.region
    reconnectRound = old.reconnectRound ?? current.reconnectRound
    quest = quest ?? old.quest
    reward = reward ?? old.reward
    questTurn = questTurn ?? old.questTurn
    if let prior = old.spellsByTurn {
      // Keep repeated casts. The current segment is cumulative, so only append
      // observations beyond the multiplicity already saved for this turn.
      spellsByTurn = prior.merging(spellsByTurn ?? [:]) { saved, incoming in
        var counts = Dictionary(grouping:saved,by:{ $0 }).mapValues(\.count)
        return saved + incoming.filter { id in
          guard counts[id,default:0] > 0 else { return true }
          counts[id,default:0] -= 1
          return false
        }
      }
      // A separate log segment only knows its own plays. Reconcile each new
      // snapshot through that round, leaving an explicit game tag authoritative.
      for i in rounds.indices where rounds[i].hud?.counters["TAVERN_SPELLS_PLAYED_THIS_GAME"] == nil {
        let turn = rounds[i].id
        let seen = (spellsByTurn ?? [:]).reduce(0) { $0 + ($1.key <= turn ? $1.value.count : 0) }
        guard seen > 0 else { continue }
        rounds[i].hud?.counters["TAVERN_CASTS"] = seen
        if (rounds[i].firstFriendly ?? me) == me, let effects = rounds[i].friendlyEffects, effects.counters["TavernSpellsCastThisGame"] != seen {
          rounds[i].friendlyEffects?.counters["TavernSpellsCastThisGame"] = seen
          rounds[i].forecast = nil
        }
      }
    }
    let ids = Set(rounds.map(\.id))
    rounds = (old.rounds.filter { !ids.contains($0.id) } + rounds).sorted { $0.id < $1.id }
    lastTurn = max(old.lastTurn ?? 0,current.lastTurn ?? 0,rounds.last?.id ?? 0)
  }
  var quest: String?, reward: String?, questTurn: Int?
  var change: Int? {
    guard let before, let after else { return resultDelta }
    return after - before
  }
  var perfect: Bool {
    placement == 1 && !rounds.isEmpty && rounds.allSatisfy { ($0.damage ?? 0) > 0 }
  }
  var last: [BGUnit] { rounds.last?.mine ?? [] }
  var duos: Bool { mode.contains("DUO") }
  var replayVariant: String {
    if duos { return "Battlegrounds Duos" }
    return mode.contains("FRIENDLY") || mode.contains("PRIVATE") ? "Battlegrounds Private" : "Battlegrounds Solo"
  }
}
struct BGFrame: Equatable {
  var game: BGGame
  var turn = 0, opponent = 0, cap = 0
  var combat = false
  // Client playback often trails the logical game by an entire turn.
  var segmentID = ""
  var animationTurn: Int?
  var combatBegan: Date?
  var visibleTurn: Int { animationTurn ?? turn }
  var showingCombat: Bool { animationTurn != nil || combat }
  var skipRound: Int? { animationTurn ?? (combat ? turn : nil) }
  var board = [BGUnit](), shop = [BGUnit]()
  var counters = [String: Int]()
  var anomalies = [String]()
  var actions = 0
  var peakApm = 0.0
  var avgApm = 0.0
}

// Basic combat model. No card-script effects are inferred from card text.
struct BGForecast: Codable, Equatable {
  var wins = 0, losses = 0, ties = 0, dealt = 0, taken = 0, kills = 0, deaths = 0
  var dealtMin = Int.max, dealtMax = 0, takenMin = Int.max, takenMax = 0
  var engine = "Basic estimate"
  var example = [String]()
  var count: Int { wins + losses + ties }
  func percent(_ n: Int) -> String {
    count == 0 ? "–" : String(format: "%.1f%%", 100 * Double(n) / Double(count))
  }
  static func run(_ round: BGRound, me: Int, trials: Int = 800) -> Self {
    var output = BGForecast()
    let us = round.players.first { $0.id == me }
    let them = round.players.first { $0.id == round.rival }
    var rng = SystemRandomNumberGenerator()
    for trial in 0..<trials {
      if trial % 32 == 0 && Task.isCancelled { break }
      var a = round.mine
      var b = round.theirs
      var i = 0
      var j = 0
      var n = 0
      var first = a.count == b.count ? Bool.random(using: &rng) : a.count > b.count
      while !a.isEmpty && !b.isEmpty && n < 120 {
        if !a.contains(where: { $0.attack > 0 }) && !b.contains(where: { $0.attack > 0 }) { break }
        if first {
          strike(&a, &b, &i, &j, &rng, trial == 0, &output.example)
        } else {
          strike(&b, &a, &j, &i, &rng, trial == 0, &output.example)
        }
        first.toggle()
        n += 1
      }
      if a.isEmpty == b.isEmpty {
        output.ties += 1
        continue
      }
      let win = !a.isEmpty
      let raw = (win ? a : b).reduce((win ? us : them)?.tier ?? 1) { $0 + max(1, $1.tier) }
      let hit = round.cap > 0 ? min(round.cap, raw) : raw
      if win {
        output.wins += 1
        output.dealt += hit
        output.dealtMin = min(output.dealtMin, hit)
        output.dealtMax = max(output.dealtMax, hit)
        if let them, hit >= them.health { output.kills += 1 }
      } else {
        output.losses += 1
        output.taken += hit
        output.takenMin = min(output.takenMin, hit)
        output.takenMax = max(output.takenMax, hit)
        if let us, hit >= us.health { output.deaths += 1 }
      }
    }
    return output
  }
  private static func strike(
    _ a: inout [BGUnit], _ b: inout [BGUnit], _ i: inout Int, _ j: inout Int,
    _ rng: inout SystemRandomNumberGenerator, _ trace: Bool, _ log: inout [String]
  ) {
    guard let pos = (0..<a.count).map({ (i + $0) % a.count }).first(where: { a[$0].attack > 0 })
    else { return }
    i = pos + 1
    for _ in 0..<(a[pos].windfury ? 2 : 1) {
      let visible = b.indices.filter { b[$0].stealth != true }
      guard let t = visible.filter({ b[$0].taunt }).randomElement(using: &rng)
        ?? visible.randomElement(using: &rng) else { break }
      a[pos].stealth = false
      let x = a[pos]
      let y = b[t]
      if trace {
        log.append(x.card + " → " + y.card + "   " + String(x.attack) + " / " + String(y.attack))
      }
      func damage(_ u: inout BGUnit, _ v: BGUnit) -> Bool {
        guard v.attack > 0 else { return false }
        if u.shield {
          u.shield = false
          return false
        }
        u.health = (v.venom || v.poison) ? 0 : u.health - v.attack
        return v.venom
      }
      if damage(&a[pos], y) { b[t].venom = false }
      if damage(&b[t], x) { a[pos].venom = false }
      func remove(_ list: inout [BGUnit], _ at: Int, _ cursor: inout Int) -> Bool {
        guard list[at].health <= 0 else { return false }
        if list[at].reborn {
          list[at].reborn = false
          list[at].health = 1
        } else {
          list.remove(at: at)
          if cursor > at { cursor -= 1 }
        }
        return true
      }
      _ = remove(&b, t, &j)
      if remove(&a, pos, &i) { break }
    }
  }
}
