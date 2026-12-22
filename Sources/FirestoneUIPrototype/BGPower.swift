import Foundation

private struct BGObject {
  var card = "", kind = "", zone = ""
  var tags = [String: Int]()
  subscript(_ key: String) -> Int { tags[key] ?? 0 }
  var hp: Int { self["HEALTH"] + self["ARMOR"] - self["DAMAGE"] }
  var owner: Int { self["CONTROLLER"] }
  var seat: Int { self["PLAYER_ID"] }
  var base: String { card.components(separatedBy: "_SKIN").first ?? card }
  func unit(_ id: Int) -> BGUnit {
    var m = BGUnit(
      id: id, card: card, attack: self["ATK"], health: hp, tier: max(1, self["TECH_LEVEL"]))
    m.taunt = self["TAUNT"] > 0
    m.shield = self["DIVINE_SHIELD"] > 0
    m.reborn = self["REBORN"] > 0
    m.poison = self["POISONOUS"] > 0
    m.venom = self["VENOMOUS"] > 0
    m.windfury = self["WINDFURY"] > 0
    m.golden = self["PREMIUM"] > 0 || self["BACON_GOLDEN"] > 0 || card.hasPrefix("TB_BaconUps_")
    return m
  }
}

// Only the GameState stream is authoritative. PowerTaskList replays the same
// events later for animation. Player IDs, entity IDs and controllers differ.
struct BGPower {
  private var objects = [Int: BGObject]()
  private var heroes = [Int: Int]()
  private var focus = 0, gameID = 0, playerID = 0, dummy = 0, attacker = 0
  private var started: Date?
  private var actionSamples: [(Date, Int)] = []
  private var turnStartedAt: Date?
  private var peakApm = 0.0
  private var key = ""
  private var data = BGFrame(game: BGGame(id: "", start: .distantPast, mode: ""))
  private var active = false
  var finished: Bool { data.game.ended }
  var frame: BGFrame? {
    guard active else { return nil }
    var copy = data
    copy.game.players = players()
    copy.board = board(data.game.me)
    if !data.combat { copy.shop = board(dummy) }
    return copy
  }
  private func players() -> [BGPlayer] {
    heroes.compactMap { seat, id -> BGPlayer? in
      guard let e = objects[id], !e.card.isEmpty else { return nil }
      let level = seat == data.game.me ? objects[playerID]?["PLAYER_TECH_LEVEL"] ?? 0 : 0
      return BGPlayer(
        id: seat, hero: e.base, health: max(0, e.hp), rank: e["PLAYER_LEADERBOARD_PLACE"],
        tier: max(1, level, e["PLAYER_TECH_LEVEL"]), triples: e["NUM_TRIPLES"],
        power: objects[e["HERO_POWER_ENTITY"]]?.card)
    }.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }
  }
  private func board(_ owner: Int) -> [BGUnit] {
    guard owner > 0 else { return [] }
    return objects.filter { _, e in
      e.kind == "MINION" && e.zone == "PLAY" && e.owner == owner && e.hp > 0 && !e.card.isEmpty
    }.sorted { ($0.value["ZONE_POSITION"], $0.key) < ($1.value["ZONE_POSITION"], $1.key) }
      .map { $0.value.unit($0.key) }
  }
  private mutating func capture() {
    guard data.turn > 0, data.combat, data.game.rounds.last?.id != data.turn else { return }
    data.game.rounds.append(
      BGRound(
        id: data.turn, rival: data.opponent, mine: board(data.game.me),
        theirs: board(dummy), players: players(), cap: data.cap))
  }
  private mutating func closeCombat() {
    if data.combat, let i = data.game.rounds.indices.last, data.game.rounds[i].id == data.turn,
      data.game.rounds[i].damage == nil
    {
      data.game.rounds[i].damage = 0
    }
    data.combat = false
  }
  mutating func consume(_ line: String, session: URL) {
    guard let marker = line.range(of: "GameState.DebugPrint") else { return }
    let rest = line[marker.upperBound...]
    if rest.hasPrefix("Game() - GameType=") {
      let mode = String(rest.dropFirst("Game() - GameType=".count).prefix { !$0.isWhitespace })
      guard let started, mode.hasPrefix("GT_BATTLEGROUNDS") else { return }
      data.game = BGGame(id: key, start: started, mode: mode)
      active = true
      if let e = objects[playerID] {
        data.game.me = e.seat
        data.opponent = e["NEXT_OPPONENT_PLAYER_ID"]
      }
      return
    }
    guard rest.hasPrefix("Power() - ") else { return }
    let s = String(rest.dropFirst(10).drop(while: { $0.isWhitespace }))
    if s == "CREATE_GAME" {
      self = BGPower()
      key = session.lastPathComponent + "-" + String(line.dropFirst(2).prefix(16))
      var m = LiveMatch()
      m.sessionDate = LiveFeed.date(session)
      started = m.logDate(line)
      return
    }
    guard started != nil, !data.game.ended else { return }
    func field(_ label: String) -> String {
      guard let r = s.range(of: label) else { return "" }
      return String(s[r.upperBound...].prefix { !$0.isWhitespace && $0 != "]" })
    }
    if s.hasPrefix("GameEntity EntityID=") {
      gameID = Int(field("EntityID=")) ?? 0
      focus = gameID
      return
    }
    if s.hasPrefix("Player EntityID=") {
      focus = Int(field("EntityID=")) ?? 0
      if playerID == 0 { playerID = focus }
      return
    }
    if s.hasPrefix("FULL_ENTITY") || s.hasPrefix("SHOW_ENTITY") || s.hasPrefix("CHANGE_ENTITY") {
      guard let id = Int(field(" id=")) ?? Int(field(" ID=")) ?? Int(field("Entity=")) else {
        focus = 0
        return
      }
      focus = id
      let card = field("CardID=")
      if s.hasPrefix("FULL_ENTITY") { objects[id] = BGObject() }
      if !card.isEmpty { objects[id, default: BGObject()].card = card }
      return
    }
    let initial = s.hasPrefix("tag=")
    if !initial { focus = 0 }
    guard initial || s.hasPrefix("TAG_CHANGE") || s.hasPrefix("HIDE_ENTITY") else { return }
    let tag = field("tag=")
    let raw = field("value=")
    let n = Int(raw) ?? 0
    let ref = field("Entity=")
    var id = initial ? focus : (Int(field(" id=")) ?? Int(ref) ?? 0)
    if ref == "GameEntity" { id = gameID }
    if id == 0 && ref.contains("#") && !ref.hasPrefix("[") { id = playerID }
    guard id > 0 else { return }
    var obj = objects[id] ?? BGObject()
    let oldHP = obj.hp
    switch tag {
    case "ZONE": obj.zone = raw
    case "CARDTYPE": obj.kind = raw
    case "BACON_DUMMY_PLAYER":
      if n == 1 { dummy = obj.seat }
    default: obj.tags[tag] = n
    }
    objects[id] = obj
    if id == playerID && tag == "PLAYER_ID" { data.game.me = n }
    guard active else { return }
    if id == playerID && tag == "NUM_CARDS_PLAYED_THIS_TURN" && n != data.actions {
      let now = bgLineDate(line)
      if turnStartedAt == nil || now < turnStartedAt! { turnStartedAt = now }
      actionSamples.append((now, n))
      let cutoff = now.addingTimeInterval(-4)
      actionSamples.removeAll { $0.0 < cutoff }
      if let oldest = actionSamples.first, now.timeIntervalSince(oldest.0) > 0.25 {
        let apm = Double(n - oldest.1) / now.timeIntervalSince(oldest.0) * 60
        peakApm = max(peakApm, apm)
      }
      data.actions = max(0, n)
      data.peakApm = peakApm
      if let started = turnStartedAt {
        data.avgApm = 60 * Double(max(0, n)) / max(1, now.timeIntervalSince(started))
      }
    }
    if id == gameID {
      switch tag {
      case "TURN":
        let oldTurn = data.turn
        data.turn = (n + 1) / 2
        if data.turn != oldTurn {
          turnStartedAt = bgLineDate(line)
          actionSamples = []
          peakApm = 0
          data.actions = 0; data.peakApm = 0; data.avgApm = 0
        }
      case "BACON_COMBAT_DAMAGE_CAP": data.cap = n
      case "BACON_COMBAT_DAMAGE_CAP_ENABLED": if n == 0 { data.cap = 0 }
      case "BACON_IN_COMBAT_PHASE":
        if n > 0 { data.combat = true } else { closeCombat() }
      case "STEP":
        if raw == "MAIN_ACTION" { capture() }
        if raw == "MAIN_END" { closeCombat() }
      case "PROPOSED_ATTACKER": attacker = n
      case "PROPOSED_DEFENDER":
        if n > 0, attacker > 0, data.combat, let a = objects[attacker], let b = objects[n] {
          capture()
          if let i = data.game.rounds.indices.last {
            data.game.rounds[i].attacks.append(
              a.card + " → " + b.card + "   " + String(a["ATK"]) + " / " + String(b["ATK"]))
          }
        }
      case "STATE": if raw == "COMPLETE" { finish(line) }
      default: break
      }
    }
    if obj.kind == "HERO", obj.seat > 0, obj.seat != dummy, !obj.card.hasSuffix("_PH"),
      obj["BACON_COMBAT_PHASE_HERO"] == 0
        && (obj["PLAYER_LEADERBOARD_PLACE"] > 0 || obj.seat == data.game.me)
    {
      if heroes[obj.seat] == nil || !data.combat { heroes[obj.seat] = id }
      if obj.seat == data.game.me { data.game.hero = obj.base }
    }
    if data.turn == 0 && obj.kind == "HERO" && obj.owner == data.game.me && obj.zone == "HAND"
      && tag == "ZONE_POSITION" && (1...8).contains(n)
    {
      let hand = objects.values.filter {
        $0.owner == data.game.me && $0.kind == "HERO" && $0.zone == "HAND"
          && $0["ZONE_POSITION"] > 0
      }.sorted { $0["ZONE_POSITION"] < $1["ZONE_POSITION"] }
      if hand.count >= data.game.offers.count
        && Set(hand.map { $0["ZONE_POSITION"] }).count == hand.count
      {
        data.game.offers = hand.map { $0.base }
      }
    }
    let mine =
      id == playerID
      || (obj.kind == "HERO" && obj.seat == data.game.me && obj.owner == data.game.me)
    if mine && tag == "NEXT_OPPONENT_PLAYER_ID" && n > 0 { data.opponent = n }
    if mine
      && (tag.contains("BLOOD_GEM") || tag.contains("GOLD_NEXT_TURN") || tag.contains("EXTRA_GOLD")
        || tag.contains("TRIPLES"))
    {
      data.counters[tag] = n
    }
    if obj.owner == data.game.me && obj.zone == "SECRET" && obj["QUEST"] > 0 {
      data.game.quest = obj.card
    }
    if obj.owner == data.game.me && obj.kind == "BATTLEGROUND_QUEST_REWARD" && obj.zone == "PLAY" {
      data.game.reward = obj.card
      if data.game.questTurn == nil { data.game.questTurn = data.turn }
    }
    if data.combat, obj.kind == "HERO", obj.zone == "PLAY", obj.hp < oldHP,
      tag == "DAMAGE" || tag == "ARMOR", let i = data.game.rounds.indices.last,
      data.game.rounds[i].id == data.turn, obj.owner == dummy || obj.owner == data.game.me,
      obj["BACON_COMBAT_PHASE_HERO"] == 1 || mine
    {
      let delta = (oldHP - obj.hp) * (mine ? -1 : 1)
      let prior = data.game.rounds[i].damage ?? 0
      data.game.rounds[i].damage = prior + delta
    }
    if mine && tag == "PLAYSTATE" && ["WON", "LOST", "CONCEDED", "TIED"].contains(raw) {
      finish(line)
    }
  }
  private func bgLineDate(_ line: String) -> Date {
    var m = LiveMatch()
    m.sessionDate = started
    return m.logDate(line)
  }

  private mutating func finish(_ line: String) {
    closeCombat()
    let place = players().first { $0.id == data.game.me }?.rank ?? 0
    if (1...8).contains(place) { data.game.placement = place }
    if let started {
      var m = LiveMatch()
      m.sessionDate = started
      data.game.duration = max(0, Int(m.logDate(line).timeIntervalSince(started)))
    }
    data.game.ended = true
  }
}
