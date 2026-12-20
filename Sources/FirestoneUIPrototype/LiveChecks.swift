import AppKit

@MainActor
enum LiveChecks {
    static func run(_ path:String?) throws {
        precondition(LiveDeck.ids.count > 1000 && LiveOverlay.related.count > 1000)
        var match = LiveMatch()
        func send(_ body:String) { match.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - "+body) }
        send("CREATE_GAME")
        match.me = 1
        match.type = "GT_RANKED"
        send("TAG_CHANGE Entity=1 tag=TURN value=3")
        for id in [10,11] {
            send("FULL_ENTITY - Creating ID=\(id) CardID=PRIVATE")
            send("tag=CONTROLLER value=2")
            send("tag=ZONE value=HAND")
        }
        precondition(match.cards(2,"HAND").count == 2 && match.visible(2,"HAND").isEmpty)
        send("TAG_CHANGE Entity=GameEntity tag=TURN value=6")
        send("TAG_CHANGE Entity=10 tag=ZONE value=PLAY")
        send("TAG_CHANGE Entity=10 tag=CARDTYPE value=MINION")
        send("TAG_CHANGE Entity=10 tag=ATK value=5")
        send("FULL_ENTITY - Creating ID=12 CardID=WEAPON")
        send("tag=CONTROLLER value=2")
        send("tag=CARDTYPE value=WEAPON")
        send("tag=ZONE value=PLAY")
        send("tag=ATK value=3")
        precondition(match.entities[10]?.entered == 3 && match.attack(2) == 8)
        send("TAG_CHANGE Entity=11 tag=ZONE value=SECRET")
        precondition(match.visible(2,"SECRET").isEmpty && match.secretIDs().count == 1)
        send("BLOCK_START BlockType=PLAY Entity=14")
        send("FULL_ENTITY - Creating ID=14 CardID=SPELL")
        send("tag=CONTROLLER value=1")
        send("tag=CARDTYPE value=SPELL")
        send("tag=ZONE value=GRAVEYARD")
        send("BLOCK_END")
        precondition(match.observations == ["spell_cast_no_trigger"])
        send("TAG_CHANGE Entity=11 tag=ZONE value=GRAVEYARD")
        precondition(match.observations.isEmpty)
        send("TAG_CHANGE Entity=11 tag=ZONE value=SECRET")
        send("BLOCK_START BlockType=PLAY Entity=14")
        send("TAG_CHANGE Entity=11 tag=ZONE value=GRAVEYARD")
        send("BLOCK_END")
        precondition(match.observations.isEmpty)
        send("TAG_CHANGE Entity=11 tag=ZONE value=SECRET")
        send("TAG_CHANGE Entity=11 tag=QUEST_PROGRESS_TOTAL value=4")
        precondition(match.secretIDs().isEmpty)
        precondition((1...8).map { TrackerExcavateSeed.tier(for:$0) } == [1,2,3,4,1,2,3,4])
        send("CREATE_GAME")
        precondition(match.me == nil && match.entities.isEmpty && match.phase == .waiting)
        var sample = LiveSnapshot(scene:"GAMEPLAY")
        sample.match.phase = .battle
        for type in ["GT_ARENA","GT_BATTLEGROUNDS","GT_DRAFT","GT_UNDERGROUND_ARENA"] {
            sample.match.type = type
            precondition(sample.phase.isEmpty)
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:tmp) }
        var tail = LogTail()
        try Data("one\npa".utf8).write(to:tmp)
        let initial = try tail.lines(tmp)
        let handle = try FileHandle(forWritingTo:tmp)
        try handle.seekToEnd()
        try handle.write(contentsOf:Data("rt\n".utf8))
        try handle.close()
        let more = try tail.lines(tmp)
        precondition(initial == ["one"] && more == ["part"])
        let db = TrackerStatDatabase(path:":memory:")
        let d = DeckSummary(id:"test",deckName:"Test",archetype:"",heroClass:"Mage",format:"Wild",rank:"Unknown",totalGames:0,totalWins:0,daysAgo:0,usedLabel:"",cards:[],replays:[])
        for _ in 1...2 { _ = db.finishLive(key:"sample",deck:d,won:true,opponent:"Warrior",turns:6,duration:90,first:true,decisions:["A":true]) }
        precondition(db.filteredMatchSummary(mode:"Wild",days:nil,rank:nil,deckID:d.id)?.games == 1)
        precondition(db.liveMatchup(deckID:d.id,opponent:"Warrior")?.wins == 1)
        precondition(db.openingRates(deckID:d.id)["A"]?.games == 1)
        precondition(db.openingRates(deckID:d.id)["A"]?.impact == nil)
        print("PASS: privacy, entry turn, attacks, secrets, counters, reset, routing, tail, isolated SQLite deduplication")
        if let path {
            let dir = URL(fileURLWithPath:path)
            var replay = LiveSnapshot(scene:"GAMEPLAY")
            var stages = [LiveMatch.Phase]()
            for line in try String(contentsOf:dir.appendingPathComponent("LoadingScreen.log"),encoding:.utf8).components(separatedBy:.newlines) {
                if let r = line.range(of:" currMode=") {
                    let scene = String(line[r.upperBound...].prefix { !$0.isWhitespace })
                    if scene == "TOURNAMENT" { print("Deck selection scene found"); break }
                }
            }
            for line in try String(contentsOf:dir.appendingPathComponent("Decks.log"),encoding:.utf8).components(separatedBy:.newlines) {
                replay.decks.consume(line)
            }
            var quests = 0
            for line in try String(contentsOf:dir.appendingPathComponent("Power.log"),encoding:.utf8).components(separatedBy:.newlines) {
                let old = replay.match.phase
                replay.match.consume(line)
                if line.contains("tag=QUEST_PROGRESS value=") { quests += 1 }
                let m = replay.match
                if old != m.phase, m.constructed, let me = m.me {
                    stages.append(m.phase)
                    let deck = replay.queuedDeck.flatMap { m.remaining($0) }
                    print(m.phase.rawValue,m.format,"opening",m.opening.count,"decisions",m.decisions.count,"turn",m.turn,"hand",m.cards(me,"HAND").count,"deck",m.cards(me,"DECK").count,"resolved",deck?.values.reduce(0,+) ?? -1)
                    precondition(m.visible(3-me,"HAND").isEmpty && m.visible(3-me,"SECRET").isEmpty)
                    if let deck { precondition(deck.values.reduce(0,+)==m.cards(me,"DECK").count) }
                }
            }
            precondition(stages.contains(.mulligan) && stages.contains(.battle) && stages.contains(.ended))
            print("PASS: phase transitions, quest log lines",quests)
        }
        _ = NSApplication.shared
        precondition(LiveOverlay().checkWindows(ReferenceLibraryBackend()))
        print("PASS: nonactivating panel lifecycle and mouse passthrough")
    }
}
