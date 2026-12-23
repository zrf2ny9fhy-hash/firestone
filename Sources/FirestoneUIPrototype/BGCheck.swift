import Foundation
import SwiftUI

enum BGCheck {
  @MainActor static func run(_ paths: [String]) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = BGStore(root: root)
    let a = BGUnit(id: 1, card: "BG28_590", attack: 12, health: 12)
    let b = BGUnit(id: 2, card: "BG36_098", attack: 1, health: 1)
    let round = BGRound(id: 1, rival: 2, mine: [a], theirs: [b], players: [], cap: 1)
    let result = BGForecast.run(round, me: 1, trials: 20)
    precondition(result.wins == 20 && result.dealt == 20)
    var sample = BGGame(
      id: "fixture", start: Date(timeIntervalSince1970: 1), mode: "GT_BATTLEGROUNDS")
    sample.me = 1
    sample.rounds = [round]
    sample.hero = "test"
    store.record(sample)
    precondition(store.complete.isEmpty)
    sample.ended = true
    sample.placement = 1
    sample.before = 100
    sample.after = 112
    store.record(sample)
    store.record(sample)
    let check = BGStore(root: root)
    precondition(
      check.complete.count == 1 && check.complete.first == sample
        && check.complete.first?.change == 12)
    store.saveForecast(result,gameID:sample.id,round:1)
    let restored = BGStore(root:root)
    precondition(restored.merge(sample).rounds.first?.forecast == result)
    precondition(restored.games.count == 1)
    print("PASS SQLite forecast persisted and preserved on log replay")
    var first = sample
    first.tribes = ["Demons", "Mechs"]
    let single = BGTribeImpact.best(imported: nil, samples: [first, sample])
    precondition(single.map(\.tribe) == first.tribes && single.allSatisfy { $0.improvement == 0 })
    var second = sample
    second.placement = 5
    second.tribes = ["Dragons", "Mechs"]
    let local = BGTribeImpact.best(imported: nil, samples: [first, second, sample])
    precondition(local.count == 1 && local.first?.tribe == "Demons" && local.first?.improvement == 2)
    let json = """
      {"id":"hero","tribeStats":[{"tribe":"Dragons","impactAveragePosition":-0.15},
        {"tribe":"Mechs","impactAveragePosition":0.1},{"tribe":"Beasts","impactAveragePosition":-0.3}]}
      """
    let stat = try JSONDecoder().decode(BGImport.Stat.self, from: Data(json.utf8))
    let imported = BGTribeImpact.best(imported: stat, samples: [])
    precondition(imported.map(\.tribe) == ["Beasts", "Dragons"])
    precondition(imported.map { $0.fraction(maximum: 0.3) } == [1, 0.5])
    precondition(imported[0].fraction(maximum: 0) == 0)
    let legacy = BGTribeImpact.best(imported: .init(id: "hero", tribes: ["Beasts"]), samples: [])
    precondition(legacy.count == 1 && legacy[0].improvement == 0)
    print("Tribe badges OK")
    let feed = LiveFeed()
    print("PASS BG database resume, deduplication, result, combat, cap")
    var tribes = [String]()
    for path in paths where !path.hasPrefix("--") {
      if path.hasSuffix(".png"),
        let img = NSImage(contentsOfFile: path)?.cgImage(
          forProposedRect: nil, context: nil, hints: nil)
      {
        tribes = BGTribeVision.read(img)
        print("Tribes", tribes)
        continue
      }
      var tail = LogTail()
      var power = BGPower()
      let dir = URL(fileURLWithPath: path)
      for line in try tail.lines(dir.appendingPathComponent("Power.log")) {
        power.consume(line, session: dir)
      }
      guard let frame = power.frame else {
        print("no BG")
        continue
      }
      var g = frame.game
      if dir.lastPathComponent.hasPrefix("Hearthstone_") {
        let mirror = root.appendingPathComponent(dir.lastPathComponent)
        try FileManager.default.createDirectory(at: mirror, withIntermediateDirectories: true)
        for file in ["Power.log", "LoadingScreen.log"] {
          let data = try Data(contentsOf: dir.appendingPathComponent(file))
          if file == "Power.log" {
            try data.prefix(Int(tail.offset)).write(to: mirror.appendingPathComponent(file))
          } else {
            try data.write(to: mirror.appendingPathComponent(file))
          }
        }
        guard let snap = await feed.poll(root: root), snap.battleground?.game == g else {
          throw CocoaError(.fileReadCorruptFile)
        }
        precondition(snap.phase.isEmpty && snap.completed.isEmpty)
        store.update(snap)
        if g.ended { precondition(store.games.contains(where: { $0.id == g.id })) }
        print("PASS BG live feed and isolation")
      }
      if CommandLine.arguments.contains("--save-bg-result") && g.ended {
        if tribes.count >= 5 { g.tribes = tribes }
        BGStore.shared.record(BGStore.shared.merge(g))
        precondition(BGStore.shared.games.contains(where: { $0.id == g.id }))
      }
      print(
        g.mode, g.me, g.hero, g.offers, g.players.count, frame.turn, frame.shop.count, g.ended,
        g.placement ?? -1)
      if let r = g.rounds.last {
        let o = await BGEngine.shared.run(r, me: g.me, tribes: tribes, trials: 100)
        print(o.engine, o.count, o.wins, o.ties, o.losses)
      }
      let sides = g.rounds.flatMap { [$0.friendlyEffects,$0.enemyEffects].compactMap { $0 } }
      let units = g.rounds.flatMap { $0.mine + $0.theirs }
      print("effects",sides.flatMap(\.powers).count,"powers",units.flatMap { $0.enchantments ?? [] }.count,"buffs",sides.flatMap(\.hand).count,"hand")
      for r in g.rounds {
        let outcome = await BGEngine.shared.run(r,me:g.me,tribes:g.tribes,trials:100)
        print("replay",r.id,outcome.engine,outcome.count,r.hud?.actions ?? -1)
        print(
          r.id, r.rival, r.mine.map(\.card), r.theirs.map(\.card), r.damage ?? -999, r.attacks.count
        )
      }
    }
  }
}
