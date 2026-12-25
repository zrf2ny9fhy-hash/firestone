import Foundation

@testable import FirestoneUIPrototype

// Exercise the same async simulation, storage and formatting path as the live HUD.
// Only synthetic snapshots and an isolated SQLite database are used.
@MainActor final class OverlayProbe {
  let store: BGStore
  private var sequence = 0
  init(root: URL) {
    store = BGStore(root: root)
    let prefs = SettingsCenterBackend.shared
    prefs.bools["bgsEnableSimulation"] = true
    prefs.bools["bgsSimShowIntermediaryResults"] = true
    prefs.numbers["bgsSimulatorMaxDurationInMillis"] = 20000
  }
  func run(_ round: BGRound, duos: Bool, n: Int) async throws -> BGForecast {
    sequence += 1
    let game = BGGame(
      id: "synthetic-\(sequence)", start: Date(timeIntervalSince1970: Double(sequence) * 10000),
      mode: duos ? "GT_BATTLEGROUNDS_DUO" : "GT_BATTLEGROUNDS", me: 1,
      tribes: Array(BGStore.tribes.prefix(5)), players: round.players, rounds: [round])
    let frame = BGFrame(
      game: game, turn: round.id, opponent: round.rival, cap: round.cap, combat: true)
    return try await feed(frame, n: n)
  }
  func feed(_ frame: BGFrame, n: Int) async throws -> BGForecast {
    SettingsCenterBackend.shared.numbers["bgsSimulatorNumberOfSims"] = Double(n)
    store.update(LiveSnapshot(scene: "GAMEPLAY", battleground: frame))
    let deadline = ProcessInfo.processInfo.systemUptime + 25
    repeat {
      guard let live = store.live, live.game.id == frame.game.id,
        let visible = store.overlayOdds(for: live, onlyRecruit: false, hideRecruit: true)
      else { throw ProbeError.invisible }
      if let saved = live.game.rounds.last?.forecast, saved == visible {
        let hud = BGOddsView(odds: visible)
        func pct(_ k: Int) -> String {
          String(format: "%.1f%%", 100.0 * Double(k) / Double(visible.count))
        }
        guard visible.count > 0, visible.percent(visible.wins) == pct(saved.wins),
          hud.enemyLethal == (saved.wins > 0 ? pct(saved.kills) : "–"),
          hud.ownLethal == (saved.losses > 0 ? pct(saved.deaths) : "–")
        else { throw ProbeError.format }
        return visible
      }
      try await Task.sleep(nanoseconds: 2_000_000)
    } while ProcessInfo.processInfo.systemUptime < deadline
    throw ProbeError.timeout
  }
  enum ProbeError: Error { case invisible, timeout, format }
}

@MainActor enum LiveChecks {
  static func run(root: URL) async throws {
    var failures = [String]()
    do {
      var power = BGPower()
      let dir = root.appendingPathComponent("Hearthstone_2026_12_25_10_00_00")
      func send(_ s:String) {
        power.consume("D 10:02:03.0000000 GameState.DebugPrintPower() - " + s,session:dir)
      }
      func unit(_ id:Int, _ controller:Int, _ size:Int) {
        send("FULL_ENTITY - Creating ID=\(id) CardID=BG_CFM_315t")
        for tag in ["CARDTYPE value=MINION","CONTROLLER value=\(controller)","ZONE value=PLAY",
                    "ATK value=\(size)","HEALTH value=\(size)","ZONE_POSITION value=1"] {
          send("tag=" + tag)
        }
      }
      send("CREATE_GAME")
      send("GameEntity EntityID=1")
      send("Player EntityID=2")
      send("tag=PLAYER_ID value=2")
      send("tag=CARDTYPE value=PLAYER")
      send("Player EntityID=9")
      send("tag=PLAYER_ID value=9")
      send("tag=BACON_DUMMY_PLAYER value=1")
      power.consume("D 10:02:03.0000000 GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS_DUO",session:dir)
      send("TAG_CHANGE Entity=GameEntity tag=TURN value=11")
      send("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=1")
      send("TAG_CHANGE Entity=GameEntity tag=3533 value=1")
      send("TAG_CHANGE Entity=2 tag=BACON_CURRENT_COMBAT_PLAYER_ID value=4")
      send("TAG_CHANGE Entity=9 tag=2989 value=3")
      unit(110,2,1)
      unit(111,9,1)
      send("TAG_CHANGE Entity=GameEntity tag=3533 value=0")
      let duoHUD = OverlayProbe(root:root.appendingPathComponent("duos"))
      guard let initial = power.frame, initial.game.rounds.first?.firstFriendly == 4,
            initial.game.rounds.first?.rival == 3 else { throw ProbeError.snapshot }
      let a = try await duoHUD.feed(initial,n:700)
      send("TAG_CHANGE Entity=GameEntity tag=3533 value=1")
      send("TAG_CHANGE Entity=110 tag=ZONE value=GRAVEYARD")
      send("TAG_CHANGE Entity=111 tag=ZONE value=GRAVEYARD")
      send("TAG_CHANGE Entity=2 tag=BACON_CURRENT_COMBAT_PLAYER_ID value=2")
      send("TAG_CHANGE Entity=9 tag=2989 value=5")
      unit(120,2,10)
      unit(121,9,1)
      send("TAG_CHANGE Entity=GameEntity tag=3533 value=0")
      send("BLOCK_START BlockType=ATTACK Entity=120 Target=121")
      guard let frame = power.frame, frame.game.rounds.count == 1, let r = frame.game.rounds.first,
            r.firstFriendly == 4, r.mine.first?.id == 110, r.theirs.first?.id == 111,
            r.friendlyReserve?.player.id == 2, r.enemyReserve?.player.id == 5,
            r.reserves?.mine.first?.id == 120, r.reserves?.theirs.first?.id == 121,
            BGSimulationSetup.replay(r,owner:2).valid,
            try JSONDecoder().decode(BGRound.self,from:JSONEncoder().encode(r)) == r
      else { throw ProbeError.snapshot }
      let b = try await duoHUD.feed(frame,n:700)
      print("duos two waves",a.ties,b.wins)
      if a.ties != 700 || b.wins != 700 { failures.append("duos swap") }
    }
    func snapshot(_ quest: Bool, id: String) throws -> BGFrame {
      var power = BGPower()
      let dir = root.appendingPathComponent("Hearthstone_2026_12_25_10_00_00")
      func send(_ s: String) {
        power.consume("D 10:02:03.0000000 GameState.DebugPrintPower() - " + s, session: dir)
      }
      func tag(_ key: String, _ value: Any) { send("tag=\(key) value=\(value)") }
      func entity(_ i: Int, _ card: String, _ kind: String, _ owner: Int, _ hp: Int) {
        send("FULL_ENTITY - Creating ID=\(i) CardID=\(card)")
        tag("CARDTYPE", kind)
        tag("CONTROLLER", owner)
        tag("ZONE", "PLAY")
        tag("HEALTH", hp)
        tag("ATK", 1)
        tag("ZONE_POSITION", 1)
      }
      send("CREATE_GAME")
      send("GameEntity EntityID=1")
      send("Player EntityID=2")
      tag("PLAYER_ID", 2)
      tag("CARDTYPE", "PLAYER")
      send("Player EntityID=9")
      tag("PLAYER_ID", 9)
      tag("BACON_DUMMY_PLAYER", 1)
      power.consume(
        "D 10:02:03.0000000 GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS", session: dir)
      send("TAG_CHANGE Entity=GameEntity tag=TURN value=11")
      send("TAG_CHANGE Entity=2 tag=NEXT_OPPONENT_PLAYER_ID value=3")
      for i in [2, 3] {
        entity(100 + i, i == 2 ? "TB_BaconShop_HERO_01" : "TB_BaconShop_HERO_02", "HERO", i, 30)
        tag("PLAYER_ID", i)
        tag("PLAYER_LEADERBOARD_PLACE", i)
        tag("PLAYER_TECH_LEVEL", 6)
      }
      entity(110, "BG_CFM_315t", "MINION", 2, 1)
      entity(111, "BG_CFM_315t", "MINION", 9, 1)
      if quest { entity(112, "BG33_Reward_003", "BATTLEGROUND_QUEST_REWARD", 2, 1) }
      send("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=1")
      send("BLOCK_START BlockType=ATTACK Entity=110 Target=111")
      guard var f = power.frame, let r = f.game.rounds.last, f.game.me == 2, f.turn == 6,
        r.rival == 3,
        r.mine.first?.id == 110, r.theirs.first?.id == 111,
        r.friendlyEffects?.rewards.count == (quest ? 1 : 0)
      else { throw ProbeError.snapshot }
      f.game.id = id
      return f
    }
    func log(_ name: String, _ f: BGForecast) {
      let valid: Bool
      switch name {
      case "no-quest": valid = f.ties == f.count
      case "before": valid = f.losses == f.count
      case "health-fresh", "health-hud": valid = f.kills == f.count
      case "hydra-700", "hydra-4096", "hydra-49999":
        valid =
          f.ties == 0
          && abs(Double(f.wins) / Double(f.count) - 1.0 / 3)
            < max(0.02, 2.5 / sqrt(Double(f.count)))
      default: valid = f.wins == f.count
      }
      if !valid || f.count == 0 || !f.engine.hasPrefix("Firestone ") { failures.append(name) }
      print(
        name, f.count, f.percent(f.wins), f.percent(f.ties), f.percent(f.losses),
        BGOddsView(odds: f).enemyLethal, f.engine)
      fflush(stdout)
    }
    let hud = OverlayProbe(root: root)
    for quest in [false, true] {
      let frame = try snapshot(quest, id: quest ? "charge" : "blank")
      let f = try await hud.feed(frame, n: 700)
      log(quest ? "quest" : "no-quest", f)
    }
    var frame = try snapshot(false, id: "cache")
    frame.game.rounds[0].theirs[0].health = 8
    log("before", try await hud.feed(frame, n: 700))
    frame.game.rounds[0].mine[0].attack = 10
    frame.game.rounds[0].mine[0].health = 10
    frame.game.rounds[0].mine[0].maxHealth = 10
    let fresh = await BGEngine.shared.run(
      frame.game.rounds[0], me: 2, trials: 700, allowBasic: false)
    log("same-turn-fresh", fresh)
    hud.store.update(LiveSnapshot(scene: "GAMEPLAY", battleground: frame))
    let deadline = ProcessInfo.processInfo.systemUptime + 3
    while hud.store.live?.game.rounds.first?.forecast == nil
      && ProcessInfo.processInfo.systemUptime < deadline
    {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    log(
      "same-turn-hud",
      hud.store.overlayOdds(for: hud.store.live!, onlyRecruit: false, hideRecruit: true)!)
    print("same-turn-saved", hud.store.live!.game.rounds[0].forecast?.count ?? 0)
    frame.turn = 7
    frame.game.rounds[0].id = 7
    log("next-turn", try await hud.feed(frame, n: 700))
    for i in frame.game.rounds[0].players.indices where frame.game.rounds[0].players[i].id == 3 {
      frame.game.rounds[0].players[i].health = 1
    }
    log(
      "health-fresh",
      await BGEngine.shared.run(frame.game.rounds[0], me: 2, trials: 700, allowBasic: false))
    log("health-hud", try await hud.feed(frame, n: 700))
    let probe = OverlayProbe(root: root.appendingPathComponent("accuracy"))
    func cat(_ i: Int) -> BGUnit { BGUnit(id: i, card: "BG_CFM_315t", attack: 1, health: 1) }
    var r = BGSimulationSetup().round
    r.mine =
      [BGUnit(id: 800, card: "BG_LOOT_078", attack: 1, health: 1)]
      + (801...803).map { BGUnit(id: $0, card: "BG_CFM_315t", attack: 0, health: 1) }
    r.theirs = (804...806).map(cat)
    for n in [700, 4096, 49999] {
      log("hydra-\(n)", try await probe.run(r, duos: false, n: n))
    }
    log("charge-max", try await hud.feed(try snapshot(true, id: "maximum"), n: 49999))
    print("FEED failures", failures)
    if !failures.isEmpty { exit(1) }
  }
  enum ProbeError: Error { case snapshot }
}
