import Foundation
import SwiftUI

enum BGCheck {
  @MainActor static func run(_ paths: [String]) async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try await checkLearner()
    let cat = "BG_CFM_315"
    let blank = BGTavernCard.imageURL(BGTavernCard.bundled[cat]?.art)
    let tiger = OfficialArt.url("CFM_315",face:false)
    precondition(tiger != nil && tiger != blank)
    precondition(OfficialArt.banner(cat,preferred:blank) == tiger && OfficialArt.url(cat,face:false) == tiger)
    precondition(OfficialArt.banner("TB_BaconUps_093",preferred:nil) == tiger)
    precondition(OfficialArt.banner("BG_CFM_315t",preferred:nil) != tiger)
    precondition(OfficialArt.url(cat,face:true) == BGTavernCard.imageURL(BGTavernCard.bundled[cat]?.normal))
    print("PASS Alleycat banner fallback preserves token and Battlegrounds face")
    func canvas(_ w:Int,_ h:Int) -> CGImage {
      CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    }
    let portrait = BGUnitArt.portrait(canvas(404,558))
    precondition(portrait?.width == 164 && portrait?.height == 194)
    precondition(BGUnitArt.portrait(canvas(243,64)) == nil && BGUnitArt.portrait(canvas(256,256)) == nil)
    precondition(BGUnitArt.offset(ratio:1,height:60) == 0 && BGUnitArt.offset(ratio:243.0/64,height:60) < 0)
    print("PASS Battlegrounds replay portraits distinguish full faces, tokens and deck strips")
    let aranna = BGHeroArtStore.heroImage(heroID:"TB_BaconShop_HERO_59")?.tiffRepresentation
    let unleashed = BGHeroArtStore.heroImage(heroID:"TB_BaconShop_HERO_59t")?.tiffRepresentation
    precondition(aranna != nil && unleashed != nil && aranna != unleashed)
    precondition(BGHeroArtStore.heroImage(heroID:"TB_BaconShop_HERO_59t_SKIN_A")?.tiffRepresentation == unleashed)
    print("PASS Aranna base, transformed and transformed skin portraits")
    checkTurnActivity()
    checkFinalOdds(root:root.appendingPathComponent("final-odds"))
    let store = BGStore(root: root)
    try await checkStats(root:root.appendingPathComponent("stats"),online:paths.contains("--check-stats-api"))
    let a = BGUnit(id: 1, card: "BG28_590", attack: 12, health: 12)
    let b = BGUnit(id: 2, card: "BG36_098", attack: 1, health: 1)
    let round = BGRound(id: 1, rival: 2, mine: [a], theirs: [b], players: [], cap: 1)
    let result = BGForecast.run(round, me: 1, trials: 20)
    precondition(result.wins == 20 && result.dealt == 20)
    var sample = BGGame(
      id: "fixture", start: Date(timeIntervalSince1970: 1), mode: "GT_BATTLEGROUNDS")
    var early = sample, late = sample
    early.after = 1200
    late.id = "late"
    late.start = early.start.addingTimeInterval(400)
    late.after = 1250
    precondition(BGRatingHistory.series([sample],byDay:false).isEmpty)
    precondition(BGRatingHistory.series([early],byDay:true).count == 1)
    precondition(BGRatingHistory.series([late,sample,early],byDay:false).compactMap(\.ratingAfter) == [1200,1250])
    precondition(BGRatingHistory.series([late,sample,early],byDay:true).compactMap(\.ratingAfter) == [1250])
    precondition(BGCardCatalogView.impact(samples:[],baseline:4,count:3) == nil)
    precondition(BGCardCatalogView.impact(samples:[1,2],baseline:4,count:2) == nil)
    precondition(BGCardCatalogView.impact(samples:[1,2],baseline:4,count:3) == 2.5)
    print("PASS rating aggregation and card sample handling")
    sample.me = 1
    sample.rounds = [round]
    var detail = sample
    var reportFirst = round
    reportFirst.players = BGSimulationSetup().round.players
    reportFirst.damage = 2
    var third = reportFirst
    third.id = 3
    third.players.reverse()
    detail.rounds = [third,reportFirst,reportFirst]
    let report = BGMatchReport(detail)
    precondition(report.rounds.map(\.id) == [1,3] && report.bestStreak == 1)
    precondition(report.health(at:1).map(\.health) == [40,30] && report.health(at:2).isEmpty)
    precondition(BGMatchReport.turn(at:300,width:700,last:7,bars:false) == 3)
    precondition(BGMatchReport.turn(at:700,width:700,last:7,bars:true) == 7)
    precondition(BGMatchReport.turn(at:-1,width:700,last:7,bars:false) == nil)
    var personalGame = sample
    personalGame.id = "another"
    personalGame.start = Date(timeIntervalSince1970:2)
    personalGame.rounds[0].forecast = BGForecast(wins:1,losses:3)
    personalGame.rounds[0].damage = 10
    detail.rounds[2].forecast = BGForecast(wins:0,losses:5)
    let samples = [sample,detail,personalGame]
    precondition(BGHeroMetric.combat.personal(samples) == [1:12.5])
    precondition(BGHeroMetric.board.personal(samples) == [1:24,3:24])
    precondition(BGHeroMetric.replays(samples).first?.id == personalGame.id)
    precondition(BGHeroMetric.replays([]).isEmpty)
    print("PASS hero profile forecast averages, missing turns, duplicate rounds, replay order")
    let full = (1...7).map { BGUnit(id:$0,card:"BGS_031",attack:$0,health:1) }
    let options = BGSimulationSetup.candidates(full)
    precondition(options.count == 22 && Set(options.map { $0.map(\.id) }).count == 22)
    var setup = BGSimulationSetup()
    setup.round.mine = full
    var hand = BGSideEffects()
    hand.hand = [BGUnit(id:9,card:"BG26_813t",attack:0,health:0)]
    setup.round.friendlyEffects = hand
    let saved = try JSONEncoder().encode(setup)
    let restoredSetup = try JSONDecoder().decode(BGSimulationSetup.self,from:saved)
    precondition(restoredSetup == setup && restoredSetup.valid)
    setup.round.mine.append(full[0])
    precondition(!setup.valid)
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
    var priorSpells = sample
    priorSpells.spellsByTurn = [1:["BG28_168","BG28_168"]]
    var continued = sample
    continued.rounds[0].id = 2
    continued.rounds[0].hud = BGRoundHUD(actions:0,peakApm:0,avgApm:0,counters:[:])
    continued.rounds[0].friendlyEffects = BGSideEffects()
    continued.spellsByTurn = [2:["BG28_168"],3:["BG28_168"]]
    continued.appendTo(priorSpells)
    continued.appendTo(priorSpells)
    precondition(continued.rounds.last?.hud?.counters["TAVERN_CASTS"] == 3)
    precondition(continued.rounds.last?.friendlyEffects?.counters["TavernSpellsCastThisGame"] == 3)
    precondition(continued.rounds.first == round)
    print("PASS reconnect preserves tavern spells through each combat only")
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
    let pick = BGHeroRecommendation.resolve(id:"hero",stat:stat,scale:BGHeroScale([stat]),history:[],tribes:["Dragons","Beasts","Beasts"])
    precondition(abs((pick.impact ?? 0) + 0.225) < 0.00001)
    first.ended = true
    first.spellsByTurn = [9:["spell"]]
    second.ended = true
    second.rounds = []
    second.spellsByTurn = nil
    let cohort = BGCardCatalogView.comparableGames([first,second],turn:9,duos:false)
    precondition(cohort.count == 1 && cohort.first?.placement == first.placement)
    let imported = BGTribeImpact.best(imported: stat, samples: [])
    precondition(imported.map(\.tribe) == ["Beasts", "Dragons"])
    precondition(imported.map { $0.fraction(maximum: 0.3) } == [1, 0.5])
    precondition(imported[0].fraction(maximum: 0) == 0)
    let legacy = BGTribeImpact.best(imported: .init(id: "hero", tribes: ["Beasts"]), samples: [])
    precondition(legacy.count == 1 && legacy[0].improvement == 0)
    print("Tribe badges OK")
    try checkRating(root:root.appendingPathComponent("rating"))
    try checkSettlement(root:root.appendingPathComponent("settlement"))
    try await checkConcession(root:root.appendingPathComponent("concession"))
    let library = ReferenceLibraryBackend()
    await library.loadIfNeeded(preferCachedUpdate:false)
    for (id,price) in [("BG37_Giant_300",1),("BG37_Giant_302",2)] {
      guard let m = library.minions.first(where:{ $0.id == id }) else { throw CocoaError(.fileReadCorruptFile) }
      precondition(m.matchesShop(tier:1,price:price) && !m.matchesShop(tier:m.tier,price:nil))
      precondition(!m.matchesShop(tier:m.tier,price:3-price))
    }
    let rows = BGCounterItem.rows(["NUM_TRIPLES":1,"PLAYER_TRIPLES":1,"TAVERN_CASTS":4,
                                   "NUM_SPELLS_PLAYED_THIS_GAME":0],settings:SettingsCenterBackend.shared)
    precondition(rows.count == 2 && rows.contains { $0.name == "酒馆法术" && $0.value == "4" })
    print("PASS timewarped shop prices vs tavern tiers and counter deduplication")
    let cards = BGTavernCard.bundled
    precondition(cards["BG21_HERO_020"]?.name == "厨师曲奇")
    precondition(cards.compactMap { $1.spell($0) }.count >= 80)
    let stats = [BGImport.Stat(id:"a",average:3.2,totalOffered:4,totalPicked:1),BGImport.Stat(id:"b",average:4.7)]
    let rec = BGHeroRecommendation.resolve(id:"a",stat:stats.first,scale:BGHeroScale(stats),history:[],tribes:[])
    precondition(rec.grade == "B" && rec.pick == 25 && rec.imported)
    let low = BGLiveBudget(memory:8 << 30,cores:8,powerSaving:false)
    precondition(low.constrained && low.defaultTrials == 5000)
    precondition(BGLiveBudget(memory:16 << 30,cores:8,powerSaving:false).defaultTrials == 15000)
    precondition(BGLiveBudget(memory:32 << 30,cores:10,powerSaving:false).defaultTrials == 49999)
    precondition(BGLiveBudget(memory:32 << 30,cores:10,powerSaving:true).constrained)
    let guide = BGImport.Stat(id:"one",cards:["a","a","unknown","b"],addons:["b"," c ","c"])
    let verified = BGCompositionCards(guide) { ["a","b","c"].contains($0) }
    let other = BGCompositionCards(BGImport.Stat(id:"two",cards:["c"],addons:["a"])) { _ in true }
    precondition(verified.core == ["a","b"] && verified.addons == ["c"] && verified.incomplete)
    precondition(other.core == ["c"] && other.addons == ["a"] && !other.incomplete)
    print("PASS live simulation budgets and composition card identity, priority and filtering")
    let apm = BGImport.Stat(id:"murloc_apm",name:"Murloc_APM",strategy:"Cycle cards")
    precondition(apm.matchesComposition("鱼人") && apm.matchesComposition("murloc apm"))
    precondition(apm.compositionNote?.contains("铜须") == true)
    precondition(BGCompositionText.title(id:"x",name:"Beast Goldrinn’s Blessing") == "野兽 · 戈德林的祝福")
    precondition(BGCompositionText.title(id:"unknown",name:"自定义阵容") == "自定义阵容")
    precondition(BGImport.Stat(id:"mech_automaton",strategy:"中文攻略").compositionNote == "中文攻略")
    for (id,item) in BGCompositionText.glossary {
      precondition(BGCompositionText.title(id:id) == item.title && BGCompositionText.hasChinese(item.note))
    }
    print("PASS Chinese BG compositions, search aliases and imported guide priority")
    let area = CGRect(x:0,y:0,width:1512,height:864)
    for count in [2,4] {
      let slots = (0..<count).map { BGOfferLayout.frame(in:area,slot:$0,count:count,percent:150) }
      precondition(slots.allSatisfy { area.contains($0) })
      precondition(abs(slots.first!.midX+slots.last!.midX-area.width)<0.01)
      precondition(!slots[0].intersects(slots[1]))
    }
    for (w,h) in [(640,480),(800,900),(1024,768),(1280,720),(1512,866),(1512,949),(1920,1080),(2560,1080)] {
      let box = CGRect(x:-1300,y:73,width:w,height:h)
      let field = min(box.height,box.width * 0.75)
      for count in 1...4 {
        for percent in [50.0,100,150] {
          for zoom:CGFloat in [0.6,1,2] {
            var last = box.minX
            for slot in 0..<count {
              let hdr = BGOfferLayout.header(in:box,slot:slot,count:count,percent:percent,zoom:zoom)
              let row = BGOfferLayout.frame(in:box,slot:slot,count:count,percent:percent,zoom:zoom)
              precondition(box.contains(hdr) && box.contains(row) && hdr.minX >= last)
              precondition(abs(hdr.midX-row.midX) < 0.01 && hdr.minY > box.midY + 0.203*field)
              last = hdr.maxX
            }
          }
        }
      }
    }
    print("PASS BG hero headers and medals: 8 viewports, 1–4 slots, independent and global scales")
    var panel = BGHeroPanelState()
    panel.enter(gameID:"first",picking:true,autoOpen:true)
    precondition(panel.mode == .expanded)
    panel.toggle()
    panel.enter(gameID:"first",picking:true,autoOpen:true)
    precondition(panel.mode == .minimized)
    panel.toggle()
    precondition(panel.mode == .expanded)
    panel.mode = .dismissed
    panel.enter(gameID:"first",picking:true,autoOpen:true)
    precondition(panel.mode == .dismissed)
    panel.enter(gameID:"next",picking:true,autoOpen:true)
    precondition(panel.mode == .expanded)
    panel.enter(gameID:"next",picking:false,autoOpen:true)
    precondition(panel.mode == .dismissed)
    panel.enter(gameID:"compact",picking:true,autoOpen:false)
    precondition(panel.mode == .minimized)
    for count in [2,4] {
      for slot in 0..<count {
        let center = area.midX + (CGFloat(slot)-CGFloat(count-1)/2)*area.height*0.315
        for scale in [50.0,100,150] {
          let r = BGOfferLayout.frame(in:area,slot:slot,count:count,percent:scale)
          let hdr = BGOfferLayout.header(in:area,slot:slot,count:count,percent:scale)
          precondition(area.contains(hdr) && abs(hdr.midX-center) < 0.01 && hdr.minY > r.maxY)
          precondition(abs(r.midX-center)<0.01 && r.maxY < area.maxY-area.height*0.72)
        }
      }
    }
    print("PASS zhCN spells, hero scale, pick/minimize/restore/close, 2/4 offer alignment and reset")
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
      var net = LogTail(), events = BGConcessionLog()
      if let session = LiveFeed.date(dir) {
        for line in try net.lines(dir.appendingPathComponent("GameNetLogger.log")) { events.consume(line,session:session) }
      }
      for line in try tail.lines(dir.appendingPathComponent("Power.log")) {
        power.consume(line, session: dir)
        if line.contains("GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS"), let f = power.frame {
          print("snapshot turn", f.turn, "segments", f.game.segments?.count ?? 1)
        }
      }
      _ = power.resolveConcession(events,until:nil)
      guard let frame = power.frame else {
        print("no BG")
        continue
      }
      var g = frame.game
      print("turn",frame.turn,"rounds",g.rounds.count,"segments",g.segments?.count ?? 1)
      if dir.lastPathComponent.hasPrefix("Hearthstone_") {
        let mirror = root.appendingPathComponent(dir.lastPathComponent)
        try FileManager.default.createDirectory(at: mirror, withIntermediateDirectories: true)
        for file in ["Power.log", "LoadingScreen.log","GameNetLogger.log"] {
          if file == "GameNetLogger.log" && !FileManager.default.fileExists(atPath:dir.appendingPathComponent(file).path) { continue }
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
        if g.conceded == true && paths.contains("--check-concession") {
          var archived = g
          archived.conceded = nil
          archived.ended = false
          archived.placement = nil
          archived.finalPlaceConfirmed = nil
          let recovered = BGConcessionLog.recover([archived],root:root)
          precondition(recovered.count == 1 && recovered[0].placement == g.placement)
          print("PASS recovered archived concession, placement",recovered[0].placement ?? 0)
        }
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

  @MainActor static func checkConcession(root:URL) async throws {
    let dir = root.appendingPathComponent("Hearthstone_2026_01_01_23_59_00")
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    let power = dir.appendingPathComponent("Power.log")
    let network = dir.appendingPathComponent("GameNetLogger.log")
    func append(_ text:String, to file:URL) throws {
      let handle = try FileHandle(forWritingTo:file)
      defer { try? handle.close() }
      try handle.seekToEnd()
      try handle.write(contentsOf:Data(text.utf8))
    }
    let begin = ["CREATE_GAME","GameEntity EntityID=1","Player EntityID=2","tag=PLAYER_ID value=5",
      "FULL_ENTITY - Creating ID=104 CardID=Fixture","tag=CARDTYPE value=HERO","tag=ZONE value=PLAY",
      "tag=CONTROLLER value=5","tag=PLAYER_ID value=5","tag=PLAYER_LEADERBOARD_PLACE value=3"]
      .map { "D 23:59:05.1000000 GameState.DebugPrintPower() - "+$0+"\n" }.joined()
      + "D 23:59:05.1000000 GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS\n"
    let prior = "D 00:00:05.1000000 GameState.DebugPrintPower() - TAG_CHANGE Entity=104 tag=PLAYER_LEADERBOARD_PLACE value=4\n"
    let final = "D 00:00:05.9000000 GameState.DebugPrintPower() - TAG_CHANGE Entity=104 tag=PLAYER_LEADERBOARD_PLACE value=6\n"
    let action = "I 00:00:05.4000000 Player conceded the game\n"
    try (begin+prior).write(to:power,atomically:true,encoding:.utf8)
    try "I 23:59:02.0000000 Player conceded the game\nI 00:00:05.2000000 Opponent conceded the game\n"
      .write(to:network,atomically:true,encoding:.utf8)
    try "I 23:59:05.0000000 currMode=GAMEPLAY\n".write(to:dir.appendingPathComponent("LoadingScreen.log"),atomically:true,encoding:.utf8)
    let reader = LiveFeed()
    guard let first = await reader.poll(root:root), let saved = first.battleground?.game,
          !saved.ended else { throw CocoaError(.fileReadCorruptFile) }
    try append(action,to:network)
    guard let pending = await reader.poll(root:root), let conceded = pending.bgCompleted.first else {
      throw CocoaError(.fileReadCorruptFile)
    }
    precondition(conceded.hasResult && conceded.placement == nil && conceded.duration == 60)
    let store = BGStore(root:root)
    store.update(pending)
    precondition(store.results.count == 1 && store.complete.isEmpty)
    try append(final,to:power)
    guard let settled = await reader.poll(root:root) else { throw CocoaError(.fileReadCorruptFile) }
    store.update(settled)
    store.update(settled)
    let result = BGStore(root:root).complete
    precondition(result.count == 1 && result.first?.placement == 6 && result.first?.conceded == true)
    let recovered = BGConcessionLog.recover([saved],root:root)
    precondition(recovered.count == 1 && recovered.first?.placement == 6)
    let book = BGStore(root:root.appendingPathComponent("restart"))
    book.record(saved)
    book.recoverConcession(recovered[0])
    book.recoverConcession(recovered[0])
    precondition(book.complete.count == 1 && book.complete.first?.placement == 6)
    try append(begin.replacingOccurrences(of:"23:59:05",with:"00:01:00"),to:power)
    let replay = await LiveFeed().poll(root:root)
    precondition(replay?.bgCompleted.count == 1 && replay?.battleground?.game.ended == false)
    try "I 00:01:05.4000000 Player conceded the game\n".write(to:network,atomically:true,encoding:.utf8)
    let next = await LiveFeed().poll(root:root)
    precondition(next?.bgCompleted.count == 1 && next?.bgCompleted.first?.id != saved.id)
    precondition(BGConcessionLog.recover([saved],root:root).isEmpty)
    try FileManager.default.removeItem(at:network)
    try append("D 00:01:15.3000000 GameState.DebugPrintPower() - TAG_CHANGE Entity=2 tag=PLAYSTATE value=CONCEDED\n",to:power)
    let direct = await LiveFeed().poll(root:root)
    precondition(direct?.bgCompleted.last?.conceded == true && direct?.bgCompleted.last?.placement == nil)
    print("PASS local concession, late rank, midnight, archived result, dedup and match boundaries")
  }

  @MainActor static func checkSettlement(root:URL) throws {
    typealias Word = BGRatingVision.Word
    let moving = BGRatingReading(score:4050,delta:120,place:1)
    let second = BGRatingReading(score:4110,delta:120,place:1)
    precondition(second.stableChange(since:moving,before:4000) == .init(delta:120,place:1))
    precondition(moving.stableChange(since:second,before:4000) == nil)
    precondition(second.stableChange(since:moving,before:3800) == nil)
    precondition(second.stableChange(since:moving,before:nil) == nil)
    precondition(second.stableChange(since:.init(score:4030,delta:110,place:1),before:4000) == nil)
    let result = BGRatingVision.parse([Word(text:"第二名！",x:0,y:0.46,h:0.06),
      Word(text:"等级",x:0,y:0.59,h:0.03), Word(text:"2345+12③",x:0.05,y:0.68,h:0.06)],result:true)
    precondition(result == BGRatingReading(score:2345,delta:123,place:2))
    let loss = BGRatingVision.parse([Word(text:"第七名",x:0,y:0.45,h:0.05),
      Word(text:"等级积分 2,508（−49）",x:0,y:0.52,h:0.04)],result:true)
    precondition(loss == BGRatingReading(score:2508,delta:-49,place:7))
    let lobby = BGRatingVision.parse([Word(text:"等级",x:0.45,y:0.17,h:0.03),
      Word(text:"2,345",x:0.45,y:0.219,h:0.032),Word(text:"17",x:0.52,y:0.59,h:0.03)],result:false)
    precondition(lobby == BGRatingReading(score:2345))
    let now = Date().addingTimeInterval(-4)
    let book = BGStore(root:root)
    var g = BGGame(id:"a",start:now,mode:"GT_BATTLEGROUNDS",me:2,hero:"A")
    g.ended = true
    book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:g)))
    book.settle(result!,gameID:g.id)
    book.settle(result!,gameID:g.id)
    let saved = BGStore(root:root).complete.first
    precondition(saved?.before == 2222 && saved?.after == 2345 && saved?.change == 123 && saved?.placement == 2)
    g.id = "b"
    g.start = now.addingTimeInterval(1)
    g.placement = 3
    g.before = 2345
    book.record(g)
    let restarted = BGStore(root:root)
    restarted.update(LiveSnapshot(scene:"BACON"))
    restarted.lobbyScore(2345,now:now.addingTimeInterval(6))
    precondition(restarted.complete.first?.change == nil)
    restarted.lobbyScore(2345,now:now.addingTimeInterval(14))
    precondition(BGStore(root:root).complete.first?.change == 0)
    var stale = BGGame(id:"stale",start:now.addingTimeInterval(2),mode:g.mode,me:2,hero:"B",placement:1,before:3800,ended:true,conceded:true,finalPlaceConfirmed:true)
    let lossCard = BGRatingVision.parse([Word(text:"第八名",x:0,y:0.62,h:0.04),
      Word(text:"等级",x:0,y:0.69,h:0.03),Word(text:"3709−91",x:0.05,y:0.74,h:0.04),
      Word(text:"+9",x:0,y:0.88,h:0.05)],result:true)
    precondition(lossCard == BGRatingReading(score:3709,delta:-91,place:8))
    book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:stale)))
    book.settle(lossCard!,gameID:stale.id)
    book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:stale)))
    let read = BGStore(root:root).results.first
    precondition(read?.placement == 8 && read?.change == -91 && read?.ratingAfter == 3709)
    stale.manualPlace = true
    book.record(stale)
    book.settle(lossCard!,gameID:stale.id)
    precondition(book.results.first?.placement == 1)
    print("PASS Chinese placement, signed MMR, zero, restart and duplicate settlement")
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
    precondition(book.live?.game.reconnectRound == 5)
    var resumed = BGGame(id:"second",start:now.addingTimeInterval(5),mode:g.mode,me:2,hero:"A",seed:9876)
    var missingSeed = resumed
    missingSeed.seed = nil
    var roster = g
    roster.players = [3,4,5].map { BGPlayer(id:$0,hero:"hero-\($0)",health:30,rank:1,tier:2) }
    missingSeed.players = roster.players
    precondition(missingSeed.resumes(roster))
    missingSeed.players[0].hero = "different"
    precondition(!missingSeed.resumes(roster))
    missingSeed.seed = 4321
    missingSeed.players = roster.players
    precondition(!missingSeed.resumes(roster))
    resumed.lastTurn = 2
    book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:resumed,turn:2,segmentID:"second",animationTurn:2)))
    precondition(book.live?.visibleTurn == 5 && book.games.count == 1)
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

  @MainActor private static func checkFinalOdds(root:URL) {
    let book = BGStore(root:root)
    let settings = SettingsCenterBackend.shared
    let enabled = settings.bools["bgsEnableSimulation"]
    settings.bools["bgsEnableSimulation"] = true
    defer { settings.bools["bgsEnableSimulation"] = enabled }
    for rank in [1,5] {
      let final = BGForecast(wins:12,losses:8,dealt:104,taken:76,kills:8,deaths:3)
      var g = BGGame(id:"result-\(rank)",start:Date(),mode:"GT_BATTLEGROUNDS",me:1)
      g.rounds = [BGRound(id:12,rival:3,mine:[],theirs:[],players:[],cap:0,forecast:final)]
      func update() {
        book.update(LiveSnapshot(scene:"GAMEPLAY",battleground:BGFrame(game:g,turn:12,combat:!g.ended)))
      }
      func shown() -> BGForecast? {
        book.overlayOdds(for:book.live!,onlyRecruit:false,hideRecruit:true)
      }
      update()
      precondition(shown() == final)
      book.observeSettlement(gameID:g.id)
      g.ended = true
      g.placement = rank
      g.finalPlaceConfirmed = true
      update()
      precondition(shown() == final && book.odds == final)
      precondition(book.overlayOdds(for:book.live!,onlyRecruit:true,hideRecruit:false) == nil)
      var missing = book.live!
      missing.turn += 1
      precondition(book.overlayOdds(for:missing,onlyRecruit:false,hideRecruit:false) == nil)
      var detector = BGSettlementDetector()
      precondition(!detector.observe(BGRatingReading(place:rank)))
      precondition(!detector.observe(BGRatingReading(score:2300)))
      precondition(!detector.observe(nil))
      book.observeSettlement(gameID:"different")
      update()
      precondition(shown() == final)
      precondition(!detector.observe(BGRatingReading(score:2300,place:rank)))
      precondition(detector.observe(BGRatingReading(score:2302,delta:rank == 1 ? 80 : -12,place:rank)))
      book.observeSettlement(gameID:g.id)
      update()
      precondition(shown() == nil)
      book.update(LiveSnapshot(scene:"BACON"))
      precondition(book.live == nil && book.odds.count == 0)
    }
    print("PASS final combat odds through victory, elimination, animated rating and lobby reset")
  }

  private static func checkTurnActivity() {
    let session = URL(fileURLWithPath:"/tmp/Hearthstone_2026_01_01_09_00_00")
    var power = BGPower()
    func send(_ event:String, _ time:String = "00.0000000", stream:String = "Power") {
      power.consume("D 09:00:"+time+" GameState.DebugPrint"+stream+"() - "+event,session:session)
    }
    func begin(_ seed:Int, _ time:String) {
      send("CREATE_GAME",time)
      send("GameEntity EntityID=1")
      send("tag=TURN value=3")
      send("tag=GAME_SEED value=\(seed)")
      send("Player EntityID=2")
      send("tag=PLAYER_ID value=6")
      send("tag=PLAYER_TECH_LEVEL value=1")
      send("GameType=GT_BATTLEGROUNDS",time,stream:"Game")
    }
    begin(123,"00.0000000")
    let upgrade = "BLOCK_START BlockType=PLAY Entity=[id=632 zone=PLAY cardId=TB_BaconShopTechUp02_Button player=6]"
    send(upgrade,"19.0000000")
    send("    BLOCK_START BlockType=POWER Entity=632")
    send("TAG_CHANGE Entity=2 tag=RESOURCES_USED value=4")
    send("TAG_CHANGE Entity=2 tag=PLAYER_TECH_LEVEL value=2")
    send("    BLOCK_END")
    send("BLOCK_END")
    send(upgrade,"19.0000000")
    send("BLOCK_END")
    power.consume("D 09:00:19.0000000 PowerTaskList.DebugPrintPower() - "+upgrade,session:session)
    precondition(power.frame?.actions == 1 && power.frame!.avgApm > 3 && power.frame!.avgApm < 3.2)
    begin(123,"20.0000000")
    precondition(power.frame?.actions == 1)
    let cards = ["TB_BaconShop_DragBuy","TB_BaconShop_DragSell","TB_BaconShop_8p_Reroll_Button",
      "TB_BaconShop_8p_Reroll_Button","TB_BaconShopLockAll_Button","TB_BaconShopLockAll_Button","BG28_300"]
    for (i,id) in cards.enumerated() {
      send("BLOCK_START BlockType=PLAY Entity=[id=7 cardId=\(id) player=6]","21.\(i)000000")
      send("BLOCK_END")
    }
    send("TAG_CHANGE Entity=2 tag=NUM_CARDS_PLAYED_THIS_TURN value=1")
    let move = "BLOCK_START BlockType=MOVE_MINION Entity=[entityName=Test id=7 zone=PLAY zonePos=4 cardId=BG28_300 player=6]"
    func position(_ slot:Int, id:Int = 7) {
      send("    TAG_CHANGE Entity=[entityName=Test id=\(id) zone=PLAY zonePos=4 player=6] tag=ZONE_POSITION value=\(slot)")
    }
    let before = power.frame!
    precondition(before.actions == 8)
    send(move,"21.7000000") // drop in place, no changes
    send("BLOCK_END")
    send(move,"21.8000000")
    position(3,id:8)       // another minion shifted
    position(4)            // echoed original slot
    send("BLOCK_END")
    send(move,"21.9000000")
    position(3)
    precondition(power.frame?.actions == before.actions)
    position(4)            // transient shift, restored before commit
    send("BLOCK_END")
    send(move,"21.9500000")
    send("    BLOCK_START BlockType=TRIGGER Entity=8")
    position(5)
    send("    BLOCK_END")
    send("BLOCK_END")
    send(move,"21.9600000")
    position(0)
    send("BLOCK_END")
    let unchanged = power.frame!
    precondition(unchanged.actions == before.actions && unchanged.avgApm == before.avgApm &&
                 unchanged.peakApm == before.peakApm)
    for _ in 0..<2 { // multiple shifted neighbors and a duplicate log event
      send(move,"22.0000000")
      position(5,id:9)
      position(4,id:8)
      position(3)
      position(6,id:9)
      send("BLOCK_END")
    }
    precondition(power.frame?.actions == 9 && power.frame?.peakApm == 135)
    send("BLOCK_START BlockType=MOVE_MINION Entity=[id=8 zone=PLAY zonePos=5 player=14]","22.1000000")
    position(4,id:8)
    send("BLOCK_END")
    precondition(power.frame?.actions == 9)
    print("PASS BG empty drops, transient positions, nested moves, confirmed reorders and APM")
    send("id=3 ChoiceType=GENERAL CountMin=1 CountMax=1",stream:"EntityChoices")
    send("id=3 EntitiesCount=1","22.2000000",stream:"EntitiesChosen")
    send("id=3 EntitiesCount=1","22.3000000",stream:"EntitiesChosen")
    send("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=1")
    send(upgrade,"23.0000000")
    send("BLOCK_END")
    precondition(power.frame?.actions == 10 && power.frame!.peakApm == 150)
    send("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=0")
    send(move,"23.5000000")
    position(2)
    send("TAG_CHANGE Entity=GameEntity tag=TURN value=5","24.0000000")
    send("BLOCK_END")
    precondition(power.frame?.actions == 0 && power.frame?.avgApm == 0 && power.frame?.peakApm == 0)
    begin(456,"25.0000000")
    precondition(power.frame?.actions == 0)
    print("PASS BG upgrade, buys, sells, refresh, freeze, moves, choice, resume and APM")
  }

  @MainActor private static func checkStats(root:URL, online:Bool) async throws {
    let store = BGStore(root:root)
    var game = BGGame(id:"sample",start:Date(),mode:"GT_BATTLEGROUNDS",offers:["a","b"])
    game.hero = "a"
    game.placement = 2
    game.ended = true
    store.record(game)
    let rec = BGHeroRecommendation.resolve(id:"a",stat:nil,scale:BGHeroScale([]),history:store.complete,tribes:[])
    precondition(rec.pick == 100 && rec.average == 2 && rec.grade == "–")
    let config = BGStatsFeed.Config(source:.custom,address:"https://example.org/stats")
    precondition(BGStatsFeed.Config(source:.custom,address:"http://example.org/").url == nil)
    let bytes = Data(#"{"heroes":[{"id":"a","average":3.4,"totalOffered":10,"totalPicked":4}],"cards":[{"id":"c","games":1}]}"#.utf8)
    await store.refreshStats(config) { try BGStatsFeed.decode(bytes,config:$0) }
    precondition(store.external.heroes?.first?.pickRate == 40 && store.external.cards?.count == 1)
    for bad in [#"{"games":[],"heroes":[{"id":"a","average":2}]}"#, #"{"heroes":[{"id":"a","average":0}]}"#,
                #"{"heroes":[{"id":"a","pickRate":123}]}"#, #"{"heroes":[]}"#, "invalid"] {
      await store.refreshStats(config) { try BGStatsFeed.decode(Data(bad.utf8),config:$0) }
      precondition(!store.statsError.isEmpty && store.external.heroes?.first?.average == 3.4)
    }
    await store.refreshStats(.init()) { _ in throw URLError(.notConnectedToInternet) }
    let resumed = BGStore(root:root)
    precondition(resumed.statsConfig == config && resumed.external.heroes?.first?.average == 3.4)
    precondition(resumed.complete.count == 1 && resumed.complete.first?.hero == "a")
    await resumed.refreshStats(.init(source:.local))
    precondition(resumed.external.heroes == nil && resumed.complete.first?.placement == 2)
    print("PASS local results, custom stats, cache restart, invalid and offline responses")
    let testStore = BGStore(root:root.appendingPathComponent("refresh"),heroFixtures:true)
    let noSample = BGHeroRecommendation.resolve(id:"a",stat:nil,scale:BGHeroScale([]),
      history:store.complete,tribes:[],dataSource:testStore.recommendationSource(duo:false))
    precondition(noSample.pick == nil && noSample.average == nil && noSample.matches == nil)
    func sample(_ n:Int,_ seconds:Double) -> BGStatsFeed.Snapshot {
      let stat = BGImport.Stat(id:"a",games:100,average:3.8,pickRate:Double(n),conservative:3.87)
      return .init(config:.init(),fetched:Date(),updated:Date(timeIntervalSince1970:seconds),stats:BGImport(heroes:[stat]),cutoffs:[100:0])
    }
    await testStore.refreshHeroes(duo:false) { _ in
      testStore.sourcesChanged()
      return sample(91,1)
    }
    precondition(testStore.heroSnapshot(duo:false) == nil && testStore.heroRequests.isEmpty)
    print("PASS discarded in-flight Battlegrounds result on source switch")
    await testStore.refreshHeroes(duo:false) { key in
      precondition(key.url.absoluteString == BGStatsFeed.standard)
      return sample(40,1)
    }
    await testStore.refreshHeroes(duo:true) { key in
      precondition(key.url.path.contains("/duo/"))
      return sample(20,1)
    }
    await testStore.refreshHeroes(duo:false) { _ in preconditionFailure("unexpired cache") }
    await testStore.refreshHeroes(duo:false,age:0) { _ in sample(47,2) }
    await testStore.refreshHeroes(duo:false,age:0) { _ in sample(12,1) }
    precondition(testStore.selectionStats(duo:false).first?.pickRate == 47 && !testStore.heroIssue(duo:false).isEmpty)
    await testStore.refreshHeroes(duo:false,age:0) { _ in throw URLError(.notConnectedToInternet) }
    let saved = BGStore(root:root.appendingPathComponent("refresh"),heroFixtures:true)
    precondition(saved.selectionStats(duo:true).first?.pickRate == 20)
    precondition(saved.selectionStats(duo:false).first?.average == 3.87 && saved.selectionStats(duo:false).first?.pickRate == 47)
    precondition(saved.external.heroes?.first?.average == 3.8)
    print("PASS latest patch, updated pick rate, older/outage rejection, solo/duo isolation, no local substitution")
    if online {
      let live = try await BGStatsFeed.fetch(.init())
      await resumed.refreshStats(.init()) { _ in live }
      let reopened = BGStore(root:root)
      let rows = reopened.external.heroes ?? []
      precondition(!rows.isEmpty && rows.allSatisfy { $0.distribution?.count == 8 })
      precondition(reopened.complete.count == 1 && reopened.complete.first?.placement == 2)
      let powers = await BGProfilePowers.ids.value
      let covered = rows.filter { $0.combatByTurn?.isEmpty == false && $0.strengthByTurn?.isEmpty == false }
      precondition(!covered.isEmpty)
      print("PASS cached hero curves",covered.count,"mapped powers",rows.filter { powers[$0.id] != nil }.count)
      print("PASS live stats",reopened.statsLabel,rows.count,"heroes",rows.reduce(0) { $0 + ($1.games ?? 0) },"samples")
    }
  }
}

extension BGCheck {
  static func checkLearner() async throws {
    var games = [BGGame]()
    for i in 0..<10 {
      var g = BGGame(id:"Hearthstone_test-\(i)",start:Date(timeIntervalSince1970:Double(i)),mode:"GT_BATTLEGROUNDS")
      g.ended = true
      g.me = 1
      let players = [BGPlayer(id:1,hero:"h1",health:30,rank:1,tier:2),
                     BGPlayer(id:2,hero:"h2",health:30,rank:2,tier:2)]
      let a = BGUnit(id:1,card:"A",attack:18,health:16)
      let b = BGUnit(id:2,card:"B",attack:2,health:3)
      var round = BGRound(id:1,rival:2,mine:[a],theirs:[b],players:players,cap:10)
      round.forecast = BGForecast(wins:100,engine:"Firestone test")
      var reverse = round
      reverse.id = 2
      reverse.mine = [b]
      reverse.theirs = [a]
      reverse.forecast = BGForecast(losses:100,engine:"Firestone test")
      g.rounds = [round,round,reverse]
      games.append(g)
    }
    typealias Export = CombatTrainingExport
    let rows = Export.samples(games.reversed(),excluded:[])
    let split = BGCombatLearner.Split(rows)!
    precondition(split.train.count == 12 && split.validation.count == 4 && split.test.count == 4)
    precondition(Set(split.test.map(\.game)) == ["8","9"])
    precondition(BGCombatLearner.Split(Array(rows.prefix(8))) == nil)
    var invalid = games[0]
    invalid.mode = "GT_BATTLEGROUNDS_DUO"
    precondition(Export.samples([invalid],excluded:[]).isEmpty)
    invalid = games[0]
    invalid.ended = false
    precondition(Export.samples([invalid],excluded:[]).isEmpty)
    invalid = games[0]
    invalid.rounds[1].forecast?.engine = "Basic estimate"
    invalid.rounds[2].forecast?.losses = 99
    precondition(Export.samples([invalid],excluded:[]).isEmpty)
    let clean = try JSONEncoder().encode(rows[0])
    let text = String(decoding:clean,as:UTF8.self)
    precondition(!text.contains("Hearthstone_test") && !text.contains("damage") && !text.contains("placement"))
    let report = try await BGCombatLearner.evaluate(games,excluded:[])!
    precondition(report.error < report.baseline)
    let a = rows[0], b = rows[1]
    let win = report.model.predict(.init(a.mine,a.theirs,turn:1))
    let lose = report.model.predict(.init(b.mine,b.theirs,turn:1))
    precondition(win[0] > win[2] && abs(win[0]-lose[2]) < 1e-9 && abs(win.reduce(0,+)-1) < 1e-9)
    games[0].segments = [games[0].id,games[1].id]
    let filtered = Export.samples(games,excluded:[CloudRow.hash("bg:"+games[2].id)])
    precondition(filtered.count == 16)
    print("PASS AI split, deduplication, exclusions, feature privacy, symmetry and fitting")
  }
}
