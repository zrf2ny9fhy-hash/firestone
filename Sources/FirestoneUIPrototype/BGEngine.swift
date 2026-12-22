import Foundation
import JavaScriptCore

// Load the separately installed package on a worker. Never evaluate log text,
// imported statistics or downloaded card JSON as JavaScript.
actor BGEngine {
  static let shared = BGEngine()
  private var context: JSContext?
  private func open() -> JSContext? {
    if let context { return context }
    let dir = ReferenceLibraryCache.directoryURL.appendingPathComponent("bg-engine")
    guard
      let source = try? String(
        contentsOf: dir.appendingPathComponent("engine.js"), encoding: .utf8),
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
  func run(_ round: BGRound, me: Int, tribes: [String] = [], trials: Int = 8000) -> BGForecast {
    var fallback = BGForecast.run(round, me: me, trials: 1)
    func side(_ seat: Int, _ units: [BGUnit], _ friendly: Bool) -> [String: Any] {
      let hero = round.players.first { $0.id == seat }
      var player: [String: Any] = [
        "friendly": friendly, "entityId": seat + 100000, "cardId": hero?.hero ?? "",
        "hpLeft": max(1, hero?.health ?? 30), "tavernTier": hero?.tier ?? 1, "heroPowers": [],
        "questEntities": [], "hand": [],
      ]
      if let power = hero?.power { player["heroPowerId"] = power }
      let pieces: [[String: Any]] = units.map { u in
        [
          "entityId": u.id, "cardId": u.card, "attack": u.attack, "health": u.health,
          "taunt": u.taunt,
          "divineShield": u.shield, "poisonous": u.poison, "venomous": u.venom, "reborn": u.reborn,
          "windfury": u.windfury,
        ]
      }
      return ["player": player, "board": pieces]
    }
    let options: [String: Any] = [
      "numberOfSimulations": trials, "engine": "typescript", "includeOutcomeSamples": false,
      "maxAcceptableDuration": 1400, "skipInfoLogs": true, "applyDamageCap": round.cap > 0,
    ]
    var state: [String: Any] = [
      "currentTurn": round.id,
      "numberOfPlayersAlive": max(2, round.players.filter { $0.health > 0 }.count),
    ]
    let tribeIDs = Dictionary(
      uniqueKeysWithValues: zip(BGStore.tribes, [20, 15, 24, 18, 17, 14, 92, 23, 43, 11, 126]))
    if tribes.count >= 5 { state["validTribes"] = tribes.compactMap { tribeIDs[$0] } }
    let input: [String: Any] = [
      "playerBoard": side(me, round.mine, true),
      "opponentBoard": side(round.rival, round.theirs, false),
      "options": options, "gameState": state,
    ]
    if let js = open(),
      let text = js.objectForKeyedSubscript("battle")?.call(withArguments: [input])?.toString(),
      let result = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    {
      func get(_ key: String) -> Int { result[key] as? Int ?? 0 }
      fallback.wins = get("won")
      fallback.losses = get("lost")
      fallback.ties = get("tied")
      fallback.kills = get("wonLethal")
      fallback.deaths = get("lostLethal")
      fallback.dealt = get("damageWon")
      fallback.taken = get("damageLost")
      fallback.engine = "Firestone " + (result["simulatorVersion"] as? String ?? "")
      if fallback.count > 0 { return fallback }
    }
    return BGForecast.run(round, me: me)
  }
}
