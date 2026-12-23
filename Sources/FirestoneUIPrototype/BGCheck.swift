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
    try checkRating(root:root.appendingPathComponent("rating"))
    if paths.contains("--check-recovery") {
      let recovered = BGRecovery.recover(BGStore.shared.games,root:URL(fileURLWithPath:"/Applications/Hearthstone/Logs"))
      for game in recovered {
        print("recovered",game.segments?.count ?? 0,"segments",game.rounds.count,"rounds",game.lastTurn ?? 0,"turn",game.placement ?? 0,"place")
      }
    }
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
        if line.contains("GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS"), let f = power.frame {
          print("snapshot turn", f.turn, "segments", f.game.segments?.count ?? 1)
        }
      }
      guard let frame = power.frame else {
        print("no BG")
        continue
      }
      var g = frame.game
      print("turn",frame.turn,"rounds",g.rounds.count,"segments",g.segments?.count ?? 1)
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
        precondition(snap.phase.isEmpty && snap.completed.allSatisfy { $0.match.constructed && $0.key != g.id })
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

  @MainActor static func checkRating(root:URL) throws {
    let book = BGStore(root:root)
    let now = Date()
    book.update(LiveSnapshot(scene:"BACON"))
    book.lobbyScore(2557,now:now)
    var g = BGGame(id:"first",start:now,mode:"GT_BATTLEGROUNDS",me:2,hero:"A",seed:9876)
    g.lastTurn = 5
    g.rounds = [BGRound(id:5,rival:1,mine:[],theirs:[],players:[],cap:0)]
    book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:g,turn:5)))
    precondition(book.live?.game.before == 2557)
    book.markReconnect(gameID:g.id,round:5)
    var resumed = BGGame(id:"second",start:now.addingTimeInterval(5),mode:g.mode,me:2,hero:"A",seed:9876)
    resumed.lastTurn = 6
    book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:resumed,turn:6)))
    precondition(book.games.count == 1 && book.live?.game.id == "first" && book.live?.game.rounds.count == 1)
    resumed.ended = true
    resumed.placement = 7
    book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:resumed,turn:6)))
    book.update(LiveSnapshot(scene:"BACON"))
    book.lobbyScore(2508,now:now.addingTimeInterval(10))
    let read = BGStore(root:root)
    let result = read.complete.first
    precondition(read.complete.count == 1 && result?.ratingBefore == 2557 && result?.ratingAfter == 2508)
    precondition(result?.change == -49 && result?.placementLabel == "7th")
    precondition(BGRatingVision.number("2,557") == 2557 && BGRatingVision.number("−49",signed:true) == -49)
    precondition(BGRatingVision.number("Turn 7") == nil && BGRatingVision.number("12",signed:true) == nil)
    print("PASS same-match resume, SQLite placement and pre/post MMR")
    let session = URL(fileURLWithPath:"/tmp/Hearthstone_2026_01_01_09_00_00")
    var power = BGPower()
    for (i,seed) in [1234,1234,5678].enumerated() {
      func send(_ text:String) {
        power.consume("D 09:0\(i):01.0000000 GameState.DebugPrintPower() - "+text,session:session)
      }
      send("CREATE_GAME")
      send("GameEntity EntityID=7")
      send("tag=TURN value=\(i == 0 ? 10 : i == 1 ? 11 : 1)")
      send("tag=GAME_SEED value=\(seed)")
      send("Player EntityID=8")
      send("tag=PLAYER_ID value=2")
      power.consume("D 09:0\(i):01.0000000 GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS",session:session)
      let frame = power.frame!
      precondition(frame.turn == [5,6,1][i])
      precondition((frame.game.segments?.count ?? 1) == [1,2,1][i])
    }
    print("PASS snapshot before mode, same seed and independent new game")
  }
}
