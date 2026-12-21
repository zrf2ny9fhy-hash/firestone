import SwiftUI

@MainActor
enum ArenaChecks {
    private static func checkFeed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let session = root.appendingPathComponent("Hearthstone_2026_11_10_23_00_00")
        try FileManager.default.createDirectory(at:session,withIntermediateDirectories:true)
        let store = ArenaStore(root:root)
        let feed = LiveFeed()
        var seq = 0
        func emit(_ file:String,_ line:String) throws {
            let url = session.appendingPathComponent(file+".log")
            seq += 1
            let stamp = String(format:"D 23:00:%02d.0000000 ",seq)
            let data = Data((stamp+line+"\n").utf8)
            if !FileManager.default.fileExists(atPath:url.path) { try data.write(to:url); return }
            let handle = try FileHandle(forWritingTo:url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf:data)
        }
        func power(_ s:String) throws { try emit("Power","GameState.DebugPrintPower() - "+s) }
        func poll() async -> LiveSnapshot {
            let next = await feed.poll(root:root)!
            store.consume(next,catalog:[:])
            return next
        }
        try emit("LoadingScreen","LoadingScreen.OnSceneLoaded() - prevMode=HUB currMode=DRAFT")
        try emit("Arena","DraftManager.OnChoicesAndContents - Draft Deck ID: 1, Hero Card = HERO_08")
        try emit("Arena","Client chooses: Example (EX1_001)")
        let draft = await poll()
        precondition(draft.drafting && store.current?.first == "EX1_001")
        try emit("LoadingScreen","LoadingScreen.OnSceneLoaded() - prevMode=DRAFT currMode=GAMEPLAY")
        try power("CREATE_GAME")
        try power("Player EntityID=2 PlayerID=1")
        try emit("Power","GameState.DebugPrintGame() - GameType=GT_UNDERGROUND_ARENA")
        try emit("Power","GameState.DebugPrintGame() - PlayerID=2 PlayerName=UNKNOWN HUMAN PLAYER")
        try power("TAG_CHANGE Entity=GameEntity tag=STEP value=BEGIN_MULLIGAN")
        let start = await poll()
        precondition(start.phase == "Starting Hand")
        try power("TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_READY")
        let battle = await poll()
        precondition(battle.phase == "Battle")
        try power("TAG_CHANGE Entity=2 tag=PLAYSTATE value=LOST")
        try power("TAG_CHANGE Entity=GameEntity tag=STATE value=COMPLETE")
        let end = await poll()
        precondition(end.phase == "Result" && end.completed.isEmpty && store.current?.losses == 1)
        try emit("LoadingScreen","LoadingScreen.OnSceneLoaded() - prevMode=GAMEPLAY currMode=DRAFT")
        try emit("Arena","DraftManager.OnRedraftBegin - Got new redraft deck with ID: 2")
        let next = await poll()
        precondition(next.drafting && store.book.redrafting && store.current?.id == "1")
        let replay = await LiveFeed().poll(root:root)!
        store.consume(replay,catalog:[:])
        precondition(store.book.runs.count == 1 && store.current?.losses == 1 && store.book.awaitingRedraft)
        print("PASS Arena feed: draft → mulligan → battle → result → redraft → replay without duplicate")
    }

    static func run(_ paths:[String]) async throws {
        try await checkFeed()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = ArenaStore(root:root)
        var state = LiveSnapshot(scene:"DRAFT",session:"/fixture/Hearthstone_2026_11_10_23_00_00")
        func batch(_ events:[ArenaEvent]) {
            state.arenaMessages = events.map { .init(time:"23:05:00",event:$0) }
            state.arenaCount += events.count
            store.consume(state,catalog:[:])
        }
        let header = "DraftManager.OnChoicesAndContents - Draft Deck ID: 42, Hero Card = HERO_08"
        let card = "DraftManager.OnChoicesAndContents - Draft deck contains card "
        batch([.draft("DraftManager.OnBegin - Got new draft deck with ID: 42"),.draft(header),
               .draft("Client chooses: First (A)"),.draft(header),.draft(card+"A"),.draft(card+"B"),.draft(card+"A")])
        let run = store.current!
        precondition(run.heroClass == "Mage" && run.first == "A" && run.counts == ["A":2,"B":1])
        var stats = ArenaStatsFile()
        precondition(stats.score(run) == nil)
        stats.classes = ["Mage":50]
        stats.cards["A"] = .init(games:100,wins:60)
        precondition(stats.score(run) == nil)
        stats.cards["B"] = .init(deckImpact:-5)
        precondition(stats.score(run) == 55 && stats.metrics("A",run:run).deckImpact == 10)
        try JSONEncoder().encode(stats).write(to:root.appendingPathComponent("arena-stats.json"))
        store.reload()
        var m = LiveMatch()
        m.me = 1
        m.type = "GT_UNDERGROUND_ARENA"
        m.classes = [1:"MAGE",2:"ROGUE"]
        m.phase = .ended
        m.outcome = false
        precondition(!m.resolved && m.arenaFinished)
        for loss in 1...2 {
            let event = ArenaEvent.game(m,"test\(loss)")
            batch([event,event])
            precondition(store.current?.losses == loss && store.current?.score == 55)
            batch([.draft("DraftManager.OnRedraftBegin - Got new redraft deck with ID: \(loss)"),.draft(header.replacingOccurrences(of:"42",with:String(loss)))] +
                (0..<30).map { .draft(card+($0 % 3 == 0 ? "B" : "A")) })
            batch((0..<5).map { .draft("Client chooses: New (X\($0))") })
            precondition(store.current?.cards.count == 35 && store.book.replacements.count == 5)
            batch([.draft(header)] + (0..<30).map { .draft(card+($0 % 3 == 0 ? "B" : "A")) })
            precondition(store.current?.cards.count == 30 && store.current?.first == "A")
        }
        batch([.game(m,"third")])
        precondition(store.current?.finished == true)
        let loaded = ArenaStore(root:root)
        loaded.consume(state,catalog:[:])
        precondition(loaded.current == store.current && loaded.book.runs.count == 1)
        let season = loaded.book.season
        loaded.beginSeason()
        precondition(loaded.book.season != season && loaded.book.runs.first?.season == season)
        let empty = ArenaVision(catalog:[:])
        for (label,stage) in [("选择一张卡牌",ArenaStage.pick),("为你的套牌选择一张新卡牌 (2/5)",.redraft),("包含的卡牌",.package),("从套牌中移除5张牌",.discard),("选择英雄",.idle)] {
            let scan = empty.classify([.init(text:label,box:.init(x:0.35,y:0.18,width:0.2,height:0.03))],aspect:1.77)
            precondition(scan.stage == stage)
            if stage == .redraft { precondition(scan.progress == 2) }
        }
        print("PASS Arena: snapshots, first pick, duplicate weighting, missing data, two five-card redrafts, persisted record, seasons, isolation, Chinese prompts")
        guard !paths.isEmpty else { return }
        let file = FSResources.roots.map { $0.appendingPathComponent("ReferenceLibrary/reference_library.json") }
            .first { FileManager.default.fileExists(atPath:$0.path) }!
        let library = try JSONDecoder().decode(RefLibrary.self,from:Data(contentsOf:file))
        let catalog = Dictionary((library.cards+ArenaVision.heroes).map { ($0.id,$0) },uniquingKeysWith:{a,_ in a})
        let vision = ArenaVision(catalog:catalog)
        for (idx,path) in paths.enumerated() {
            guard let cg = NSImage(contentsOfFile:path)?.cgImage(forProposedRect:nil,context:nil,hints:nil) else { throw CocoaError(.fileReadCorruptFile) }
            let scan = vision.read(cg)
            print("stage",scan.stage,"progress",scan.progress ?? -1,"candidates",scan.ids.map { $0 ?? "–" },"positions",scan.anchors)
            if paths.count == 4 {
                precondition(scan.stage == [ArenaStage.pick,.redraft,.package,.discard][idx])
                if idx < 3 {
                    let expected = [[0.21,0.51,0.81],[0.15,0.46,0.77],[0.83,0.83,0.83]]
                    precondition(scan.anchors.count == 3 && scan.ids.compactMap { $0 }.count == 3)
                    for i in 0..<3 { precondition(abs(scan.anchors[i].x-expected[idx][i]) < 0.025) }
                }
            }
        }
    }
}
