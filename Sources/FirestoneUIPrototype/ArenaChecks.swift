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
        let restored = ArenaDatabase(root:root)?.read(matching:store.url)
        precondition(restored?.current?.losses == 1 && restored?.runs.count == 1)
        precondition(ArenaStore(root:root).current?.losses == 1)
        try JSONEncoder().encode(DraftBook()).write(to:store.url,options:.atomic)
        precondition(ArenaStore(root:root).book.runs.isEmpty)
        print("PASS Arena SQLite resume and JSON revision invalidation")
        print("PASS Arena feed: draft → mulligan → battle → result → redraft → replay without duplicate")
    }

    private static func checkArenaResume() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let header = "DraftManager.OnChoicesAndContents - Draft Deck ID: 42, Hero Card = HERO_05"
        let row = "Draft deck contains card "
        let types = (1...24).map { "CARD_\($0)" }
        let copies = [types[4],types[4],types[6],types[7],types[7],types[8]]
        let prior = Array(types.prefix(23)) + copies
        let active = "SetDraftMode - ACTIVE_DRAFT_DECK"
        let draft = "SetDraftMode - DRAFTING"
        let expected = Dictionary(grouping:prior + [types[23]],by:{$0}).mapValues(\.count)
        func log(_ hour:String,_ lines:[String]) throws {
            let dir = root.appendingPathComponent("Hearthstone_2026_11_10_" + hour + "_00_00")
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let text = lines.map { "D " + hour + ":00:10.0000000 " + $0 + "\n" }.joined()
            try text.write(to:dir.appendingPathComponent("Arena.log"),atomically:true,encoding:.utf8)
        }
        try log("19",[header] + types.prefix(5).map { row + $0 } + [draft] +
                prior.dropFirst(5).map { "Client chooses: Card (\($0))" })
        try log("20",[header] + types.map { row + $0 } + [active])
        let state = await LiveFeed().poll(root:root)!
        var old = state
        old.arenaResume = nil
        let store = ArenaStore(root:root)
        store.consume(old,catalog:[:])
        precondition(store.current?.cards.count == 24)
        let upgraded = ArenaStore(root:root)
        upgraded.consume(state,catalog:[:])
        upgraded.consume(state,catalog:[:])
        precondition(upgraded.current?.counts == expected && ArenaStore(root:root).current?.cards.count == 30)
        var book = DraftBook()
        func apply(_ line:String) { book.apply(.draft(line),date:Date(),catalog:[:]) }
        apply(header)
        book.runs[0].cards = prior
        apply(header)
        types.prefix(23).forEach { apply(row + $0) }
        apply(draft)
        precondition(book.current?.cards.count == 29)
        apply(header)
        types.prefix(8).forEach { apply(row + $0) }
        book = try JSONDecoder().decode(DraftBook.self,from:JSONEncoder().encode(book))
        types.dropFirst(8).forEach { apply(row + $0) }
        apply(active)
        precondition(book.current?.counts == expected)
        apply(header.replacingOccurrences(of:"42",with:"43"))
        types.forEach { apply(row + $0) }
        apply(active)
        precondition(book.current?.cards.count == 24)
        book.runs[0].cards = prior
        apply("Got new redraft deck with ID: 44")
        apply(header.replacingOccurrences(of:"42",with:"44"))
        types.forEach { apply(row + $0) }
        apply(active)
        precondition(book.current?.cards.count == 24)
        for conflict in [Array(types.dropFirst()),types + ["OTHER"],types + [types[1]]] {
            precondition(ArenaResume.preservingCopies(prior,in:conflict) == conflict)
        }
        print("PASS Arena distinct-only resume, saved cursor, split snapshots, cross-run and redraft isolation")
    }

    private static func checkArenaLaunch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let store = ArenaStore(root:root)
        var state = LiveSnapshot(scene:"DRAFT",session:"/fixture/Hearthstone_2026_11_10_23_00_00")
        func snapshot() {
            let header = "DraftManager.OnChoicesAndContents - Draft Deck ID: 42, Hero Card = HERO_01"
            let lines = [header] + Array(repeating:"Draft deck contains card EX1_350",count:32)
            state.arenaMessages = lines.map { .init(time:"23:05:00",event:.draft($0)) }
            state.arenaCount += lines.count
            store.consume(state,catalog:[:])
            state.arenaMessages = []
        }
        func launch(_ id:String, _ copies:UInt8) {
            // Anonymous Arena deck. One DBF 9 and N copies of DBF 8.
            let code = Data([0,1,1,1,7,1,9,0,1,8,copies,0]).base64EncodedString()
            for line in ["Starting Arena Game With Deck:", "### ", "# Deck ID: " + id, code] {
                state.decks.consume("I 23:05:10.0000000 " + line)
            }
            store.consume(state,catalog:[:])
        }
        snapshot()
        precondition(store.current?.awaitingDeckConfirmation == true && store.current?.counts.isEmpty == true)
        launch("43",29)
        precondition(store.current?.awaitingDeckConfirmation == true)
        launch("42",28)
        precondition(state.decks.arenaDeck == nil && store.current?.awaitingDeckConfirmation == true)
        launch("42",29)
        let expected = ["CS1_113":29,"EX1_350":1]
        precondition(store.current?.counts == expected && store.current?.cards.count == 30)
        precondition(state.decks.decks.isEmpty && state.decks.queues.isEmpty && state.decks.selected == nil)
        snapshot()
        precondition(store.current?.counts == expected && ArenaStore(root:root).current?.counts == expected)
        state.arenaMessages = [.init(time:"23:10:00",event:.draft("Got new redraft deck with ID: 44")),
                               .init(time:"23:10:01",event:.draft("Client chooses: New (A)"))]
        state.arenaCount += 2
        store.consume(state,catalog:[:])
        precondition(store.current?.cards.count == 31 && store.current?.counts["A"] == 1)
        let poolHeader = "OnChoicesAndContents - Draft Deck ID: 44, Hero Card = HERO_01"
        let lines = [poolHeader] + Array(repeating:"Draft deck contains card CS1_113",count:27)
            + ["Client chooses: New (A)", "Client chooses: New (B)", "Client chooses: New (C)", "Client chooses: New (D)"]
        state.arenaMessages = lines.map { .init(time:"23:10:03",event:.draft($0)) }
        state.arenaCount += lines.count
        store.consume(state,catalog:[:])
        precondition(store.current?.cards.count == 35 && store.current?.counts["A"] == 2 && store.book.editing)
        state.arenaMessages = []
        func edit(_ id:String,_ copies:UInt8) {
            let code = Data([0,1,1,1,7,1,8,0,1,9,copies,0]).base64EncodedString()
            for line in ["Finished Editing Deck:", "### ", "# Deck ID: " + id, code] {
                state.decks.consume("I 23:11:01.0000000 " + line)
            }
            store.consume(state,catalog:[:])
        }
        edit("123",29)
        edit("42",28)
        precondition(store.book.editing)
        edit("42",29)
        let final = ["EX1_350":29,"CS1_113":1]
        precondition(!store.book.redrafting && store.book.replacements.isEmpty && store.current?.counts == final)
        let resumed = ArenaStore(root:root)
        resumed.consume(state,catalog:[:])
        precondition(resumed.current?.counts == final && !resumed.book.editing)
        precondition(state.decks.decks.isEmpty && state.decks.queues.isEmpty)
        state.arenaMessages = [.init(time:"23:20:00",event:.draft("Got new redraft deck with ID: 45")),
                               .init(time:"23:20:01",event:.draft("Client chooses: New (EX1_350)"))]
        state.arenaCount += 2
        store.consume(state,catalog:[:])
        precondition(store.current?.cards.count == 31 && store.current?.counts["EX1_350"] == 30 && store.book.redrafting)
        print("PASS 27 + duplicate copies + 5 picks → 35 → 30, edit validation and next redraft")
        print("PASS Arena 32-card snapshot, anonymous launch, ID and size validation, replay, redraft")
    }

    private static func checkDraftRecognition() {
        let effect = "当你的手牌少于或等于三张时，你的英雄技能的法力值消耗为（0）点。"
        func fixture(_ id:String,_ name:String,_ rules:String,arena:Bool = true) -> RefCard {
            RefCard(id:id,name:name,set:"test",setName:nil,type:"Minion",cost:1,attack:1,health:3,
                    text:rules,rarity:nil,classes:nil,spellSchool:nil,races:nil,mechanics:nil,runeCosts:nil,
                    isStandard:false,isWild:false,isArena:arena)
        }
        let archer = fixture("TIME_606","奎尔多雷造箭师",effect)
        let guardCard = fixture("TTN_931","威严的阿努比萨斯","<b>嘲讽</b>\n无法攻击。")
        let vision = ArenaVision(catalog:[archer.id:archer,guardCard.id:guardCard])
        func line(_ text:String,_ x:CGFloat,_ y:CGFloat) -> ArenaVision.Line {
            .init(text:text,box:.init(x:x-0.04,y:y-0.01,width:0.08,height:0.02))
        }
        let title = line("为你的套牌选择一张牌",0.407,0.16)
        let miss = line("垂尔多雷造简师",0.554,0.384)
        let body = [line("当你的手牌少于或等于",0.554,0.44),line("三张时，你的英雄技能",0.554,0.46)]
        let rows = [title,line("威严的阿务比糜期",0.407,0.38),miss,
                    line("嘲讽",0.407,0.44),line("无法攻击",0.407,0.47)] + body
        let full = vision.classify(rows,aspect:16/9)
        precondition(full.ids == [nil,"TTN_931","TIME_606"])
        precondition(vision.classify([title,miss],aspect:16/9).ids[2] == nil)
        precondition(vision.classify([title,miss,line(effect,0.407,0.44)],aspect:16/9).ids[2] == nil)
        precondition(vision.classify([title,line("完全无关的随从",0.554,0.384)] + body,aspect:16/9).ids[2] == nil)
        let other = fixture("other","奎尔多雷造弓师",effect)
        let tie = ArenaVision(catalog:[archer.id:archer,other.id:other])
        precondition(tie.classify(rows,aspect:16/9).ids[2] == nil)
        precondition(tie.classify([title,line(archer.name,0.554,0.384)],aspect:16/9).ids[2] == archer.id)
        let wrongCost = line("6",0.507,0.25)
        precondition(vision.classify(rows+[wrongCost],aspect:16/9).ids[2] == nil)
        let archived = fixture("archived","奎尔多雷造箭师",effect,arena:false)
        let broad = ArenaVision(catalog:[archived.id:archived])
        precondition(broad.classify(rows,aspect:16/9).ids[2] == archived.id)
        let companion = fixture("RLK_827","奎尔多雷造箭师",effect,arena:false)
        let team = ArenaVision(catalog:[companion.id:companion,archived.id:archived])
        precondition(team.classify(rows,aspect:16/9).ids[2] == companion.id)
        let dynamic = ArenaVision(catalog:[other.id:other,archived.id:archived],members:[archived.id])
        precondition(dynamic.classify(rows,aspect:16/9).ids[2] == nil)
        let extra = ArenaOfficialCard(id:"extra",dbfId:301,name:archer.name,cost:1,type:"MINION",text:effect)
        precondition(ArenaVision(catalog:[:],supplemental:[extra.id:extra]).classify(rows,aspect:16/9).ids[2] == extra.id)
        var official = OfficialChineseCardSource.Result()
        official.cards[301] = .init(name:"国服卡名",text:"国服卡牌描述")
        let resolved = official.localize([extra])
        precondition(resolved.first?.name == "国服卡名" && resolved.first?.text == "国服卡牌描述")
        official.cards[301] = .init(name:"国服卡名",text:"造成 点伤害。每攻击一次都会提升！")
        precondition(official.localize([extra]).first?.text == effect)
        func sampleFrame(_ red:CGFloat,_ blue:CGFloat) -> CGImage {
            let ctx = CGContext(data:nil,width:404,height:558,bitsPerComponent:8,bytesPerRow:0,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(red:red,green:0,blue:blue,alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:404,height:558))
            return ctx.makeImage()!
        }
        let frame = sampleFrame(1,0)
        let warm = ArenaArtSample(face:frame)!, cool = ArenaArtSample(face:sampleFrame(0,1))!
        func matchArt(_ choices:[String:ArenaArtSample]) -> String? {
            ArenaArtSample.match(choices,frame:frame,x:0.5,ribbon:0.5,pitch:0.3)
        }
        precondition(matchArt(["A":warm,"B":cool]) == "A")
        precondition(matchArt(["A":warm,"B":warm]) == nil && matchArt(["B":cool]) == nil)
        precondition(ArenaArtSample(face:sampleFrame(0,0)) == nil)
        print("PASS Arena art comparison rejects ties, mismatches and blank frames")
        print("PASS Arena CN preference, incomplete text, mana conflict, team and full zhCN fallback")
        print("PASS Arena Chinese title recovery: same-card rules, ambiguous and missing evidence, exact title priority")
    }

    private static func checkDraftGeometry() {
        let scanner = ArenaVision(catalog:[:])
        let size = CGSize(width:1210,height:680)
        func line(_ text:String,_ left:CGFloat,_ width:CGFloat) -> ArenaVision.Line {
            .init(text:text,box:CGRect(x:left/2420,y:(text == "为你的套牌选择一张牌" ? 208.0 : 238.0)/1360,width:width/2420,height:36/1360))
        }
        let normal = [line("为你的套牌选择一张牌",781,418)]
        let split = [line("选择新卡牌",928,154),line("为你的套牌选择新卡牌",728,383),line("（1/5）",1127,94)]
        let joined = [line("为你的套牌选择新卡牌（2/5）",728,495)]
        var last = ArenaScan()
        for (index,lines) in [normal,split,joined].enumerated() {
            let scan = scanner.classify(lines,aspect:size.width/size.height)
            precondition(scan.stage == (index == 0 ? .pick : .redraft))
            if index > 0 { precondition(scan.progress == index) }
            let run = DraftRun(id:"fixture",season:"test",heroClass:"Warrior",cards:["A"])
            let layer = ArenaMetricLayer(scan:scan,stats:ArenaStatsFile(),run:run,choices:["A","B","C"])
            precondition(layer.values.count == 3 && layer.chosenHero != nil)
            for i in 0..<3 {
                let r = layer.rect(i,in:size)
                if index == 0 {
                    precondition(abs(r.midX - (318 + CGFloat(i)*176)) < 5 && abs(r.midY-411) < 6)
                } else {
                    precondition(abs(r.midX - (309.5 + CGFloat(i)*179.86)) < 1 && abs(r.midY-407.32) < 1)
                }
                precondition(r.width < scan.spacing*size.width && r.maxY < layer.bar(in:size).minY)
            }
            if index == 2 { precondition(scan.stabilized(after:last,size:size).progress == 2) }
            last = scan
        }
        let reference = scanner.classify(joined,aspect:1512/897,contentTop:28/897)
        for prompt in [normal,split,joined,[line("Draft a new card (3/5)",200,480)]] {
            let scan = scanner.classify(prompt,aspect:1512/897,contentTop:28/897,redrafting:true)
            precondition(scan.anchors == reference.anchors && scan.spacing == reference.spacing)
            precondition(abs(scan.anchors[1].y*1794-1097) < 2 && abs(scan.spacing*3024*0.77-354) < 1)
        }
        var partial = reference, prior = reference
        prior.ids = ["A","B",nil]
        partial.ids = ["A",nil,"C"]
        precondition(partial.stabilized(after:prior,size:size).ids == ["A","B","C"])
        partial.progress = 3
        precondition(partial.stabilized(after:prior,size:size).ids == partial.ids)
        for size in [size,CGSize(width:1512,height:894),CGSize(width:1024,height:768),CGSize(width:2560,height:1080)] {
            let top:CGFloat = size.height == 894 ? 28/894 : 0
            let aspect = size.width/size.height
            let field = min(1-top,aspect*0.75)
            let x = 0.5-field*0.164/aspect, y = (1+top)/2-field*0.34
            var stable:ArenaScan?
            for jitter:CGFloat in [0,0.009,-0.012,0.004] {
                let prompt = ArenaVision.Line(text:"为你的套牌选择一张牌",box:.init(x:x-0.08+jitter,y:y-0.01,width:0.16+jitter,height:0.02+jitter))
                var value = scanner.classify([prompt],aspect:aspect,contentTop:top)
                precondition(value.stage == .pick && value.anchors.count == 3)
                value.deckCount = 5
                value.ids = ["A","B","C"]
                if let stable {
                    value.ids[1] = nil
                    value.deckRows = ["D"]
                    let merged = value.stabilized(after:stable,size:size)
                    precondition(merged.metricLayer(for:DraftBook()) == stable.metricLayer(for:DraftBook()))
                    precondition(stable.recognitionDelay == 2 && value.recognitionDelay < 0.75)
                    precondition(value.stillShows(stable))
                    precondition(stable.afterPick().ids == [nil,nil,nil] && stable.afterPick().anchors == stable.anchors)
                    precondition(value.stabilized(after:stable.afterPick(),size:size).ids == value.ids)
                    value.deckCount = nil
                    precondition(value.stabilized(after:stable,size:size).ids == stable.ids)
                    value.ids[2] = "X"
                    precondition(!value.stillShows(stable))
                    precondition(value.stabilized(after:stable,size:size).ids == value.ids)
                    value.ids[2] = "C"
                    value.deckCount = 6
                    precondition(!value.stillShows(stable))
                    precondition(value.stabilized(after:stable,size:size).ids == value.ids)
                    let exit = scanner.classify([line("做好准备",100,180)],aspect:aspect)
                    precondition(exit.isReady && !exit.needsRetry(after:stable) && exit.metricLayer(for:DraftBook()) == nil)
                } else { stable = value }
            }
        }
        print("PASS Arena normal picks: stable slots across title jitter, partial OCR, changed offers, counts and exit")
        let sample = ArenaMetrics(pickRate:82,pr6:70,highWinPickRate:0)
        precondition(sample.draftPick == 0 && sample.keptPct == nil && sample.mulliganWR == nil)
        precondition(ArenaMetrics(pickRate:20,pr6:60).draftPick == 20)
        precondition(ArenaCommunity.grade(60,among:[40,50,60]) == "A")
        precondition(ArenaCommunity.grade(50,among:[50,50,50]) == "B")
        print("PASS Arena draft: Chinese headings, redraft progress, three panels, grades and separate mulligan rates")
    }

    private static func checkRecap() {
        var book = DraftBook()
        var ended = DraftRun(id:"done",season:book.season,mode:"Underground")
        ended.games = [true,true,false,false,false].enumerated().map {
            ArenaOutcome(key:String($0.offset),won:$0.element,opponent:"Mage")
        }
        var old = DraftRun(id:"old",season:"previous")
        old.games = Array(ended.games.suffix(2))
        let draft = DraftRun(id:"draft",season:book.season,cards:["A"])
        book.runs = [draft,ended,old]
        book.active = draft.id
        let current = ArenaRecapSummary(book:book,allTime:false)
        precondition(current.runs == [draft,ended] && current.completed == [ended] && current.average == "2.00")
        precondition(ArenaRecapSummary(book:book,allTime:true).average == "1.00")
        precondition(ArenaRecapSummary(book:DraftBook(),allTime:false).average == "–")
        for wins in 0...12 {
            precondition(ArenaRecapSummary.groups.filter { $0.contains(wins) }.count == 1)
        }
        precondition(ArenaOverlay.showsDraftRecap(enabled:true,closed:false))
        precondition(!ArenaOverlay.showsDraftRecap(enabled:false,closed:false))
        precondition(!ArenaOverlay.showsDraftRecap(enabled:true,closed:true))
        let area = CGRect(x:0,y:0,width:1512,height:894)
        let panel = ArenaOverlay.recapFrame(area:area,height:866,w:134,h:319,legacy:false)
        precondition(panel.minX == 0 && abs(866-panel.maxY-157) < 1 && area.contains(panel))
        let oldPanel = ArenaOverlay.recapFrame(area:area,height:866,w:134,h:319,legacy:true)
        precondition(oldPanel.minX == area.width*0.74 && oldPanel.maxY == 857)
        print("PASS Arena recap: hero visibility, manual close, settings, groups, completed and active runs, seasons")
    }

    private static func checkTrackerClasses() {
        var match = LiveMatch()
        let run = DraftRun(id:"current",season:"test",heroClass:"战士")
        for mode in ["GT_ARENA","GT_UNDERGROUND_ARENA","GT_DRAFT"] {
            match.type = mode
            for me in [1,2] {
                match.me = me
                let other = 3-me
                match.classes = [me:"WARRIOR",other:"MAGE"]
                precondition(match.arenaTrackerClass(for:me,run:nil) == "Warrior")
                precondition(match.arenaTrackerClass(for:other,run:run) == "Mage")
                match.classes = [me:"DEMONHUNTER",other:"Death Knight"]
                precondition(match.arenaTrackerClass(for:me,run:run) == "Demon Hunter")
                precondition(match.arenaTrackerClass(for:other,run:run) == "Death Knight")
                match.classes = [other:"UNKNOWN"]
                precondition(match.arenaTrackerClass(for:me,run:run) == "Warrior")
                precondition(match.arenaTrackerClass(for:other,run:run) == nil)
                match.entities[12] = LiveEntity(owner:other,zone:"PLAY",card:"HERO_01a",type:"HERO")
                precondition(match.arenaTrackerClass(for:other,run:nil) == "Warrior")
                match.entities.removeAll()
            }
        }
        match.type = "GT_RANKED"
        precondition(match.arenaTrackerClass(for:2,run:run) == nil)
        for key in StatFrame.classes {
            let name = ArenaVision.className(key)!
            precondition(ArenaVision.className(arenaClassZh(name)) == name)
            precondition(ClassCrestStore.image(name)?.isValid == true)
            precondition(HeroPortraitStore.image(name)?.isValid == true)
        }
        print("PASS Arena tracker crests: 11 classes, both controllers, hero skins and missing opponent")
    }

    private static var trackerPreview:some View {
        let record = TrackerStatRecord(deckID:"fixture",deckName:"战士",mode:"Underground",rank:"–",wins:0,losses:1,lastRecognized:Date())
        let deck:[TrackerCardSeed] = [
            .init(name:"斩杀",cost:1,count:1,marker:nil,cardID:"CORE_CS2_108"),
            .init(name:"针岩图腾",cost:2,count:2,marker:nil,cardID:"DEEP_008"),
            .init(name:"岩肤护甲商",cost:2,count:1,marker:nil,cardID:"TTN_469"),
            .init(name:"蒸汽守卫",cost:3,count:2,marker:nil,cardID:"TTN_468")
        ]
        let hidden = [TrackerCardSeed(name:"Unknown card",cost:0,count:4,marker:nil)]
        return HStack(alignment:.top,spacing:20) {
            ForEach([false,true],id:\.self) { own in
                let zones = [
                    TrackerZoneSeed(id:"Deck",label:"牌库",total:own ? 6 : 4,cards:own ? deck : hidden,shaded:false,showTotal:true),
                    TrackerZoneSeed(id:"Hand",label:"手牌",total:own ? 1 : 4,cards:own ? [deck[0]] : hidden,shaded:false,showTotal:true)
                ]
                let side = TrackerSideSeed(handCount:zones[1].total,deckCount:zones[0].total,matchupLabel:nil,matchupWinRate:nil,
                                           matchupWins:nil,matchupLosses:nil,globalEffects:[],zones:zones)
                TrackerColumnView(side:side,isPlayer:own,deck:nil,record:own ? record : nil,topName:own ? "地下竞技场 · 战士" : "对手",
                    highlightedNames:[],focusRowKey:nil,onHover:{ _,_,_ in },onTap:{ _,_ in },compact:true,
                    actions:TrackerActions(deckCode:nil,settings:{},minimize:{},close:{},includesCorrection:true),
                    arenaClass:own ? "Warrior" : "Mage")
                    .frame(width:247)
            }
        }.environmentObject(ReferenceLibraryBackend()).environment(\.trackerTheme,.arena)
            .frame(width:546,height:410,alignment:.top).padding(.top,12)
    }

    private static func render<V:View>(_ view:V,size:CGSize,path:String) async throws {
        // ImageRenderer omits the AppKit-backed scroll view containing
        // the recent runs. Exercise the same hosting path as the overlay.
        let rect = CGRect(x:-12000,y:-12000,width:size.width,height:size.height)
        let panel = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        let host = NSHostingView(rootView:view.preferredColorScheme(.dark))
        host.sizingOptions = []
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(nanoseconds:400_000_000)
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in:host.bounds)
            else { throw CocoaError(.fileWriteUnknown) }
        host.cacheDisplay(in:host.bounds,to:bitmap)
        guard let data = bitmap.representation(using:.png,properties:[:])
            else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to:URL(fileURLWithPath:path),options:.withoutOverwriting)
    }

    private static func checkOpening() throws {
        let leaders = ["WW_815","TTN_092","END_036"]
        let screen = ArenaScan(stage:.legendary,ids:leaders,deckCount:0)
        let opening = ArenaOpening(leaders:leaders)
        let rows = opening.rows(for:"Hunter")
        precondition(rows.count == 12 && rows[0] == leaders[0] && rows[4] == leaders[1] && rows[8] == leaders[2])
        precondition(opening.rows(for:"Mage") == leaders)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        var store = ArenaStore(root:root)
        var state = LiveSnapshot(scene:"DRAFT",session:"/fixture/Hearthstone_2026_11_10_23_00_00")
        func lines(_ events:[String]) {
            state.arenaMessages = events.map { .init(time:"23:02:10",event:.draft($0)) }
            state.arenaCount += events.count
            store.consume(state,catalog:[:])
        }
        let header = "DraftManager.OnChoicesAndContents - Draft Deck ID: 42, Hero Card = HERO_05"
        lines([header])
        for id in [leaders[2],leaders[2],leaders[2],leaders[0],leaders[1]] {
            store.observe(screen)
            lines(["Client chooses: preview (\(id))"])
            store.observe(.init(stage:.package,ids:ArenaOpening.hunter[id]!))
            precondition(store.current?.cards.isEmpty == true && store.current?.first == nil && store.current?.picks == nil)
        }
        store = ArenaStore(root:root)
        store.consume(state,catalog:[:])
        precondition(store.book.opening?.contents.count == 3 && store.current?.cards.isEmpty == true)
        let team = Array(rows[4..<8])
        var skipped = store.book
        skipped.observedOffer = ["A","B","C"]
        skipped.apply(.draft("Client chooses: next (A)"),date:Date(),catalog:[:])
        precondition(skipped.current?.cards == team + ["A"] && skipped.current?.picks?.count == 2)
        skipped.apply(.draft("Client chooses: duplicate (A)"),date:Date(),catalog:[:])
        precondition(skipped.current?.cards == team + ["A","A"] && skipped.opening == nil)
        var incomplete = store.book
        incomplete.opening?.contents = [:]
        incomplete.apply(.draft("Client chooses: next (A)"),date:Date(),catalog:[:])
        precondition(incomplete.current?.cards.isEmpty == true && incomplete.opening?.followups == ["A"])
        _ = incomplete.observeOpening(.init(stage:.pick,deckCount:5,deckRows:team + ["B"]),index:0)
        precondition(incomplete.current?.cards.isEmpty == true)
        _ = incomplete.observeOpening(.init(stage:.pick,deckCount:5,deckRows:team + ["A"]),index:0)
        precondition(incomplete.current?.cards == team + ["A"] && incomplete.opening == nil)
        print("PASS Arena skipped 4/30, normal duplicate, no static team inference, conflicting and confirmed 5/30")

        store.observe(.init(stage:.pick,deckCount:0))
        precondition(store.current?.cards.isEmpty == true)
        store.observe(.init(stage:.pick,deckCount:4,deckRows:[team[0]]))
        store.observe(.init(stage:.pick,deckCount:4,deckRows:team))
        precondition(store.current?.cards == team && store.current?.picks == [.init(offered:leaders,selected:team[0],phase:"legendary")])
        let confirmed = [header] + team.map { "Draft deck contains card " + $0 }
        lines(confirmed)
        lines(confirmed)
        precondition(store.current?.cards == team && store.current?.picks?.count == 1)
        for _ in 0..<2 {
            store.observe(.init(stage:.pick,ids:["A","B","C"]))
            lines(["Client chooses: duplicate (A)"])
        }
        precondition(store.current?.counts["A"] == 2 && store.current?.cards.count == 6 && store.current?.picks?.count == 3)
        var legacy = DraftBook()
        legacy.start("legacy",date:Date())
        legacy.runs[0].cards = Array(repeating:leaders[2],count:3)
        legacy.runs[0].first = leaders[2]
        legacy.runs[0].picks = Array(repeating:.init(offered:leaders,selected:leaders[2]),count:2)
        legacy.observedOffer = leaders
        var upgrade = legacy
        precondition(!upgrade.repairRepeatedPreviews(isLegendary:{ _ in false }))
        precondition(upgrade.repairRepeatedPreviews(isLegendary:leaders.contains))
        precondition(upgrade.current?.cards.isEmpty == true && upgrade.current?.picks == nil)
        precondition(!upgrade.repairRepeatedPreviews(isLegendary:leaders.contains))
        var mismatch = screen
        mismatch.deckCount = 4
        precondition(!legacy.observeOpening(mismatch,index:0) && legacy.current?.cards.count == 3)
        precondition(legacy.observeOpening(screen,index:0))
        precondition(legacy.current?.cards.isEmpty == true && legacy.current?.first == nil && legacy.current?.picks == nil)
        legacy.start("other",date:Date())
        precondition(legacy.opening == nil)
        let other = ArenaScan(stage:.legendary,ids:["X","Y","Z"],deckCount:0)
        _ = legacy.observeOpening(other,index:0)
        legacy.apply(.draft("Client chooses: preview (Y)"),date:Date(),catalog:[:])
        _ = legacy.observeOpening(.init(stage:.package,ids:["D","D","F"]),index:0)
        precondition(legacy.opening?.rows(for:"Mage") == ["X","Y","D","D","F","Z"])
        _ = legacy.observeOpening(.init(stage:.pick,deckCount:4,deckRows:["X","T"]),index:0)
        precondition(legacy.current?.cards.isEmpty == true)
        _ = legacy.observeOpening(.init(stage:.pick,deckCount:4,deckRows:["X","T","T","U"]),index:0)
        precondition(legacy.current?.counts["T"] == 2 && legacy.current?.first == "X")
        precondition(!ArenaScan(stage:.legendary,ids:["A",nil,"C"]).needsRetry(after:.init(stage:.package)))

        let vision = ArenaVision(catalog:[:])
        for size in [CGSize(width:1512,height:895),CGSize(width:1920,height:1080),CGSize(width:1024,height:768)] {
            var previous = [CGRect]()
            for h in [0.019,0.026,0.022] {
                let label = ArenaVision.Line(text:"包含卡牌：",box:CGRect(x:0.46,y:0.25,width:0.065,height:h))
                let scan = vision.classify([label],aspect:size.width/size.height,contentTop:size.width == 1512 ? 28/895 : 0)
                let layer = ArenaMetricLayer(scan:scan,stats:ArenaStatsFile(),run:legacy.current!,choices:[])
                let frames = scan.anchors.indices.map { layer.rect($0,in:size) }
                precondition(frames.count == 3 && (previous.isEmpty || previous == frames))
                precondition(frames[0].maxY < frames[1].minY && frames[1].maxY < frames[2].minY)
                previous = frames
            }
        }
        print("PASS Arena legendary preview, repeated clicks, team changes, resume, legacy repair, confirmed copies and stable row geometry")
    }

    private static func checkPickEvidence() throws {
        let legacy = Data(#"{"offered":["A","B","C"],"selected":"A"}"#.utf8)
        let old = try JSONDecoder().decode(ArenaPick.self,from:legacy)
        precondition(old.deckBefore == nil && old.phase == nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        var store = ArenaStore(root:root)
        var state = LiveSnapshot(scene:"DRAFT",session:"/fixture/Hearthstone_2026_11_10_23_00_00")
        func lines(_ events:[String]) {
            state.arenaMessages = events.map { .init(time:"23:04:10",event:.draft($0)) }
            state.arenaCount += events.count
            store.consume(state,catalog:[:])
        }
        let header = "OnChoicesAndContents - Draft Deck ID: 52, Hero Card = HERO_08"
        let initial = ["LEG","X","X","A"]
        let contents = [header] + initial.map { "Draft deck contains card " + $0 } + ["SetDraftMode - DRAFTING"]
        let offer = ["A","B","C"]
        let click = "Client chooses: duplicate (A)"
        lines(contents)
        store.observe(.init(stage:.pick,ids:offer,deckCount:4,deckRows:["X","X"]))
        store = ArenaStore(root:root)
        lines([click])
        let expected = ArenaPick(offered:offer,selected:"A",deckBefore:initial,phase:"draft")
        precondition(store.current?.picks == [expected] && store.current?.cards == initial + ["A"])
        store.observe(.init(stage:.pick,ids:offer,deckCount:6)) // one unseen card
        lines([click])
        precondition(store.current?.picks?.last?.deckBefore == nil)
        store.observe(.init(stage:.pick,ids:offer,deckCount:6,deckRows:["X","X","X"]))
        lines([click])
        precondition(store.current?.picks?.last?.deckBefore == nil)
        store.observe(.init(stage:.pick,ids:offer,deckCount:7))
        lines(["Draft choice: A","Draft choice: D","Draft choice: E",click])
        precondition(store.current?.picks?.last?.offered == ["A","D","E"] && store.current?.picks?.last?.deckBefore == nil)
        store.observe(.init(stage:.pick,ids:offer,deckCount:8))
        lines(contents + [click])
        precondition(store.current?.picks?.last?.deckBefore == nil)
        store.observe(.init(stage:.pick,ids:offer,deckCount:5))
        lines(["Got new redraft deck with ID: 53"])
        store.observe(.init(stage:.redraft,ids:offer,deckCount:5))
        lines([click])
        let restored = ArenaStore(root:root).current?.picks
        precondition(restored?.last?.phase == "redraft" && restored?.last?.deckBefore == nil)
        precondition(restored?.first == expected && restored?.count == 6)
        print("PASS Arena pre-pick evidence: legacy decode, copies, count, conflicting offer, re-entry, redraft, SQLite")
    }

    @inline(never)
    private static func checkReplayRows() {
        let session = "Hearthstone_2026_11_10_23_00_00-"
        var run = DraftRun(id:"replay",season:"test",mode:"Underground")
        run.hero = "HERO_11"
        run.confirmedScore = .init(beforeGame:session+"23:59:56.0000000",wins:1,losses:0)
        precondition(ReplayRecord.arenaGames([run]).isEmpty)
        run.games = [
            .init(key:session+"23:59:56.0000000",won:true,opponent:"DEMONHUNTER",wentFirst:false,durationSeconds:75),
            .init(key:session+"00:02:00.0000000",won:false,opponent:"法师",wentFirst:true),
            .init(key:session+"00:10:00.0000000",won:nil,opponent:"HERO_08")
        ]
        let rows = ReplayRecord.arenaGames([run])
        precondition(rows.count == 3 && Set(rows.map(\.id)).count == 3)
        precondition(rows[0].id == "arena-replay" && rows[0].duration == "1:15" && rows[0].isFirst == false)
        precondition(rows.allSatisfy { $0.arenaRunID == run.id && $0.playerClass == "Death Knight" && $0.variant == "Arena Underground" })
        precondition(rows.map(\.opponentClass) == ["Demon Hunter","Mage","Mage"])
        precondition(rows.map(\.outcome.label) == ["胜利","失败","平局"])
        precondition(rows.map(\.outcome.shortLabel) == ["胜","负","平"])
        precondition(rows[1].playedAt.timeIntervalSince(rows[0].playedAt) == 124)
        precondition(run.replayMatches.map(\.scoreBefore) == ["1 - 0","2 - 0","2 - 1"])
        let backend = ReplaysBackend()
        backend.records = rows
        for (index,row) in rows.enumerated() {
            precondition(backend.openLocal(URL(string:"firestone://replay/"+row.id)!))
            precondition(backend.selectedReplay.arenaGameKey == run.games[index].key)
        }
        run.mode = "Arena"
        run.games = [.init(key:"old",won:false,opponent:"")]
        let old = ReplayRecord.arenaGames([run])[0]
        precondition(old.variant == "Arena Normal" && old.opponentClass == "Unknown" && old.playedAt == run.created)
        print("PASS Arena per-game replay links, portraits, result labels, score correction and midnight")
    }

    static func run(_ paths:[String]) async throws {
        checkReplayRows()
        try checkPickEvidence()
        try checkOpening()
        checkRecap()
        checkTrackerClasses()
        var scoreRun = DraftRun(id:"score",season:"test",mode:"Underground")
        let session = "Hearthstone_2026_11_10_23_00_00-"
        let next = session + "00:10:00.0000000"
        scoreRun.confirmedScore = .init(beforeGame:next,wins:0,losses:1)
        precondition(scoreRun.includesCorrection && scoreRun.losses == 1 && scoreRun.games.isEmpty)
        scoreRun.games.append(.init(key:next,won:false,opponent:"Mage"))
        scoreRun = try JSONDecoder().decode(DraftRun.self,from:JSONEncoder().encode(scoreRun))
        precondition(scoreRun.wins == 0 && scoreRun.losses == 2 && !scoreRun.finished && scoreRun.games.count == 1)
        scoreRun.games.append(.init(key:session+"23:45:00.0000000",won:false,opponent:"Hunter"))
        precondition(!scoreRun.includesCorrection && scoreRun.losses == 2)
        scoreRun.games.append(.init(key:session+"00:20:00.0000000",won:true,opponent:"Warrior"))
        precondition(scoreRun.wins == 1 && scoreRun.losses == 2)
        print("PASS Arena score checkpoint, midnight, persistence and late result deduplication")
        for count in [0,9,29,30] {
            let draft = DraftRun(id:"draft",season:"test",cards:Array(repeating:"A",count:count))
            let view = ArenaDeckPanel(run:draft,stats:ArenaStatsFile(),catalog:[:],ready:true)
            precondition(view.header == "选牌 · \(count) / 30" && view.options.isEmpty)
        }
        print("PASS Arena ready screen: incomplete and complete counts include repeated copies")
        checkDraftRecognition()
        checkDraftGeometry()
        try await checkFeed()
        try await checkArenaResume()
        try checkArenaLaunch()
        let prefix = "arena/Underground/warrior/"
        var f = StatFrame()
        f.rows = [prefix+"all/game":[3,7],prefix+"all/deck":[2,2],prefix+"A/deck":[2,2]]
        func metric() -> ArenaMetrics { StatSlice(frame:f,prefix:prefix,source:"fixture").arena("A") }
        precondition(metric().deckImpact == nil)
        f.rows[prefix+"all/deck"] = [6,10]
        f.rows[prefix+"A/deck"] = [4,5]
        f.rows[prefix+"A/draw"] = [1,3]
        precondition(metric().deckImpact == 20 && metric().drawnImpact == nil)
        f.rows[prefix+"A/deck"] = [6,10]
        precondition(metric().deckImpact == nil)
        print("PASS Arena impact cohort, percentage points, sample and control guards")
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
        batch([.draft("DraftManager.OnBegin - Got new draft deck with ID: 42")])
        let heroScreen = ArenaScan(stage:.hero,ids:["Priest","Mage","Druid"])
        store.observe(heroScreen)
        store.observe(heroScreen)
        batch([.draft(header)])
        store.observe(ArenaScan(stage:.pick,ids:["A","B","C"]))
        batch([.draft("Client chooses: First (A)"),.draft(header),.draft(card+"A"),.draft(card+"B"),.draft(card+"A")])
        let run = store.current!
        precondition(run.heroClass == "Mage" && run.first == "A" && run.counts == ["A":2,"B":1])
        precondition(store.stats.heroMetrics("Mage").pickRate == 100 && store.stats.heroMetrics("Druid").pickRate == 0)
        precondition(store.stats.metrics("A",run:run).pickRate == 100 && store.stats.metrics("B",run:run).pickRate == 0)
        precondition(run.picks?.count == 1 && store.stats.heroMetrics("Mage").pr6 == nil)
        var stats = ArenaStatsFile()
        precondition(stats.score(run) == nil)
        stats.classes = ["Mage":50]
        stats.cards = ["A":.init(games:100,wins:60)]
        precondition(stats.score(run) == nil)
        stats.cards?["B"] = .init(deckImpact:-5)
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
        precondition(store.stats.heroMetrics("Mage").pr6 == 0)
        var book = DraftBook()
        var finished = run
        finished.mode = "Underground"
        finished.games = (0..<9).map { i in
            let deck = Array(repeating:i < 6 ? "A" : "B",count:30)
            return ArenaOutcome(key:String(i),won:i < 6,opponent:"Druid",deck:deck,draws:i < 6 ? ["A","A"] : ["B"])
        }
        var active = run
        active.id = "ongoing"
        active.mode = "Underground"
        active.games = [ArenaOutcome(key:"active",won:false,opponent:"Druid",deck:Array(repeating:"B",count:30),draws:["B"])]
        book.runs = [active,finished]
        var measured = book
        var mage = active, druid = finished
        mage.heroClass = "Mage"
        mage.games = [.init(key:"first",won:false,opponent:"Druid",wentFirst:true,durationSeconds:32),
                      .init(key:"coin",won:true,opponent:"Druid",wentFirst:false,durationSeconds:70)]
        mage.picks = [.init(offered:["A","B"],selected:"B")]
        druid.heroClass = "Druid"
        druid.picks = [.init(offered:["A","B"],selected:"A")]
        measured.runs = [mage,druid]
        let personal = ArenaStatsBackend(fixtures:true)
        personal.rebuild(measured)
        precondition(personal.total.firstLabel == "0.00%" && personal.total.coinLabel == "100.00%")
        precondition(personal.total.timeText == "0:01:42" && personal.rows.first { $0.heroClass == "Druid" }?.firstLabel == "–")
        let draft = ArenaCardStatsBackend(fixtures:true)
        draft.patchFilter = "All time"
        draft.classFilter = "Mage"
        draft.rebuild(measured)
        precondition(draft.rows.count == 2 && draft.rows.first { $0.id == "A" }?.pickRate == 0)
        precondition(draft.rows.allSatisfy { $0.pickRate6Plus == nil && $0.drawnWR == nil })
        draft.classFilter = "Druid"
        draft.rebuild(measured)
        precondition(draft.rows.first { $0.id == "A" }?.pickRate6Plus == 100)
        draft.sort = .pickRate6Plus
        draft.advancedStats = false
        precondition(draft.sort == .deckWR && ArenaCommunity.rate(nil,2) == nil && ArenaCommunity.rate(3,2) == nil)
        precondition(ArenaCardStatsBackend.matches("mage-hero_08bp",context:"mage"))
        precondition(!ArenaCardStatsBackend.matches("mage-hero_08bp",context:"global"))
        precondition(!ArenaCardStatsBackend.matches("mage-hero_08bp",context:"druid"))
        precondition(draft.sourceSummary.contains("本机对局"))
        print("PASS Arena first/coin, missing results, duration, class isolation, 6+ and advanced sort")
        var computed = ArenaStatsFile()
        computed.local = ArenaLocalStats(book:book,aliases:[:])
        let positive = computed.metrics("A",run:finished), negative = computed.metrics("B",run:finished)
        precondition(positive.deckImpact == 40 && positive.drawnImpact == 40)
        precondition(negative.deckImpact == nil && negative.drawnImpact == nil)
        precondition(positive.pr6 == 100 && computed.heroMetrics("Mage").pr6 == 100)
        precondition(computed.heroMetrics("Mage").pickRate == 100)
        book.season = "new"
        computed.local = ArenaLocalStats(book:book,aliases:[:])
        precondition(computed.metrics("A",run:finished).deckImpact == nil)
        print("PASS local Arena statistics: offers, class, deck snapshots, drawn cards, completed runs, season reset")
        let loaded = ArenaStore(root:root)
        loaded.consume(state,catalog:[:])
        precondition(loaded.current == store.current && loaded.book.runs.count == 1)
        let season = loaded.book.season
        loaded.beginSeason()
        precondition(loaded.book.season != season && loaded.book.runs.first?.season == season)
        let sample = try JSONDecoder().decode(ArenaStatsFile.self,from:Data(#"""
        {
          "classes":{"Mage":50,"Arena/Mage":52},
          "cards":{
            "A":{"drawn":200,"drawnThenWin":113,"decksWithCard":200,"decksWithCardThenWin":100},
            "B":{"drawn":0,"drawnThenWin":0,"games":0,"wins":0},
            "C":{"drawn":4,"drawnThenWin":0,"pickRate":101,"pr6":-1}
          }
        }
        """#.utf8))
        let a = sample.metrics("A",run:run)
        precondition(a.drawnImpact == 4.5 && a.deckImpact == -2 && a.displayedImpact == -2)
        let b = sample.metrics("B",run:run)
        precondition(b.drawnImpact == nil && b.deckImpact == nil)
        let c = sample.metrics("C",run:run)
        precondition(c.drawnImpact == -52 && c.pickRate == nil && c.pr6 == nil)
        var missing = sample
        missing.classes = nil
        precondition(missing.metrics("A",run:run).drawnImpact == nil)
        func green(_ color:Color) -> CGFloat { NSColor(color).usingColorSpace(.sRGB)!.greenComponent }
        precondition(ArenaMetricColor.rate(50) == ArenaMetricColor.rate(100))
        precondition(ArenaMetricColor.rate(50) == ArenaMetricColor.impact(0.01))
        precondition(ArenaMetricColor.rate(49.9) != ArenaMetricColor.rate(50))
        precondition(green(ArenaMetricColor.rate(0)) < green(ArenaMetricColor.rate(25)))
        precondition(green(ArenaMetricColor.rate(25)) < green(ArenaMetricColor.rate(49)))
        precondition(green(ArenaMetricColor.impact(-8)) < green(ArenaMetricColor.impact(-1)))
        precondition(green(ArenaMetricColor.impact(-1)) < green(ArenaMetricColor.impact(0)))
        precondition(ArenaMetricColor.rate(nil) != ArenaMetricColor.rate(0))
        print("PASS Arena rates: class baseline, draw/deck deltas, zero samples, 50% boundary and color gradients")
        let heroStats = try JSONDecoder().decode(ArenaStatsFile.self,from:Data(#"{"heroes":{"Warrior":{"pickRate":42,"pr6":12.5},"Priest":{"pickRate":0,"pr6":109}}}"#.utf8))
        precondition(heroStats.heroMetrics("Warrior").pickRate == 42 && heroStats.heroMetrics("Warrior").pr6 == 12.5)
        precondition(heroStats.heroMetrics("Priest").pickRate == 0 && heroStats.heroMetrics("Priest").pr6 == nil)
        precondition(heroStats.heroMetrics("Druid").pickRate == nil)
        let empty = ArenaVision(catalog:[:])
        let legend = ArenaVision.Line(text:"为你的套牌选择一个传说团队：",box:CGRect(x:0.294,y:0.147,width:0.225,height:0.03))
        let initial = empty.classify([legend],aspect:1.693)
        precondition(initial.stage == .legendary && initial.anchors.count == 3)
        precondition(abs(initial.anchors[1].x - 0.409) < 0.004 && abs(initial.anchors[1].y - 0.57) < 0.01)
        let prior = root.appendingPathComponent("legacy")
        let previous = ArenaStore(root:prior)
        var old = LiveSnapshot(scene:"DRAFT",session:state.session)
        old.arenaMessages = [.init(time:"23:02:00",event:.draft(header))]
        old.arenaCount = 1
        previous.consume(old,catalog:[:])
        previous.observe(ArenaScan(stage:.redraft))
        precondition(previous.book.redrafting)
        let restored = ArenaStore(root:prior)
        precondition(!restored.book.redrafting && restored.current?.heroClass == "Mage")
        restored.observe(ArenaScan(stage:.legendary,ids:["A","B","C"]))
        old.arenaMessages = [.init(time:"23:02:05",event:.draft("Client chooses: First (B)"))]
        old.arenaCount += 1
        restored.consume(old,catalog:[:])
        precondition(restored.current?.first == nil && restored.book.opening?.preview == "B")
        old.arenaMessages = ([header]+["B","X","Y","Z"].map { card+$0 }).map { .init(time:"23:02:06",event:.draft($0)) }
        old.arenaCount += old.arenaMessages.count
        restored.consume(old,catalog:[:])
        precondition(restored.current?.first == "B" && restored.book.replacements.isEmpty)
        restored.observe(ArenaScan(stage:.redraft))
        let valid = ArenaStore(root:prior)
        precondition(valid.book.redrafting && valid.current?.first == "B")
        print("PASS legendary group: isolated from loss redraft, previous flag repaired, first pick retained")
        var pending = valid.book
        pending.choices = ["A","B","C"]
        let rewards = ArenaVision.Line(text:"最佳奖励",box:CGRect(x:0.4,y:0.36,width:0.2,height:0.05))
        let fraction = ArenaVision.Line(text:"2/5",box:CGRect(x:0.4,y:0.15,width:0.1,height:0.03))
        let lobby = empty.classify([rewards,fraction],aspect:1.77)
        precondition(lobby.stage == .idle && lobby.metricLayer(for:pending) == nil)
        precondition(ArenaScan().metricLayer(for:pending) == nil)
        precondition(initial.metricLayer(for:pending)?.stage == .legendary)
        let size = CGSize(width:1512,height:893)
        precondition(ArenaScan().needsRetry(after:initial))
        precondition(!lobby.needsRetry(after:initial))
        precondition(lobby.stabilized(after:initial,size:size).isRewards)
        var settled = initial
        settled.ids = ["A","B","C"]
        var jitter = settled
        jitter.anchors[0].x += 0.001
        jitter.anchors[1].y -= 0.003
        jitter.ids[2] = nil
        precondition(jitter.needsRetry(after:ArenaScan()))
        let stable = jitter.stabilized(after:settled,size:size)
        precondition(stable == settled)
        jitter.ids[2] = "D"
        precondition(jitter.stabilized(after:settled,size:size) == jitter)
        let runForDisplay = DraftRun(id:"test",season:"local")
        func rendered(_ value:ArenaScan) -> ArenaMetricLayer {
            ArenaMetricLayer(scan:value,stats:ArenaStatsFile(),run:runForDisplay,choices:[])
        }
        precondition(rendered(stable) == rendered(settled) && rendered(jitter) != rendered(settled))
        print("PASS Arena overlay: retry misses, stable geometry, changed offer, immediate reward dismissal")
        let nextOffer = empty.classify([fraction],aspect:1.77)
        precondition(nextOffer.metricLayer(for:pending)?.stage == .redraft)
        print("PASS Arena rewards and unknown screens hide metrics with cached choices, draft restores them")
        let title = ArenaVision.Line(text:"Choose a Hero",box:CGRect(x:0.31,y:0.15,width:0.20,height:0.03))
        let ribbons = ["Demon Hunter","Unknown","Death Knight"].enumerated().map { offset,name in
            ArenaVision.Line(text:name,box:CGRect(x:0.20+Double(offset)*0.16,y:0.44,width:0.1,height:0.02))
        }
        let partial = empty.classify([title]+ribbons,aspect:1.7)
        precondition(partial.stage == .hero && partial.ids == ["Demon Hunter",nil,"Death Knight"])
        for (label,stage) in [("选择一张卡牌",ArenaStage.pick),("为你的套牌选择一张新卡牌 (2/5)",.redraft),("包含的卡牌",.package),("从套牌中移除5张牌",.discard),("选择英雄",.idle)] {
            let scan = empty.classify([.init(text:label,box:.init(x:0.35,y:0.18,width:0.2,height:0.03)),
                .init(text:"32 / 30",box:.init(x:0.71,y:0.87,width:0.05,height:0.03))],aspect:1.77)
            precondition(scan.editingCount == (stage == .discard ? 32 : nil))
            precondition(scan.stage == stage)
            if stage == .redraft { precondition(scan.progress == 2) }
        }
        print("PASS Arena: snapshots, first pick, duplicate weighting, missing data, two five-card redrafts, persisted record, seasons, isolation, Chinese prompts")
        if paths.count == 2, paths.first == "--tracker-preview" {
            try await render(trackerPreview,size:CGSize(width:546,height:410),path:paths[1])
            return
        }
        if paths.count == 2, paths.first == "--recap-preview" {
            var book = DraftBook()
            var example = DraftRun(id:"example",season:book.season,mode:"Underground",heroClass:"Mage")
            example.games = [true,true,false,false,false].enumerated().map {
                ArenaOutcome(key:String($0.offset),won:$0.element,opponent:"Warrior")
            }
            book.runs = [example]
            let view = ArenaRecap(book:book,catalog:[:],close:{}).frame(width:194,height:460)
            try await render(view,size:CGSize(width:194,height:460),path:paths[1])
            return
        }
        guard !paths.isEmpty else { return }
        let file = FSResources.roots.map { $0.appendingPathComponent("ReferenceLibrary/reference_library.json") }
            .first { FileManager.default.fileExists(atPath:$0.path) }!
        let library = try JSONDecoder().decode(RefLibrary.self,from:Data(contentsOf:file))
        let catalog = Dictionary((library.cards+ArenaVision.heroes).map { ($0.id,$0) },uniquingKeysWith:{a,_ in a})
        let vision = ArenaVision(catalog:catalog)
        if paths.count == 2, paths.first == "--opening-preview" {
            let opening = ArenaOpening(leaders:["WW_815","TTN_092","END_036"])
            let options = opening.rows(for:"Hunter")
            precondition(options.allSatisfy { catalog[$0] != nil })
            await withTaskGroup(of:Void.self) { group in
                for id in options { group.addTask { @MainActor in _ = await DeckbuilderTileImageCache.shared.load(cardID:id) } }
            }
            let run = DraftRun(id:"fixture",season:"test",heroClass:"Hunter")
            let view = ArenaDeckPanel(run:run,stats:ArenaStatsFile(),catalog:catalog,options:options,leaders:opening.leaders,pickColumn:true,impactColumn:true)
                .frame(width:226,height:347).environmentObject(ReferenceLibraryBackend()).environment(\.trackerTheme,.arena)
            try await render(view,size:CGSize(width:226,height:347),path:paths[1])
            return
        }
        for (idx,path) in paths.enumerated() {
            guard let cg = NSImage(contentsOfFile:path)?.cgImage(forProposedRect:nil,context:nil,hints:nil) else { throw CocoaError(.fileReadCorruptFile) }
            let scan = vision.read(cg)
            print("stage",scan.stage,"deck",scan.deckCount ?? -1,"progress",scan.progress ?? -1,"candidates",scan.ids.map { $0 ?? "–" },"positions",scan.anchors)
            if idx == 8 {
                precondition(scan.isRewards && scan.stage == .idle && scan.metricLayer(for:pending) == nil)
                continue
            }
            if paths.count >= 4 { precondition((scan.metricLayer(for:pending) != nil) == (idx != 3)) }
            if idx == 6 || idx == 7 {
                precondition(scan.stage == .legendary && scan.ids == ["BE_055","BE_557","BE_013"])
                let xs = [792.0,1245,1690]
                let bottom = idx == 6 ? 850.0 : 964.0
                for i in 0..<3 {
                    let x = scan.anchors[i].x*CGFloat(cg.width)
                    let y = scan.anchors[i].y*CGFloat(cg.height)
                    let gap = y - scan.spacing*CGFloat(cg.width)*0.08 - bottom
                    precondition(abs(x-xs[i]) < 4 && gap > 8 && gap < 38)
                }
            } else if idx >= 4 {
                precondition(scan.stage == .hero && scan.ids == ["Warrior","Priest","Druid"])
                precondition(scan.anchors.count == 3)
                let expected = idx == 4 ? [0.214,0.445,0.671] : [0.247,0.412,0.572]
                let expectedY = idx == 4 ? 0.912 : 0.565
                for i in 0..<3 {
                    precondition(abs(scan.anchors[i].x-expected[i]) < 0.012 && abs(scan.anchors[i].y-expectedY) < 0.012)
                }
            } else if paths.count >= 4 {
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
