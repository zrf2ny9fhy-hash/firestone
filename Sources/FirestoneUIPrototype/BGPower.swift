import Foundation

private struct BGObject {
  var card = "", kind = "", zone = ""
  var tags = [String: Int]()
  subscript(_ key: String) -> Int { tags[key] ?? 0 }
  var hp: Int { self["HEALTH"] + self["ARMOR"] - self["DAMAGE"] }
  var owner: Int { self["CONTROLLER"] }
  var seat: Int { self["PLAYER_ID"] }
  var base: String { card.components(separatedBy: "_SKIN").first ?? card }
  var scripts: [Int:Int] {
    var values = [Int:Int]()
    for i in 1...6 { values[i] = tags["TAG_SCRIPT_DATA_NUM_\(i)"] }
    return values
  }
  func effect(_ id: Int) -> BGEffect {
    BGEffect(id:id,card:card,values:scripts,used:self["BACON_HERO_POWER_ACTIVATED"] > 0 || self["EXHAUSTED"] > 0)
  }
  func unit(_ id: Int) -> BGUnit {
    var m = BGUnit(
      id: id, card: card, attack: self["ATK"], health: hp, tier: max(1, self["TECH_LEVEL"]))
    m.taunt = self["TAUNT"] > 0
    m.shield = self["DIVINE_SHIELD"] > 0
    m.reborn = self["REBORN"] > 0
    m.poison = self["POISONOUS"] > 0
    m.venom = self["VENOMOUS"] > 0
    m.windfury = self["WINDFURY"] > 0 || self["MEGA_WINDFURY"] > 0
    m.stealth = self["STEALTH"] > 0
    m.maxHealth = self["HEALTH"]
    m.scripts = scripts
    m.golden = self["PREMIUM"] > 0 || self["BACON_GOLDEN"] > 0 || card.hasPrefix("TB_BaconUps_")
    return m
  }
}

// One server-confirmed recruit action can produce several resource, tier,
// PLAY counter and animation updates. None of those tags is a second action.
private struct BGTurnActivity {
  var start: Date?
  var pendingChoice: Int?
  var seen = Set<String>()
  var recent = [Date]()
  var peak = 0.0
  var average = 0.0

  mutating func record(_ event:String, at time:Date) {
    guard seen.insert(event).inserted else { return }
    if start == nil { start = time }
    recent.removeAll { time.timeIntervalSince($0) >= 4 }
    recent.append(time)
    let elapsed = max(1, time.timeIntervalSince(start ?? time))
    peak = max(peak, Double(recent.count) * 60 / min(4,elapsed))
    average = Double(seen.count) * 60 / elapsed
  }
}

// Only the GameState stream is authoritative. PowerTaskList replays the same
// events later for animation. Player IDs, entity IDs and controllers differ.
struct BGPower {
  private var objects = [Int: BGObject]()
  private var heroes = [Int: Int]()
  private var focus = 0, gameID = 0, playerID = 0, dummy = 0, attacker = 0
  private var started: Date?
  private var activity = BGTurnActivity()
  private var key = ""
  private var data = BGFrame(game: BGGame(id: "", start: .distantPast, mode: ""))
  private var active = false
  private var preceding: BGGame?
  private var complete = false
  private var conceding = false
  private var segmentStart: Date?
  private var segmentSession: Date?
  private var directConcession: Date?
  private var lastPlaceChange: (at:Date, rank:Int)?

  // A root MOVE_MINION is also emitted for a drop in the original slot.
  // Only the dragged entity's final slot in that block confirms a move.
  private struct PendingMove {
    let id, origin, depth: Int
    let event: String
    let time: Date
    var destination: Int?
  }
  private var pendingMove: PendingMove?
  private var blockDepth = 0
  private var setupDepth: Int?
  private var duoSetup = false
  private var dummyEntity = 0
  private var turnCounts = TavernPlayCounts()
  private var ownCasts = Set<Int>()
  var finished: Bool { data.game.ended }
  // Recruit and combat share the same active entities. Ignore preview choices in hand.
  private var activeAnomalies: [String] {
    var seen = Set<String>()
    return objects.filter { _, e in e.kind == "BATTLEGROUND_ANOMALY" && e.zone == "PLAY" && !e.card.isEmpty }
      .sorted { $0.key < $1.key }.compactMap { seen.insert($0.value.card).inserted ? $0.value.card : nil }
  }

  var frame: BGFrame? {
    guard active else { return nil }
    var copy = data
    copy.anomalies = activeAnomalies
    copy.actions = activity.seen.count
    copy.peakApm = activity.peak
    copy.avgApm = activity.average
    copy.game.players = players()
    // Snapshot tags can precede GameType, especially after a reconnect.
    for id in [playerID,heroes[data.game.me] ?? 0] where id > 0 {
      guard let object = objects[id] else { continue }
      for (key,value) in object.tags where BGCounterItem.label(key) != nil || TavernCounters.tags.contains(key) {
        copy.counters[key] = value
      }
    }
    if let count = copy.counters["TAVERN_SPELLS_PLAYED_THIS_GAME"] {
      copy.counters["TAVERN_CASTS"] = count
    } else if let casts = copy.game.spellsByTurn, !casts.isEmpty {
      copy.counters["TAVERN_CASTS"] = casts.values.reduce(0) { $0+$1.count }
    }
    // Read active enchantments once per entity, including after a full reconnect snapshot.
    let me = data.game.me
    for e in objects.values where e.zone == "PLAY" {
      if e.kind == "ENCHANTMENT", e["ATTACHED"] == playerID || (e["ATTACHED"] == 0 && e.owner == me) {
        if let n = e.tags["BACON_FREE_REFRESH_COUNT"] { copy.counters["BACON_FREE_REFRESH_COUNT"] = n }
        guard ["BG31_816pe","BG31_808pe","BG26_502pe","BG25_011pe","BG_ShopBuff","BG34_854pe",
               "BG_ShopBuff_Elemental","BG30_MagicItem_544pe"].contains(e.card) else { continue }
        for i in 1...2 {
          if let n = e.tags["TAG_SCRIPT_DATA_NUM_"+String(i)] {
            copy.counters[e.card+"."+String(i),default:0] += n
          }
        }
      }
    }
    for e in objects.values where (e.owner == me && ["HAND","PLAY"].contains(e.zone)) ||
      (!data.combat && dummy > 0 && e.owner == dummy && e.zone == "PLAY") {
      switch e.card {
      case "BG25_046","BG25_046_G":
        copy.counters["magmalocFactor"] = max(copy.counters["magmalocFactor"] ?? 0,e.card.hasSuffix("_G") ? 2 : 1)
        copy.counters["minionPlays"] = turnCounts.minions
      case "BG27_083","BG27_083_G": copy.counters["spellKinds"] = turnCounts.spells.count
      case "BGS_105","TB_BaconUps_207": copy.counters["elementalPlays"] = turnCounts.elementals
      case "BGS_048","TB_BaconUps_140": copy.counters["pirateBuys"] = turnCounts.pirateBuys
      default: break
      }
    }
    if turnCounts.pirates > 0 { copy.counters["piratePlays"] = turnCounts.pirates }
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
        tier: max(1, level, e["PLAYER_TECH_LEVEL"]), triples: max(e["NUM_TRIPLES"],e["PLAYER_TRIPLES"]),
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
    let duos = data.game.duos
    let updating = data.game.rounds.last?.id == data.turn
    guard data.turn > 0, data.combat, !duoSetup, (!updating || duos),
          data.game.me > 0, dummy > 0 else { return }
    let me = data.game.me
    func fighter(_ entity:Int,_ fallback:Int) -> Int {
      guard duos, let player = objects[entity] else { return fallback }
      let seat = player["BACON_CURRENT_COMBAT_PLAYER_ID"]
      if seat > 0 { return seat }
      if let hero = objects[player["HERO_ENTITY"]], hero.seat > 0 { return hero.seat }
      return fallback
    }
    let prior = updating ? data.game.rounds.last : nil
    let mine = fighter(playerID,prior?.firstFriendly ?? me)
    let rival = fighter(dummyEntity,prior?.rival ?? data.opponent)
    if updating, let previous = data.game.rounds.last {
      let newFriend = previous.friendlyReserve == nil && mine != (previous.firstFriendly ?? me)
      let newEnemy = previous.enemyReserve == nil && rival > 0 && rival != previous.rival
      guard newFriend || newEnemy else { return }
    }
    let activeCards = objects.filter { !$0.value.card.isEmpty && ["PLAY","HAND","SECRET"].contains($0.value.zone) }
      .sorted { $0.key < $1.key }
    var attached = [Int:[BGEffect]]()
    for (id,e) in activeCards where e.kind == "ENCHANTMENT" && e.zone == "PLAY" && e["ATTACHED"] > 0 {
      attached[e["ATTACHED"],default:[]].append(e.effect(id))
    }
    func enriched(_ unit:BGUnit) -> BGUnit {
      var copy = unit
      copy.enchantments = attached[unit.id]
      return copy
    }
    let counts = frame?.counters ?? data.counters
    func effects(owner:Int,seat:Int) -> BGSideEffects {
      var side = BGSideEffects()
      let hero = activeCards.last { _,e in e.kind == "HERO" && e.zone == "PLAY" && e.owner == owner && e.seat == seat }
      let heroID = hero?.key ?? heroes[seat] ?? 0
      let player = objects.first { $0.value.kind == "PLAYER" && $0.value.seat == owner && (owner != me || seat == me) }
      let sources = [heroID,player?.key ?? 0].filter { $0 > 0 }
      side.enchantments = sources.flatMap { attached[$0] ?? [] }
      let globals = ["BACON_BLOODGEMBUFFATKVALUE":"BloodGemAttackBonus",
                     "BACON_BLOODGEMBUFFHEALTHVALUE":"BloodGemHealthBonus",
                     "TAVERN_SPELLS_PLAYED_THIS_GAME":"TavernSpellsCastThisGame",
                     "NUM_SPELLS_PLAYED_THIS_GAME":"SpellsCastThisGame",
                     "NUM_CARDS_PLAYED_THIS_TURN":"CardsPlayedThisTurn"]
      for source in sources {
        for (tag,name) in globals {
          if let value = objects[source]?.tags[tag] { side.counters[name] = value }
        }
      }
      if owner == me && seat == me { side.counters["TavernSpellsCastThisGame"] = counts["TAVERN_CASTS"] ?? 0 }
      for (id,e) in activeCards where e.owner == owner {
        if e.zone == "HAND" {
          // Only our own hand. Opposing shop and hidden entities are not hand data.
          if owner == me && seat == me && ["MINION","BATTLEGROUND_SPELL","SPELL"].contains(e.kind) {
            side.hand.append(enriched(e.unit(id)))
          }
          continue
        }
        switch e.kind {
        case "HERO_POWER" where e.zone == "PLAY":
          var power = e.effect(id)
          if hero?.value["BACON_HERO_POWER_ACTIVATED"] == 1 { power.used = true }
          side.powers.append(power)
        case "BATTLEGROUND_TRINKET": side.trinkets.append(e.effect(id))
        case "BATTLEGROUND_QUEST_REWARD": side.rewards.append(e.effect(id))
        default:
          if e.zone == "SECRET" && e["QUEST"] == 0 { side.secrets.append(e.effect(id)) }
        }
      }
      side.hand.sort { (objects[$0.id]?["ZONE_POSITION"] ?? 0) < (objects[$1.id]?["ZONE_POSITION"] ?? 0) }
      return side
    }
    var seats = players()
    func lineup(_ owner:Int, _ seat:Int) -> BGReserve {
      let side = effects(owner:owner,seat:seat)
      var player = seats.first { $0.id == seat } ?? BGPlayer(id:seat,hero:"",health:30,rank:0,tier:1)
      if let power = side.powers.first { player.power = power.card }
      if let hero = activeCards.last(where:{ _,e in
        e.kind == "HERO" && e.seat == seat && e.zone == "PLAY" && e.owner == owner
      })?.value {
        player.hero = hero.base
        player.tier = max(player.tier,hero["PLAYER_TECH_LEVEL"])
        player.health = max(0,hero.hp)
      }
      if let i = seats.firstIndex(where: { $0.id == seat }) { seats[i] = player }
      else if duos && seat > 0 { seats.append(player) }
      return BGReserve(player:player,board:board(owner).map(enriched),effects:side)
    }
    if updating {
      let index = data.game.rounds.count - 1
      var r = data.game.rounds[index]
      // A surviving first fighter stays on the board. Never substitute its
      // damaged mid-fight state for the original start-of-combat snapshot.
      if mine > 0, mine != (r.firstFriendly ?? me), r.friendlyReserve == nil {
        r.friendlyReserve = lineup(me,mine)
      }
      if rival > 0, rival != r.rival, r.enemyReserve == nil {
        r.enemyReserve = lineup(dummy,rival)
      }
      r.forecast = nil
      data.game.rounds[index] = r
      return
    }
    let friendly = lineup(me,mine)
    let enemy = lineup(dummy,rival)
    let anomalies = activeAnomalies
    data.game.rounds.append(BGRound(id:data.turn,rival:rival,
      mine:friendly.board,theirs:enemy.board,players:seats,cap:data.cap,
      firstFriendly:duos ? mine : nil,friendlyEffects:friendly.effects,
      enemyEffects:enemy.effects,anomalies:anomalies))
    let index = data.game.rounds.count - 1
    data.game.rounds[index].damageToMine = 0
    data.game.rounds[index].damageToTheirs = 0
    data.game.rounds[index].hud = BGRoundHUD(actions:activity.seen.count,peakApm:activity.peak,
                                               avgApm:activity.average,counters:counts)
  }
  private mutating func closeCombat() {
    if data.combat, let i = data.game.rounds.indices.last, data.game.rounds[i].id == data.turn,
      data.game.rounds[i].damage == nil
    {
      data.game.rounds[i].damage = 0
    }
    setupDepth = nil
    duoSetup = false
    data.combat = false
  }
  mutating func consume(_ line: String, session: URL) {
    if line.contains("PowerTaskList.DebugPrintPower()"), active, !data.game.ended,
       line.contains("tag=BACON_IN_COMBAT_PHASE ") {
      // Consume this one playback tag ONLY. Never replay attacks or deltas.
      if line.contains("value=1") {
        data.animationTurn = data.game.rounds.last?.id == data.turn || !data.combat
          ? data.game.rounds.last?.id ?? data.turn : data.turn
        data.combatBegan = bgLineDate(line)
      } else if line.contains("value=0") { data.animationTurn = nil }
      return
    }
    guard let marker = line.range(of: "GameState.DebugPrint") else { return }
    let rest = line[marker.upperBound...]
    if rest.hasPrefix("Game() - GameType=") {
      let mode = String(rest.dropFirst("Game() - GameType=".count).prefix { !$0.isWhitespace })
      guard let started, mode.hasPrefix("GT_BATTLEGROUNDS") else { return }
      data.game = BGGame(id: key, start: started, mode: mode)
      active = true
      data.segmentID = key
      if let e = objects[playerID] {
        data.game.me = e.seat
        data.opponent = e["NEXT_OPPONENT_PLAYER_ID"]
      }
      // On reconnect the full snapshot (including TURN) precedes GameType.
      if let entity = objects[gameID] {
        data.game.seed = entity.tags["GAME_SEED"]
        data.turn = (entity["TURN"] + 1) / 2
        data.cap = entity["BACON_COMBAT_DAMAGE_CAP"]
        data.combat = entity["BACON_IN_COMBAT_PHASE"] == 1
        if data.combat { data.combatBegan = started }
      }
      if let old = preceding, data.game.resumes(old) {
        data.game.appendTo(old)
        data.turn = max(data.turn,old.lastTurn ?? 0)
        self.started = old.start
        if old.lastTurn != data.turn { activity = BGTurnActivity() }
      } else {
        activity = BGTurnActivity()
      }
      if data.turn > 0 && activity.start == nil { activity.start = bgLineDate(line) }
      data.game.lastTurn = data.turn
      if data.turn == 0 { collectOffers() }
      preceding = nil
      for (id,e) in objects.sorted(by:{ $0.key < $1.key }) where e.kind == "HERO" &&
           e.seat > 0 && e.seat != dummy && e["BACON_COMBAT_PHASE_HERO"] == 0 &&
           e["PLAYER_LEADERBOARD_PLACE"] > 0 && !e.card.hasSuffix("_PH") {
        heroes[e.seat] = id
        if e.seat == data.game.me { data.game.hero = e.base }
      }
      return
    }
    if active, !complete, !data.game.ended, data.turn > 0, !data.combat {
      if rest.hasPrefix("EntityChoices() - id=") {
        activity.pendingChoice = rest.contains("ChoiceType=GENERAL")
          ? Int(rest.dropFirst("EntityChoices() - id=".count).prefix(while: { $0.isNumber })) : nil
        return
      }
      if rest.hasPrefix("EntitiesChosen() - id=") {
        if let id = activity.pendingChoice,
           Int(rest.dropFirst("EntitiesChosen() - id=".count).prefix(while: { $0.isNumber })) == id {
          activity.pendingChoice = nil
          if let count = rest.range(of:"EntitiesCount="),
             (Int(rest[count.upperBound...].prefix(while: { $0.isNumber })) ?? 0) > 0 {
            activity.record("choice-"+String(id),at:actionDate(line))
          }
        }
        return
      }
    }
    guard rest.hasPrefix("Power() - ") else { return }
    let s = String(rest.dropFirst(10).drop(while: { $0.isWhitespace }))
    if s == "CREATE_GAME" {
      let previous = active && !data.game.ended ? data.game : nil
      let priorActivity = activity
      self = BGPower()
      if previous != nil { activity = priorActivity }
      preceding = previous
      key = session.lastPathComponent + "-" + String(line.dropFirst(2).prefix(16))
      var m = LiveMatch()
      m.sessionDate = LiveFeed.date(session)
      started = m.logDate(line)
      segmentSession = m.sessionDate
      if let sessionDate = segmentSession {
        segmentStart = BGConcessionLog.timestamp(line,session:sessionDate)
      }
      return
    }
    guard started != nil, !complete else { return }
    func field(_ label: String) -> String {
      guard let r = s.range(of: label) else { return "" }
      return String(s[r.upperBound...].prefix { !$0.isWhitespace && $0 != "]" })
    }
    // Snapshot at the end of the opponent-board setup block. Waiting for
    // PROPOSED_ATTACKER would apply start-of-combat effects a second time.
    if s.hasPrefix("BLOCK_START") {
      if pendingMove != nil, rest.hasPrefix("Power() - BLOCK_START") { pendingMove = nil }
      if s.contains("BlockType=ATTACK") { capture() }
      // Root actions are unindented. A discover can leave a PLAY block open
      // across several power lists, so depth alone is not a reliable filter.
      if active, !data.game.ended, !data.combat, data.turn > 0, data.game.me > 0,
         rest.hasPrefix("Power() - BLOCK_START BlockType=PLAY ") ||
         rest.hasPrefix("Power() - BLOCK_START BlockType=MOVE_MINION ") {
        let source = s.prefix { $0 != "]" }
        let player = source.range(of:" player=").flatMap {
          Int(source[$0.upperBound...].prefix(while: { $0.isNumber }))
        }
        if let id = Int(field("Entity=")) ?? Int(field(" id=")) ?? Int(field("Entity=[id=")),
           (player ?? objects[id]?.owner) == data.game.me {
          let stamp = String(line.dropFirst(2).prefix(16))
          let event = stamp+"-"+field("BlockType=")+"-"+String(id)
          if s.hasPrefix("BLOCK_START BlockType=MOVE_MINION ") {
            let start = Int(field("zonePos=")) ?? objects[id]?.tags["ZONE_POSITION"]
            let zone = field("zone=")
            if let start, start > 0, zone.isEmpty || zone == "PLAY" {
              pendingMove = PendingMove(id:id,origin:start,depth:blockDepth+1,event:event,time:actionDate(line))
            }
          } else {
            activity.record(event,at:actionDate(line))
          }
        }
      }
      if active, !data.combat, data.turn > 0, s.hasPrefix("BLOCK_START BlockType=PLAY "),
         let source = Int(field("Entity=")) ?? Int(field(" id=")),
         let e = objects[source], e.owner == data.game.me {
        let target = s.range(of:" Target=").flatMap { range -> String? in
          let part = s[range.upperBound...]
          let start = part.range(of:" id=")?.upperBound ?? part.startIndex
          return Int(part[start...].prefix(while: \.isNumber)).flatMap { objects[$0]?.card }
        }
        turnCounts.record(e.card,kind:e.kind,target:target)
        // At PLAY the client can report SPELL even for a purchased tavern spell.
        let tavernSpell = e.kind == "BATTLEGROUND_SPELL" ||
          (e.kind == "SPELL" && BGTavernCard.bundled[e.card]?.kind == 42)
        if tavernSpell, !e.card.isEmpty, ownCasts.insert(source).inserted {
          if data.game.spellsByTurn == nil { data.game.spellsByTurn = [:] }
          data.game.spellsByTurn?[data.turn,default:[]].append(e.card)
        }
      }
      blockDepth += 1
      focus = 0
      return
    }
    if s == "BLOCK_END" {
      if let move = pendingMove, move.depth == blockDepth {
        pendingMove = nil
        if !data.combat, !data.game.ended, let slot = move.destination, slot > 0, slot != move.origin {
          activity.record(move.event,at:move.time)
        }
      }
      if setupDepth == blockDepth { capture(); setupDepth = nil }
      blockDepth = max(0,blockDepth-1)
      focus = 0
      return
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
      if !card.isEmpty {
        objects[id, default: BGObject()].card = card
        if active, data.turn == 0, objects[id]?.kind == "HERO" { collectOffers() }
      }
      return
    }
    let initial = s.hasPrefix("tag=")
    if !initial { focus = 0 }
    guard initial || s.hasPrefix("TAG_CHANGE") || s.hasPrefix("HIDE_ENTITY") else { return }
    let rawTag = field("tag=")
    let tag: String
    switch rawTag {
    case "2989": tag = "BACON_CURRENT_COMBAT_PLAYER_ID"
    case "1522": tag = "BACON_IN_COMBAT_PHASE"
    default: tag = rawTag
    }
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
      if n == 1 { dummy = obj.seat; dummyEntity = id }
    default: obj.tags[tag] = n
    }
    objects[id] = obj
    if id == playerID && tag == "PLAYER_ID" { data.game.me = n }
    if id == dummyEntity && tag == "PLAYER_ID" { dummy = n }
    guard active else { return }
    if pendingMove?.id == id, !initial {
      if tag == "ZONE_POSITION", pendingMove?.depth == blockDepth { pendingMove?.destination = n }
      if (tag == "ZONE" && raw != "PLAY") || (tag == "CONTROLLER" && n != data.game.me) {
        pendingMove = nil
      }
    }
    if data.combat && obj.kind == "HERO" && obj.owner == dummy && obj.zone == "PLAY"
      && tag == "BACON_COMBAT_PHASE_HERO" && n == 1 && blockDepth > 0 {
      setupDepth = blockDepth
      if obj.seat > 0 { data.opponent = obj.seat }
    }
    if id == gameID {
      switch tag {
      case "TURN":
        let oldTurn = data.turn
        data.turn = max(data.turn,(n + 1) / 2)
        data.game.lastTurn = data.turn
        if data.turn != oldTurn {
          pendingMove = nil
          turnCounts.nextTurn()
          activity = BGTurnActivity(start:actionDate(line))
        }
      case "3533" where data.game.duos:
        // Log edge 1 -> 0 ends setup for each wave, including a one-sided swap.
        let completed = duoSetup && n == 0
        duoSetup = n == 1
        if completed { capture() }
      case "BACON_COMBAT_DAMAGE_CAP": data.cap = n
      case "BACON_COMBAT_DAMAGE_CAP_ENABLED": if n == 0 { data.cap = 0 }
      case "BACON_IN_COMBAT_PHASE":
        if n > 0 {
          pendingMove = nil
          data.combat = true
          data.animationTurn = nil
          data.combatBegan = bgLineDate(line)
        } else { closeCombat() }
      case "STEP":
        if raw == "MAIN_ACTION" { capture() }
        if raw == "MAIN_END" { capture(); closeCombat() }
      case "PROPOSED_ATTACKER": attacker = n
      case "PROPOSED_DEFENDER":
        if n > 0, attacker > 0, data.combat, let a = objects[attacker], let b = objects[n] {
          capture()
          if let i = data.game.rounds.indices.last {
            data.game.rounds[i].attacks.append(
              a.card + " → " + b.card + "   " + String(a["ATK"]) + " / " + String(b["ATK"]))
          }
        }
      case "GAME_SEED": data.game.seed = n
      case "STATE": if raw == "COMPLETE" { finish(line); complete = true }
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
    if data.turn == 0 && obj.kind == "HERO" && obj.owner == data.game.me &&
       ["ZONE_POSITION","CARDTYPE","ZONE","CONTROLLER"].contains(tag) { collectOffers() }
    let mine =
      id == playerID
      || (obj.kind == "HERO" && obj.seat == data.game.me && obj.owner == data.game.me)
    if mine && tag == "NEXT_OPPONENT_PLAYER_ID" && n > 0 { data.opponent = n }
    if mine && BGCounterItem.label(tag) != nil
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
    if !initial, data.combat, obj.kind == "MINION", obj.zone == "PLAY",
       tag == "DAMAGE", oldHP > obj.hp, let i = data.game.rounds.indices.last,
       data.game.rounds[i].id == data.turn {
      let amount = oldHP - obj.hp
      if obj.owner == data.game.me { data.game.rounds[i].damageToMine? += amount }
      else if obj.owner == dummy && dummy > 0 { data.game.rounds[i].damageToTheirs? += amount }
    }
    if data.combat, obj.kind == "HERO", obj.zone == "PLAY", obj.hp < oldHP,
      tag == "DAMAGE" || tag == "ARMOR", let i = data.game.rounds.indices.last,
      data.game.rounds[i].id == data.turn, obj.owner == dummy || obj.owner == data.game.me,
      obj["BACON_COMBAT_PHASE_HERO"] == 1 || mine
    {
      let delta = (oldHP - obj.hp) * (obj.owner == data.game.me ? -1 : 1)
      let prior = data.game.rounds[i].damage ?? 0
      data.game.rounds[i].damage = prior + delta
    }
    if mine && tag == "PLAYSTATE" {
      // CONCEDED arrives before the final leaderboard is reordered.
      if raw == "CONCEDED" {
        conceding = true
        data.game.conceded = true
        if let session = segmentSession { directConcession = BGConcessionLog.timestamp(line,session:session) }
      }
      if ["WON", "LOST", "TIED"].contains(raw) { finish(line) }
    }
    if mine && obj.kind == "HERO" && tag == "PLAYER_LEADERBOARD_PLACE" &&
       obj["BACON_COMBAT_PHASE_HERO"] == 0 && (1...8).contains(n) {
      if !initial, let sessionDate = segmentSession,
         let at = BGConcessionLog.timestamp(line,session:sessionDate) { lastPlaceChange = (at,n) }
      if conceding || data.game.ended {
        if conceding && !data.game.ended { finish(line) }
        data.game.placement = n
        data.game.finalPlaceConfirmed = true
      }
    }
  }

  // Read both streams before deciding. A later tick can still supply a missing
  // place, but a rank observed before the user clicked concede is only provisional.
  mutating func resolveConcession(_ log:BGConcessionLog, until next:Date?) -> Bool {
    guard active, !data.game.ended, data.game.me > 0, let start = segmentStart,
          let at = log.concession(from:start,until:next) ?? directConcession,
          at >= start && at < (next ?? .distantFuture) else { return false }
    conceding = true
    data.game.conceded = true
    closeCombat()
    data.animationTurn = nil
    data.game.ended = true
    data.game.duration = max(0,Int(at.timeIntervalSince(data.game.start)))
    if let change = lastPlaceChange, change.at >= at {
      data.game.placement = change.rank
      data.game.finalPlaceConfirmed = true
    }
    return true
  }
  private mutating func collectOffers() {
    guard data.game.me > 0 else { return }
    let hand = objects.values.filter {
      $0.owner == data.game.me && $0.kind == "HERO" && $0.zone == "HAND"
        && (1...4).contains($0["ZONE_POSITION"]) && !$0.card.isEmpty
    }.sorted { $0["ZONE_POSITION"] < $1["ZONE_POSITION"] }
    guard !hand.isEmpty, hand.count >= data.game.offers.count,
          hand.enumerated().allSatisfy({ $0.offset+1 == $0.element["ZONE_POSITION"] }) else { return }
    data.game.offers = hand.map(\.base)
  }

  private func actionDate(_ line:String) -> Date {
    let fraction = line.dropFirst(10).prefix { $0 == "." || $0.isNumber }
    return bgLineDate(line).addingTimeInterval(Double("0"+fraction) ?? 0)
  }

  private func bgLineDate(_ line: String) -> Date {
    var m = LiveMatch()
    m.sessionDate = started
    return m.logDate(line)
  }

  private mutating func finish(_ line: String) {
    closeCombat()
    let place = players().first { $0.id == data.game.me }?.rank ?? 0
    if !conceding && (1...8).contains(place) {
      data.game.placement = place
      data.game.finalPlaceConfirmed = true
    }
    if let started {
      var m = LiveMatch()
      m.sessionDate = started
      data.game.duration = max(0, Int(m.logDate(line).timeIntervalSince(started)))
    }
    data.animationTurn = nil
    data.game.ended = true
  }
}

// Used only by the offline trainer after the matching root PLAY block closes.
extension BGPower {
  func confirmsPurchase(_ id: Int, segment: String) -> Bool {
    guard active, segment == data.segmentID, let card = objects[id] else { return false }
    return card.owner == data.game.me && card.zone == "HAND"
  }
}

// Computed only while replaying a saved log for the offline action experiment.
// Exclude button, drag and target entities from predictive state.
struct AIShopState {
  let segment: String
  let turn, me, tier, hand: Int
  let gold: Int?
  let shop, board: [BGUnit]
  let spells: [Int:String]
  let handCards: [Int:String]
  let frozen: Set<Int>
}

extension BGPower {
  var trainingSegment: String { data.segmentID }

  // Read only pre-action values for the offline trace. Missing tags stay unknown.
  func trainingButtonCost(_ id: Int, card: String) -> Int? {
    guard let e = objects[id], e.card == card, e.owner == data.game.me,
          let cost = e.tags["COST"], cost >= 0 else { return nil }
    return cost
  }

  var trainingHero: (hero: String?, power: String?, health: Int?, armor: Int?) {
    guard let id = heroes[data.game.me], let e = objects[id] else { return (nil,nil,nil,nil) }
    let power = objects[e["HERO_POWER_ENTITY"]]?.card
    return (e.base.isEmpty ? nil : e.base, power == "" ? nil : power,
            e.tags["HEALTH"].map { max(0, $0 - e["DAMAGE"]) }, e.tags["ARMOR"])
  }

  var trainingShop: AIShopState? {
    guard active, !data.combat, !data.game.ended, data.turn > 0,
          data.game.me > 0, dummy > 0, let player = objects[playerID] else { return nil }
    let me = data.game.me
    let gold = player.tags["RESOURCES"].map { $0 + player["TEMP_RESOURCES"] - player["RESOURCES_USED"] }
    let tier = max(player["PLAYER_TECH_LEVEL"], objects[heroes[me] ?? 0]?["PLAYER_TECH_LEVEL"] ?? 0)
    var spells = [Int:String](), handCards = [Int:String](), frozen = Set<Int>()
    for (id, e) in objects {
      if e.owner == dummy, e.zone == "PLAY", !e.card.isEmpty,
         e.kind == "BATTLEGROUND_SPELL" || e.kind == "SPELL" { spells[id] = e.card }
      if e.owner == me && e.zone == "HAND" { handCards[id] = e.card }
      if e.owner == dummy && e.zone == "PLAY" && e["FROZEN"] > 0 { frozen.insert(id) }
    }
    return AIShopState(segment:data.segmentID,turn:data.turn,me:me,tier:tier,hand:handCards.count,
                       gold:gold,shop:board(dummy),board:board(me),spells:spells,handCards:handCards,frozen:frozen)
  }
}
