import Foundation
import JavaScriptCore

/// Only live odds compete with the game for CPU. Leave the offline simulator
/// and explicitly selected trial counts alone.
struct BGLiveBudget {
  let constrained:Bool
  let defaultTrials:Double
  init(memory:UInt64, cores:Int, powerSaving:Bool) {
    constrained = powerSaving || memory <= (8 << 30) || cores <= 4
    defaultTrials = constrained ? 5000 : memory <= (16 << 30) ? 15000 : 49999
  }
  static var current:Self {
    let info = ProcessInfo.processInfo
    return Self(memory:info.physicalMemory,cores:info.activeProcessorCount,
      powerSaving:info.isLowPowerModeEnabled || info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue)
  }
}

// Load the separately installed package on a worker. Never evaluate log text,
// imported statistics or downloaded card JSON as JavaScript.
actor BGEngine {
  static let shared = BGEngine()
  private var context: JSContext?
  private func open() -> JSContext? {
    if let context { return context }
    let dir = ReferenceLibraryCache.directoryURL.appendingPathComponent("bg-engine")
    guard
      let rawSource = try? String(
        contentsOf: dir.appendingPathComponent("engine.js"), encoding: .utf8),
      let source = BGEngineCompatibility.source(rawSource),
      let cards = try? String(
        contentsOf: dir.appendingPathComponent("cards.json"), encoding: .utf8),
      let js = JSContext()
    else { return nil }
    js.evaluateScript(
      "var process={env:{}},console={log:()=>{},error:()=>{},warn:()=>{},debug:()=>{},info:()=>{}},self=globalThis,window=globalThis,performance={now:()=>Date.now()}"
    )
    js.evaluateScript(source)
    guard js.exception == nil, let json = JSValue(object: cards, in: js) else { return nil }
    js.evaluateScript("(s)=>loadCards(JSON.parse(s))")?.call(withArguments: [json])
    guard js.exception == nil else { return nil }
    context = js
    return js
  }
  static let limit = 49_999

  nonisolated static func side(_ round: BGRound, seat: Int, friendly: Bool) -> [String: Any] {
    let hero = round.players.first { $0.id == seat }
    let effects = (friendly ? round.friendlyEffects : round.enemyEffects) ?? BGSideEffects()
    func card(_ effect: BGEffect) -> [String: Any] {
      var row: [String: Any] = ["entityId": effect.id, "cardId": effect.card]
      for (i, value) in effect.values { row["scriptDataNum\(i)"] = value }
      return row
    }
    func enchant(_ e: BGEffect) -> [String: Any] {
      [
        "cardId": e.card, "originEntityId": e.id, "timing": e.id,
        "tagScriptDataNum1": e.values[1] ?? 0, "tagScriptDataNum2": e.values[2] ?? 0,
      ]
    }
    func piece(_ u: BGUnit) -> [String: Any] {
      var row: [String: Any] = [
        "entityId": u.id, "cardId": u.card, "attack": u.attack, "health": u.health,
        "maxHealth": max(u.health, u.maxHealth ?? 0), "taunt": u.taunt,
        "divineShield": u.shield, "poisonous": u.poison, "venomous": u.venom, "reborn": u.reborn,
        "windfury": u.windfury, "stealth": u.stealth ?? false,
        "enchantments": (u.enchantments ?? []).map(enchant),
      ]
      for (i, value) in u.scripts ?? [:] { row["scriptDataNum\(i)"] = value }
      return row
    }
    let powers: [[String: Any]] = effects.powers.map { hp in
      [
        "cardId": hp.card, "entityId": hp.id, "used": hp.used, "info": hp.values[1] ?? 0,
        "info2": hp.values[2] ?? 0,
      ]
    }
    var player: [String: Any] = [
      "friendly": friendly, "entityId": seat + 100000, "cardId": hero?.hero ?? "",
      "hpLeft": hero?.health ?? 30, "tavernTier": hero?.tier ?? 1, "heroPowers": powers,
      "questEntities": [], "questRewards": effects.rewards.map { $0.card },
      "questRewardEntities": effects.rewards.map(card),
      "hand": effects.hand.map(piece), "enchantments": effects.enchantments.map(enchant),
      "trinkets": effects.trinkets.map(card), "secrets": effects.secrets.map(card),
      "globalInfo": effects.counters,
    ]
    if let power = effects.powers.first?.card ?? hero?.power { player["heroPowerId"] = power }
    return ["player": player, "board": (friendly ? round.mine : round.theirs).map(piece)]
  }

  // The JS iterator is synchronous. Use small independent batches to publish
  // useful odds quickly and check for a stage change between batches.
  func run(
    _ round: BGRound, me: Int, tribes: [String] = [], trials: Int = BGEngine.limit, maxSeconds: Double = 12,
    partners: BGRound? = nil, allowBasic: Bool = true, liveBudget:BGLiveBudget? = nil,
    progress: (@Sendable (BGForecast) async -> Void)? = nil
  ) async -> BGForecast {
    let budget = min(Self.limit, max(0, trials))
    guard budget > 0, !Task.isCancelled else { return BGForecast() }
    guard let js = open() else { return allowBasic ? BGForecast.run(round, me: me, trials: min(2000, budget)) : BGForecast() }
    var state: [String: Any] = [
      "currentTurn": round.id, "anomalies": round.anomalies ?? [],
      "numberOfPlayersAlive": max(2, round.players.filter { $0.health > 0 }.count),
    ]
    let races = Dictionary(
      uniqueKeysWithValues: zip(BGStore.tribes, [20, 15, 24, 18, 17, 14, 92, 23, 43, 11, 126]))
    let valid = tribes.compactMap { races[$0] }
    if valid.count >= 5 { state["validTribes"] = valid }
    var input: [String: Any] = [
      "playerBoard": Self.side(round, seat: round.firstFriendly ?? me, friendly: true),
      "opponentBoard": Self.side(round, seat: round.rival, friendly: false), "gameState": state,
    ]
    if let partners = partners ?? round.reserves {
      if let ally = partners.players.first(where: { $0.id != partners.rival }) {
        input["playerTeammateBoard"] = Self.side(partners,seat:ally.id,friendly:true)
      }
      if partners.players.contains(where: { $0.id == partners.rival }) {
        input["opponentTeammateBoard"] = Self.side(partners,seat:partners.rival,friendly:false)
      }
    }
    var total = BGForecast()
    let start = ProcessInfo.processInfo.systemUptime
    let constrained = liveBudget?.constrained == true
    var lastUpdate:Double?
    var attempted = 0
    while attempted < budget && !Task.isCancelled
      && ProcessInfo.processInfo.systemUptime - start < maxSeconds
    {
      let n = min(attempted == 0 ? 512 : (constrained ? 1024 : 4096), budget - attempted)
      input["options"] =
        [
          "numberOfSimulations": n, "engine": "typescript", "includeOutcomeSamples": false,
          "intermediateResults": 0, "maxAcceptableDuration": constrained ? 240 : 620, "skipInfoLogs": true,
          "explicitCap": round.cap, "applyDamageCap": round.cap > 0, "applyIceBlock": true,
        ] as [String: Any]
      js.exception = nil
      guard
        let text = js.objectForKeyedSubscript("battle")?.call(withArguments: [input])?.toString(),
        let result = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
      else {
        if total.count == 0 && allowBasic { return BGForecast.run(round, me: me, trials: min(2000, budget - n)) }
        break
      }
      func number(_ key: String) -> Int { result[key] as? Int ?? 0 }
      let completed = number("won") + number("lost") + number("tied")
      let used = max(completed, number("simulationsRun"))
      guard used > 0 && used <= n else { break }
      attempted += used
      total.wins += number("won")
      total.losses += number("lost")
      total.ties += number("tied")
      total.kills += number("wonLethal")
      total.deaths += number("lostLethal")
      total.dealt += number("damageWon")
      total.taken += number("damageLost")
      if let range = result["damageWonRange"] as? [String: Int] {
        total.dealtMin = min(total.dealtMin, range["min"] ?? Int.max)
        total.dealtMax = max(total.dealtMax, range["max"] ?? 0)
      }
      if let range = result["damageLostRange"] as? [String: Int] {
        total.takenMin = min(total.takenMin, range["min"] ?? Int.max)
        total.takenMax = max(total.takenMax, range["max"] ?? 0)
      }
      total.engine = "Firestone " + (result["simulatorVersion"] as? String ?? "")
      let now = ProcessInfo.processInfo.systemUptime
      if !Task.isCancelled, let progress,
         liveBudget == nil || lastUpdate.map({ now - $0 >= 0.4 }) ?? true {
        await progress(total)
        lastUpdate = now
      }
      if liveBudget != nil, attempted < budget {
        try? await Task.sleep(nanoseconds:constrained ? 60_000_000 : 12_000_000)
      }
    }
    return total
  }
}
