import Foundation

@testable import FirestoneUIPrototype

@main @MainActor struct CombatChecks {
  static func main() async throws {
    let runOverlay = CommandLine.arguments.contains("--overlay")
    guard CommandLine.arguments.contains("--integration-check") else { throw Failure.invalid }
    let root = ReferenceLibraryCache.directoryURL
    guard root.lastPathComponent.hasPrefix("Firestone-check-") else { throw Failure.invalid }
    defer { try? FileManager.default.removeItem(at: root) }
    let engine = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/FirestoneUIPrototype/bg-engine")
    try FileManager.default.createSymbolicLink(
      at: root.appendingPathComponent("bg-engine"), withDestinationURL: engine)
    if CommandLine.arguments.contains("--feed") {
      try await LiveChecks.run(root: root)
      return
    }
    let probe = runOverlay ? OverlayProbe(root: root) : nil
    let items = BGSimCard.read(
      ReferenceLibraryCache.directoryURL.appendingPathComponent("bg-engine/cards.json"))
    guard !items.isEmpty else { throw Failure.missingEngineData }
    var serial = 700
    func unit(_ id: String, _ atk: Int? = nil, _ hp: Int? = nil, _ flags: String = "") -> BGUnit {
      guard var piece = items[id]?.unit else { fatalError("Missing test minion: \(id)") }
      serial += 1
      piece.id = serial
      if let atk { piece.attack = atk }
      if let hp { piece.health = hp }
      if flags.contains("s") { piece.shield = true }
      if flags.contains("r") { piece.reborn = true }
      if flags.contains("t") { piece.taunt = true }
      if flags.contains("v") { piece.venom = true }
      if flags.contains("p") { piece.poison = true }
      if flags.contains("w") { piece.windfury = true }
      if flags.contains("h") { piece.stealth = true }
      return piece
    }
    func cat(_ atk: Int = 1, _ hp: Int = 1, _ flags: String = "") -> BGUnit {
      unit("BG_CFM_315t", atk, hp, flags)
    }
    func effect(_ id: String) -> BGEffect {
      serial += 1
      return BGEffect(id: serial, card: id)
    }
    // Result is from the original left side, including in the reverse run.
    // 1 = win, 0 = tie, -1 = loss. Damage is the amount per win.
    var failures = [String]()
    var count = 0
    var trials = 0
    func check(
      _ label: String, _ lhs: [BGUnit], _ rhs: [BGUnit], _ result: Int,
      damage: Int? = nil, hero: String? = nil, reward: String? = nil, trinket: String? = nil,
      hand: [BGUnit] = [], secret: String? = nil, anomaly: String? = nil, spells: Int? = nil,
      cap: Int = 0, alive: Int = 2, turn: Int = 1, hp: Int = 40, lethal: Bool = false,
      reserve: ([BGUnit], [BGUnit])? = nil, probability: Double? = nil
    ) async throws {
      var config = BGSimulationSetup()
      var r = config.round
      r.mine = lhs
      r.theirs = rhs
      r.id = turn
      r.cap = cap
      r.players[1].health = hp
      for i in 2..<alive {
        r.players.append(BGPlayer(id: i + 1, hero: "", health: 30, rank: 0, tier: 1))
      }
      var a = BGSideEffects()
      var b = BGSideEffects()
      if let hero {
        r.players[0].hero = hero
        guard let power = items[hero]?.power else { throw Failure.missingPower(hero) }
        a.powers = [effect(power)]
      }
      if let reward { a.rewards = [effect(reward)] }
      if let trinket { a.trinkets = [effect(trinket)] }
      a.hand = hand
      if let secret { b.secrets = [effect(secret)] }
      if let anomaly { r.anomalies = [anomaly] }
      if let spells { a.counters["TavernSpellsCastThisGame"] = spells }
      r.friendlyEffects = a
      r.enemyEffects = b
      config.round = r
      if let reserve {
        config.partners = BGRound(
          id: turn, rival: 9002, mine: reserve.0, theirs: reserve.1,
          players: [
            BGPlayer(id: 9001, hero: "", health: 30, rank: 0, tier: 6),
            BGPlayer(id: 9002, hero: "", health: 30, rank: 0, tier: 6),
          ], cap: 0)
      }
      let restored = try JSONDecoder().decode(
        BGSimulationSetup.self, from: JSONEncoder().encode(config))
      guard restored.valid, restored == config else { throw Failure.invalid }
      for flip in [false, true] {
        var battle = restored.round
        if flip {
          battle.mine = r.theirs
          battle.theirs = r.mine
          battle.friendlyEffects = r.enemyEffects
          battle.enemyEffects = r.friendlyEffects
          battle.players[0] = r.players[1]
          battle.players[0].id = 1
          battle.players[1] = r.players[0]
          battle.players[1].id = 2
        }
        var partners = restored.partners
        if flip {
          partners?.mine = restored.partners?.theirs ?? []
          partners?.theirs = restored.partners?.mine ?? []
        }
        let n = probability == nil ? (runOverlay ? 700 : 64) : 4096
        let f: BGForecast
        if let probe {
          if let partners {
            battle.firstFriendly = 1
            battle.friendlyReserve = BGReserve(
              player: partners.players[0], board: partners.mine, effects: BGSideEffects())
            battle.enemyReserve = BGReserve(
              player: partners.players[1], board: partners.theirs, effects: BGSideEffects())
          }
          f = try await probe.run(battle, duos: partners != nil, n: n)
        } else {
          f = await BGEngine.shared.run(
            battle, me: 1, trials: n, maxSeconds: 15, partners: partners, allowBasic: false)
        }
        let wins = flip ? f.losses : f.wins
        let losses = flip ? f.wins : f.losses
        let kills = flip ? f.deaths : f.kills
        let deaths = flip ? f.kills : f.deaths
        let dealt = flip ? f.taken : f.dealt
        let taken = flip ? f.dealt : f.taken
        let low = flip ? f.takenMin : f.dealtMin
        let high = flip ? f.takenMax : f.dealtMax
        let outcome = result > 0 ? wins : (result == 0 ? f.ties : losses)
        let okOutcome =
          probability.map { abs(Double(wins) / Double(n) - $0) < 0.04 && f.ties == 0 }
          ?? (outcome == n)
        let okDamage = damage.map { dealt == $0 * n && low == $0 && high == $0 } ?? true
        let ok =
          f.engine.hasPrefix("Firestone ") && f.count == n && okOutcome && okDamage
          && kills == (lethal ? n : 0) && deaths == 0 && (wins > 0 || dealt == 0)
          && (losses > 0 || taken == 0)
        if !ok { failures.append(label + (flip ? " reversed" : "")) }
        let expected =
          probability.map { "Pwin=\($0)" } ?? (result > 0 ? "W" : (result == 0 ? "T" : "L"))
        let row = [
          ok ? "PASS" : "FAIL", label, flip ? "R" : "F", expected,
          damage.map(String.init) ?? "-", lethal ? String(n) : "0", String(n), String(wins),
          String(f.ties), String(losses),
          wins > 0 ? "\(low)...\(high)" : "-", String(dealt), String(taken), String(kills),
          String(deaths), f.engine,
        ]
        print(row.joined(separator: "\t"))
        fflush(stdout)
        trials += f.count
        count += 1
      }
    }
    print(
      "status\tcase\tdirection\texpected\texpectedHit\texpectedKills\trequested\twins\tties\tlosses\thitRange\ttotalDealt\ttotalTaken\tkills\tdeaths\tengine"
    )
    let bones = "BG28_300"
    let baron = "BG25_354"
    let goldBaron = "BG25_354_G"
    let ritual = "BG27_Reward_803"
    let wind = "TB_BaconShop_HERO_76"
    try await check("bones", [unit(bones)], [cat()], 1, damage: 8)
    try await check("bones + Titus", [unit(bones), unit(baron)], [cat()], 1, damage: 15)
    try await check("bones + golden Titus", [unit(bones), unit(goldBaron)], [cat()], 1, damage: 17)
    try await check(
      "golden bones + Titus 7 slots", [unit("BG28_300_G"), unit(baron)], [cat(2, 2)], 1, damage: 17)
    try await check("bones + tombs", [unit(bones)], [cat()], 1, damage: 10, reward: ritual)
    try await check(
      "bones + tombs + Titus", [unit(bones), unit(baron)], [cat()], 1, damage: 17, reward: ritual)
    try await check("bones reborn", [unit(bones, nil, nil, "r")], [cat()], 1, damage: 9)
    try await check("bones + Khadgar", [unit(bones), unit("BG_DAL_575")], [cat()], 1, damage: 13)
    try await check(
      "bones + Khadgar + Titus", [unit(bones), unit("BG_DAL_575"), unit(baron)], [cat()], 1,
      damage: 19)
    try await check(
      "bones + Macaw + Titus", [unit("BGS_078"), unit(bones), unit(baron)], [cat()], 1, damage: 20)
    try await check("Rat Pack scales", [unit("BG_CFM_316", 3, 2)], [cat(2, 3)], 1, damage: 9)
    try await check(
      "Rat Pack + Titus", [unit("BG_CFM_316", 3, 2), unit(baron)], [cat(2, 3)], 1, damage: 17)
    try await check("Leeroy vs health", [unit("BG23_318")], [cat(20, 100)], 0)
    try await check("Leeroy vs shield", [unit("BG23_318")], [cat(20, 100, "s")], 0)
    try await check("Leeroy vs reborn", [unit("BG23_318")], [cat(20, 100, "r")], -1)
    try await check("Leeroy vs reborn shield", [unit("BG23_318")], [unit("BGS_034")], -1)
    try await check("venom vs reborn", [cat(1, 3, "v")], [cat(1, 300, "r")], 1)
    try await check("venom vs shield then reborn", [cat(1, 3, "v")], [cat(1, 300, "rs")], 0)
    try await check("shield retained venom", [cat(1, 2, "v")], [cat(1, 300, "s")], 0)
    try await check("hero wind + venom", [cat(1, 2, "v")], [cat(1, 300, "rs")], 0, hero: wind)
    try await check("hero wind + shield", [cat()], [cat(1, 2)], 0, hero: wind)
    try await check("hero wind skin", [cat()], [cat(1, 2)], 0, hero: "TB_BaconShop_HERO_76_SKIN_F")
    try await check("hero Illidan", [cat(), cat()], [cat(2, 6)], 0, hero: "TB_BaconShop_HERO_08")
    try await check("quest charge", [cat()], [cat(1, 2)], 0, reward: "BG33_Reward_003")
    try await check("trinket without hand", [cat()], [cat(3, 4)], -1, trinket: "BG30_MagicItem_441")
    try await check(
      "trinket health over attack", [cat()], [cat(3, 4)], 1, trinket: "BG30_MagicItem_441",
      hand: [cat(2, 8), cat(9, 1)])
    try await check(
      "aura after summon", [unit(bones), unit("BG26_805")], [cat(1, 2)], 1, damage: 10)
    try await check("deathrattle vs divine shield", [unit(bones)], [cat(1, 2, "s")], 0)
    try await check("before spell casts", [unit("BG37_330", 1, 1)], [cat(5, 6)], -1, spells: 0)
    try await check("after spell casts", [unit("BG37_330", 1, 1)], [cat(5, 6)], 1, spells: 3)
    try await check(
      "two monkeys after spells", [unit("BG37_330", 1, 1), unit(baron)], [cat(20, 1)], 1,
      damage: 13, spells: 3)
    try await check("ice block control", [cat(2, 2)], [cat()], 1, damage: 7, hp: 7, lethal: true)
    try await check(
      "ice block lethal", [cat(2, 2)], [cat()], 1, damage: 0, secret: "TB_Bacon_Secrets_12", hp: 7)
    try await check(
      "ice block safe", [cat(2, 2)], [cat()], 1, damage: 7, secret: "TB_Bacon_Secrets_12", hp: 8)
    try await check(
      "cap five", [unit(bones), unit(baron)], [cat()], 1, damage: 5, cap: 5, alive: 8, turn: 3,
      hp: 6)
    try await check(
      "cap ten lethal", [unit(bones), unit(baron)], [cat()], 1, damage: 10, cap: 10, alive: 8,
      turn: 4, hp: 10, lethal: true)
    try await check(
      "cap fifteen", [unit(bones), unit(goldBaron)], [cat()], 1, damage: 15, cap: 15, alive: 5,
      turn: 8, hp: 16)
    try await check(
      "import with partial seats", [unit(bones), unit(baron)], [cat()], 1, damage: 5, cap: 5,
      alive: 2, turn: 3, hp: 6)
    // Historical cards without techLevel can have a separate effective damage tier.
    try await check("Khadgar tier control", [unit("BG_DAL_575")], [cat()], 1, damage: 9)
    try await check(
      "Rat Pack + Khadgar", [unit("BG_CFM_316", 2, 2), unit("BG_DAL_575")], [cat(2, 2)], 1,
      damage: 13)
    try await check(
      "golden bones + Khadgar + Titus", [unit("BG28_300_G"), unit("BG_DAL_575"), unit(baron)],
      [cat(2, 2)], 1, damage: 19)
    try await check("venom consumed once", [cat(1, 3, "v")], [cat(1, 100), cat(1, 100)], -1)
    try await check(
      "poison active twice", [cat(1, 3, "p")], [cat(1, 100), cat(1, 100)], 1, damage: 7)
    try await check("shield transfer control", [cat(2), cat()], [cat(1, 3)], 0)
    try await check("shield transfer", [unit("BG_OG_221"), cat()], [cat(1, 3)], 1, damage: 7)
    try await check("anomaly control", [cat(1, 2)], [cat(1, 2, "s")], -1)
    try await check(
      "anomaly shield reborn", [cat(1, 2)], [cat(1, 2, "s")], 0, anomaly: "BG27_Anomaly_726")
    try await check("redemption control", [cat(1, 2)], [cat()], 1, damage: 7)
    try await check("redemption returns", [cat(1, 2)], [cat()], 0, secret: "TB_Bacon_Secrets_10")
    try await check("deathrattle blast", [unit("BG_DAL_775"), cat()], [cat(7, 3)], 0)
    try await check(
      "blast vs shield ally", [unit("BG_DAL_775"), cat(1, 1, "s")], [cat(7, 3)], 1, damage: 7)
    try await check(
      "blast double vs shield ally", [unit("BG_DAL_775"), cat(1, 1, "s"), unit(baron)], [cat(7, 3)],
      1, damage: 11)
    try await check("ice block healthy control", [cat(2, 2)], [cat()], 1, damage: 7, hp: 8)
    try await check(
      "cap with ice block", [unit(bones), unit(baron)], [cat()], 1, damage: 5,
      secret: "TB_Bacon_Secrets_12", cap: 5, alive: 8, turn: 3, hp: 6)
    try await check(
      "endgame no cap", [unit(bones), unit(baron)], [cat()], 1, damage: 15, cap: 0, alive: 2,
      turn: 12, hp: 6, lethal: true)
    try await check(
      "quest opponent one health", [cat()], [cat()], 1, damage: 7, reward: "BG33_Reward_003")
    try await check(
      "bones + golden Khadgar", [unit(bones), unit("TB_BaconUps_034")], [cat()], 1, damage: 15)
    try await check(
      "Rat Pack + golden Khadgar", [unit("BG_CFM_316"), unit("TB_BaconUps_034")], [cat(2, 2)], 1,
      damage: 15)
    try await check(
      "Macaw + bones + golden Titus + tombs", [unit("BGS_078"), unit(bones), unit(goldBaron)],
      [cat()], 1, damage: 20, reward: ritual)
    try await check(
      "Macaw no deathrattle target", [unit("BGS_078"), cat(), unit(goldBaron)], [cat()], 1,
      damage: 16, reward: ritual)
    try await check(
      "duos backup mirror", [cat()], [cat()], 0, reserve: ([unit(bones)], [unit(bones)]))
    try await check(
      "duos backup deathrattle", [cat()], [cat()], 1,
      reserve: ([unit(bones), unit(baron)], [cat()]))
    try await check(
      "duos backup Leeroy", [cat()], [cat()], 0, reserve: ([unit("BG23_318")], [cat(20, 100, "s")]))
    try await check(
      "duos backup reborn", [cat()], [cat()], -1,
      reserve: ([unit("BG23_318")], [cat(20, 100, "rs")]))
    try await check("duos second wave", [cat(2, 3)], [cat()], -1, reserve: ([cat()], [cat(10, 20)]))
    try await check(
      "duos second wave poison", [cat(2, 3)], [cat()], 0, reserve: ([cat(1, 1, "p")], [cat(10, 20)])
    )
    try await check(
      "hero shield plus deathrattle", [unit(bones)], [cat()], 1, damage: 7, hero: wind)
    try await check(
      "hero shield plus reborn plus ice block", [unit(bones, nil, nil, "r")], [cat()], 1, damage: 0,
      hero: wind, secret: "TB_Bacon_Secrets_12", hp: 7)
    if CommandLine.arguments.contains("--expanded") {
      // A single shield provides one extra hit. For two 1-attack bodies this shifts
      // the tie point by exactly one, independent of which side normally attacks first.
      for a in 1...5 {
        for b in 1...6 {
          if !(a == 1 && b <= 2) {
            try await check(
              "charge matrix \(a)v\(b)", [cat(1, a)], [cat(1, b)], (a + 1 - b).signum(),
              reward: "BG33_Reward_003")
          }
          try await check(
            "shield control \(a)v\(b)", [cat(1, a, "s")], [cat(1, b)], (a + 1 - b).signum())
        }
      }
      // The passive multiplier has no attack and enough health to survive until
      // all tokens trade. Each 1/1 is one additional point of minion damage.
      for hp in 2...8 {
        try await check(
          "Khadgar breakpoint \(hp)", [unit(bones), unit("BG_DAL_575", 0, 8)], [cat(1, hp)],
          hp <= 5 ? 1 : -1, damage: hp <= 5 ? 14 - hp : nil)
        try await check(
          "gold Khadgar breakpoint \(hp)", [unit(bones), unit("TB_BaconUps_034", 0, 8)],
          [cat(1, hp)], hp <= 7 ? 1 : -1, damage: hp <= 7 ? 16 - hp : nil)
        try await check(
          "Titus breakpoint \(hp)", [unit(bones), unit(baron, 0, 8)], [cat(1, hp)],
          hp <= 5 ? 1 : -1, damage: hp <= 5 ? 16 - hp : nil)
      }
      for hp in [1, 5, 6, 7, 8, 10, 15, 16, 17] {
        if hp != 7 && hp != 8 {
          try await check(
            "ice block hp \(hp)", [cat(2, 2)], [cat()], 1, damage: hp <= 7 ? 0 : 7,
            secret: "TB_Bacon_Secrets_12", hp: hp)
        }
        if hp == 6 { continue }
        try await check(
          "capped hp \(hp)", [unit(bones), unit(baron)], [cat()], 1, damage: 5, cap: 5, alive: 8,
          turn: 3, hp: hp, lethal: hp <= 5)
        try await check(
          "partial hp \(hp)", [unit(bones), unit(baron)], [cat()], 1, damage: 5, cap: 5, alive: 2,
          turn: 3, hp: hp, lethal: hp <= 5)
      }
      func magnet(_ count: Int, reborn: Bool = false) -> BGUnit {
        var bot = unit("BG_BOT_312t", 1 + 3 * count, 1 + 2 * count)
        bot.enchantments = (0..<count).map { _ in effect("BG_BOT_312e") }
        bot.reborn = reborn
        return bot
      }
      try await check("microbot control", [magnet(0)], [cat()], 0)
      try await check("magnetic deathrattle", [magnet(1)], [cat(3, 4)], 1, damage: 9)
      try await check("double magnetic", [magnet(2)], [cat(5, 7)], 1, damage: 12)
      try await check("magnetic Titus", [magnet(1), unit(baron)], [cat(3, 4)], 1, damage: 17)
      try await check("magnetic tombs", [magnet(1)], [cat(3, 4)], 1, damage: 12, reward: ritual)
      try await check("magnetic reborn", [magnet(1, reborn: true)], [cat(3, 4)], 1, damage: 10)
      // A permanent aura must affect the intended race and must not leak to
      // an unrelated race. All bodies trade deterministically.
      for (id, race) in [
        ("BG_CFM_315t", "beast"), ("BG_BOT_312t", "mech"), ("BG_ICC_026t", "undead"),
        ("BG21_015", "dragon"),
      ] {
        try await check(
          "Goldrinn \(race)", [unit("BGS_018"), unit(id, 1, 1)], [cat(6, 13)],
          race == "beast" ? 1 : -1)
        try await check(
          "Goldrinn tombs \(race)", [unit("BGS_018"), unit(id, 1, 1)], [cat(6, 19)],
          race == "beast" ? 1 : -1, reward: ritual)
        try await check(
          "Plaguerunner \(race)", [unit("BG34_690"), unit(id, 1, 1)], [cat(3, 10)],
          race == "undead" ? 0 : -1)
        try await check(
          "Plaguerunner tombs \(race)", [unit("BG34_690"), unit(id, 1, 1)], [cat(3, 13)],
          race == "undead" ? 0 : -1, reward: ritual)
        var evoker = unit("BG32_822", 0, 1)
        evoker.scripts = [1: 3, 2: 3]
        try await check(
          "Fire Forged \(race)", [unit(id, 1, 1), evoker], [cat(1, 4)], 1,
          damage: race == "dragon" ? 14 : 12)
      }
      let deathwing = "TB_BaconShop_HERO_52"
      try await check("Deathwing symmetric", [cat(1, 3)], [cat(1, 2)], 0, hero: deathwing)
      try await check(
        "Deathwing shield", [cat(1, 1, "s")], [cat(1, 3)], 1, damage: 7, hero: deathwing)
      try await check("Deathwing venom", [cat(1, 1, "v")], [cat(0, 20)], 0, hero: deathwing)
      try await check("Deathwing control", [cat(1, 3)], [cat(1, 2)], 1, damage: 7)
      try await check(
        "Tamsin lowest attack", [cat(1, 1), cat(2, 1)], [cat(1, 4)], 1, hero: "BG20_HERO_282")
      try await check("Tamsin control", [cat(1, 1), cat(2, 1)], [cat(1, 4)], -1)
      try await check(
        "Illidan both edges", [cat(), cat()], [cat(2, 5)], 0, hero: "TB_BaconShop_HERO_08")
      try await check(
        "Illidan outside threshold", [cat(), cat()], [cat(2, 7)], -1, hero: "TB_BaconShop_HERO_08")
      try await check(
        "Alakir + Leeroy", [unit("BG23_318")], [cat(20, 6)], 1, damage: 11, hero: wind)
      // Reborn restores base attack. A reborn Tabby deals one to the 6/2
      // Leeroy after shield is gone. A reborn 4-attack body kills him.
      try await check(
        "Alakir + Leeroy reborn", [unit("BG23_318")], [cat(20, 6, "r")], 1, damage: 11, hero: wind)
      try await check(
        "Alakir + Leeroy lethal reborn", [unit("BG23_318")], [unit("BG36_308", 20, 6, "r")], 0,
        hero: wind)

    }

    func hydra() -> [BGUnit] { [unit("BG_LOOT_078", 1, 1), cat(0), cat(0), cat(0)] }
    try await check("cleave center", hydra(), [cat(), cat(1, 1, "t"), cat()], 1)
    try await check("cleave edge", hydra(), [cat(1, 1, "t"), cat(), cat()], -1)
    try await check("cleave hidden taunt", hydra(), [cat(), cat(1, 1, "th"), cat()], -1)
    // Only the middle of three equally likely targets clears the whole board.
    try await check("cleave random", hydra(), [cat(), cat(), cat()], 1, probability: 1.0 / 3)
    print("TOTAL", count, "runs", trials, "battles", failures.count, "failures", failures)
    if !failures.isEmpty { exit(1) }
  }
  enum Failure: Error {
    case invalid, missingEngineData
    case missingPower(String)
  }
}
