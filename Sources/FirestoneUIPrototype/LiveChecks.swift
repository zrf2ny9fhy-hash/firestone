import AppKit

@MainActor
enum LiveChecks {
    static func journal(_ paths:[String], database:TrackerStatDatabase, importing:Bool = false) throws {
        let overlay = LiveOverlay()
        var count = 0
        let decks = importing ? MyDecksStore.shared.load() ?? [] : []
        for path in paths {
            let dir = URL(fileURLWithPath:path)
            var state = LiveSnapshot(session:path)
            state.match.sessionDate = LiveFeed.date(dir)
            for line in try String(contentsOf:dir.appendingPathComponent("Decks.log"),encoding:.utf8).components(separatedBy:.newlines) {
                state.decks.consume(line)
            }
            for line in try String(contentsOf:dir.appendingPathComponent("Power.log"),encoding:.utf8).components(separatedBy:.newlines) {
                let old = state.match.resolved
                state.match.consume(line)
                let m = state.match
                if !old && m.resolved {
                    let deck = state.decks.queued(for:m)
                    var summary = overlay.summary(m,deck,session:path,sample:database.lastSample)
                    if let existing = decks.first(where:{ $0.id == summary.id }) {
                        summary = DeckSummary(id:summary.id,deckName:summary.deckName,archetype:summary.archetype,
                            heroClass:summary.heroClass,format:summary.format,rank:summary.rank,totalGames:0,totalWins:0,
                            daysAgo:0,usedLabel:"Live",cards:existing.cards,replays:[])
                    }
                    let game = LocalGame(.init(key:state.gameKey,match:m,deck:deck),deck:summary)
                    let success = database.persist(game)
                    guard success else { throw CocoaError(.fileWriteUnknown) }
                    if importing { count += 1; continue }
                    let again = database.persist(game)
                    precondition(success && again)
                    print("game",m.serial,game.deck.format,game.deck.heroClass,game.opponent,game.result,game.turns,game.duration ?? -1,game.first as Any,"cards",summary.cards.reduce(0){ $0+$1.count },"events",game.events.count,"opening",game.opening.count)
                    count += 1
                }
            }
            print("parsed",state.match.serial,"starts")
        }
        let history = database.history()
        print("completed",count,"unique",history.count,"W/L",database.filteredMatchSummary(mode:nil,days:nil,rank:nil,deckID:nil)?.games ?? 0)
        if !importing { precondition(history.count >= count) }
    }

    static func integration() async {
        func socket(_ lit:Bool) -> Bool? {
            let ctx = CGContext(data:nil,width:18,height:18,bitsPerComponent:8,bytesPerRow:72,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            if lit { ctx.setFillColor(red:1,green:0.79,blue:0.22,alpha:1) }
            else { ctx.setFillColor(red:0.23,green:0.15,blue:0.11,alpha:1) }
            ctx.fill(CGRect(x:0,y:0,width:18,height:18))
            return LobbyVision.star(ctx.makeImage()!)
        }
        precondition(LobbyVision.starCount([true,nil,false]) == nil)
        for mask in 0..<8 {
            let slots = (0..<3).map { socket(mask & (1 << $0) != 0) }
            precondition(LobbyVision.starCount(slots) == mask.nonzeroBitCount)
        }
        let db = TrackerStatDatabase.shared
        let model = LiveOverlay()
        let session = "/fixture/Hearthstone_2026_11_10_23_00_00"
        let key = URL(fileURLWithPath:session).lastPathComponent+"-"
        let t = Date().addingTimeInterval(-540)
        let before = LobbySample(reading:.init(format:"Standard",rank:"Diamond 5",stars:3),deckCode:"test",afterKey:key,observed:t)
        let saved = db.saveLobby(before,settling:nil)
        precondition(saved && db.lastSample?.reading == before.reading)
        var m = LiveMatch()
        m.startStamp = "00:00:02.0000000"
        m.startDate = t.addingTimeInterval(10)
        m.duration = 100
        m.me = 1
        m.type = "GT_RANKED"
        m.format = "Standard"
        m.classes = [1:"DEMONHUNTER",2:"DEATHKNIGHT"]
        m.opponentHandEntries = [.init(entityID:42,turn:1),.init(entityID:42,turn:7)]
        m.turn = 8
        m.firstPlayer = 2
        m.outcome = true
        m.phase = .ended
        m.decisions = ["A":true]
        m.events = [.init(turn:1,player:1,action:"Play",card:"A")]
        let deck = LiveDeck(name:"A's test",code:"test",cards:["A":2],format:"Standard")
        var log = LiveDeckLog()
        log.queues = [("23:59:55.0000000",deck)]
        precondition(log.queued(for:m) == deck)
        let d = model.summary(m,deck,session:session,sample:db.lastSample)
        precondition(d.rank == "Diamond 5" && d.stars == 3)
        for format in ["Wild","Standard"] {
            for n in 0...3 {
                var copy = m
                copy.format = format
                let reading = LadderReading(format:format,rank:"Bronze 10",stars:n)
                let sample = LobbySample(reading:reading,deckCode:deck.code,afterKey:key,observed:t)
                let start = model.summary(copy,deck,session:session,sample:sample)
                precondition(start.format == format && start.stars == n && start.rank == "Bronze 10")
            }
        }
        let game = LocalGame(.init(key:key+m.startStamp,match:m,deck:deck),deck:d)
        let ok = db.persist(game) && db.persist(game)
        precondition(ok && db.history().count == 1)
        precondition(db.history().first?.opponentHandEntries == m.opponentHandEntries)
        var legacy = try! JSONSerialization.jsonObject(with:JSONEncoder().encode(game)) as! [String:Any]
        legacy.removeValue(forKey:"opponentHandEntries")
        let old = try! JSONDecoder().decode(LocalGame.self,from:JSONSerialization.data(withJSONObject:legacy))
        precondition(old.opponentHandEntries == nil)
        let bad = LobbySample(reading:.init(format:"Wild",rank:"Gold 3"),deckCode:nil,afterKey:game.id,observed:Date())
        let badSaved = db.saveLobby(bad,settling:game)
        precondition(badSaved && db.history().first?.after == nil)
        let after = LobbySample(reading:.init(format:"Standard",rank:"Diamond 4",stars:0),deckCode:"test",afterKey:game.id,observed:Date())
        let afterSaved = db.saveLobby(after,settling:game)
        precondition(afterSaved && db.history().first?.rank == "Diamond 4" && db.history().first?.deck.rank == "Diamond 5")
        precondition(db.history().first?.currentStars == 0 && db.history().first?.deck.stars == 3)
        precondition(db.history().first?.progression == "Diamond 5 · 3★ → Diamond 4 · 0★")
        let stale = before.before(m,session:"/other")
        precondition(stale == nil)
        m.format = "Wild"
        precondition(before.before(m,session:session) == nil)
        m.type = "GT_CASUAL"
        precondition(model.summary(m,deck,session:session,sample:before).rank == "Unranked")
        let stats = ConstructedStatsBackend(), ranking = ConstructedRankingBackend(), replay = ReplaysBackend()
        let library = ConstructedBackend()
        LocalHistory.shared.reload()
        await library.reload()
        library.rankFilter = "Diamond"
        precondition(library.filteredDecks.count == 1 && library.filteredTotals?.wins == 1)
        precondition(library.filteredDecks.first?.rank == "Diamond 4")
        stats.rank = "Diamond"
        precondition(stats.totalGames == 1 && stats.grandTotal.wins == 1 && stats.winrateCoin == 100)
        stats.format = "标准模式"
        stats.time = "过去7天"
        stats.rank = "钻石"
        precondition(stats.totalGames == 1 && stats.grandTotal.wins == 1)
        stats.format = "狂野模式"
        precondition(stats.totalGames == 0 && stats.grandTotal.games == 0)
        stats.format = "所有模式"
        stats.goingFirstOnly = true
        precondition(stats.grandTotal.games == 0)
        stats.coinOnly = true
        precondition(stats.grandTotal.games == 1)
        precondition(ranking.displayedPoints.first?.value == 9+1.0/4.75)
        precondition(replay.records.count == 1 && replay.selectedReplay.timeline.count == 3)
        model.state.scene = "TOURNAMENT"
        model.state.decks = log
        model.state.decks.selected = deck
        model.manualCode = nil
        precondition(model.rates["A"]?.kept == 100 && model.rates["A"]?.impact == nil)
        m.type = "GT_RANKED"
        m.format = "Standard"
        m.outcome = false
        m.decisions = ["A":false]
        let next = LocalGame(.init(key:game.id+"-swapped",match:m,deck:deck),deck:d)
        let savedSecond = db.persist(next)
        precondition(savedSecond)
        LocalHistory.shared.reload()
        model.manualCode = nil
        precondition(model.rates["A"]?.kept == 50 && model.rates["A"]?.impact == 100)
        model.state.scene = "GAMEPLAY"
        model.state.match = m
        model.state.match.type = "GT_RANKED"
        model.state.match.phase = .mulligan
        model.openingScope.rank = "Diamond"
        precondition(model.openingGames == 2 && model.rates["A"]?.kept == 50 && model.rates["A"]?.impact == 100)
        var brawl = m
        brawl.type = "GT_TAVERNBRAWL"
        brawl.phase = .ended
        precondition(brawl.resolved)
        let summary = model.summary(brawl,deck,session:session,sample:before)
        let extra = LocalGame(.init(key:game.id+"-brawl",match:brawl,deck:deck),deck:summary)
        precondition(db.persist(extra) && db.persist(extra))
        LocalHistory.shared.reload()
        precondition(LocalHistory.shared.games.count == 2 && LocalHistory.shared.brawls.count == 1)
        precondition(replay.records.filter { $0.gameMode == "Brawl" }.count == 1 && replay.recentConstructed().count == 2)
        print("PASS: brawl storage and replay isolation")
        print("PASS: SQLite to lobby, filtered mulligan and localized matchups")
        print("PASS: Standard + Wild 0-3 stars, lobby, midnight, duplicate, format conflict, post-game, SQLite, deck filters, coin, chart and replay")
    }

    static func checkOpponentZones() {
        let model = LiveOverlay()
        model.state.scene = "GAMEPLAY"
        let left = LiveWidget(model:model,slot:1)
        func send(_ text:String) {
            model.state.match.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - " + text)
        }
        send("CREATE_GAME")
        model.state.match.me = 1
        model.state.match.type = "GT_RANKED"
        send("TAG_CHANGE Entity=1 tag=STEP value=MAIN_READY")
        func zones(_ unknown:Bool = true) -> [TrackerZoneSeed] {
            left.trackerZones(grouped:true,showUnknown:unknown)
        }
        precondition(zones().map(\.total) == [0,0])
        for id in 10...28 {
            send("FULL_ENTITY - Creating ID=\(id) CardID=" + (id == 22 ? "PRIVATE" : ""))
            send("tag=CONTROLLER value=2")
            send("tag=ZONE value=" + (id < 22 ? "DECK" : "HAND"))
        }
        let hidden = zones()
        precondition(hidden.map(\.label) == ["牌库","手牌"] && hidden.map(\.total) == [12,7])
        precondition(hidden.flatMap(\.cards).map(\.count) == [12,7] && hidden.flatMap(\.cards).allSatisfy { $0.cardID == nil })
        precondition(zones(false).map(\.total) == [12,7] && zones(false).flatMap(\.cards).isEmpty)
        precondition(left.trackerZones(grouped:false,showUnknown:true).map(\.id) == ["All"])
        send("SHOW_ENTITY - Updating Entity=10 CardID=TIME_875t")
        send("SHOW_ENTITY - Updating Entity=23 CardID=GAME_005")
        let mixed = zones()
        precondition(mixed[0].cards.map(\.count) == [1,11] && mixed[0].cards.first?.cardID == "TIME_875t")
        precondition(mixed[1].cards.map(\.count) == [1,6] && mixed[1].cards.first?.cardID == "GAME_005")
        send("HIDE_ENTITY - Entity=23 tag=ZONE value=HAND")
        send("HIDE_ENTITY - Entity=10 tag=ZONE value=DECK")
        precondition(zones() == hidden)
        send("TAG_CHANGE Entity=10 tag=ZONE value=HAND")
        precondition(zones().map(\.total) == [11,8] && zones().flatMap(\.cards).allSatisfy { $0.cardID == nil })
        send("TAG_CHANGE Entity=24 tag=ZONE value=PLAY")
        send("SHOW_ENTITY - Updating Entity=24 CardID=CS2_182")
        send("TAG_CHANGE Entity=24 tag=ZONE value=HAND")
        precondition(zones(false)[1].cards.first?.cardID == "CS2_182")
        send("CHANGE_ENTITY - Updating Entity=24 CardID=PRIVATE")
        precondition(zones(false)[1].cards.isEmpty)
        func deal(first:Int, direct:Bool = true, mode:String = "GT_RANKED", finish:Bool = true) {
            send("CREATE_GAME")
            model.state.match.me = 1
            model.state.match.type = mode
            send("Player EntityID=2 PlayerID=\(first)")
            send("TAG_CHANGE Entity=2 tag=FIRST_PLAYER value=1")
            for id in 10...13 {
                send("FULL_ENTITY - Creating ID=\(id) CardID=")
                send("tag=ZONE value=DECK")
                send("tag=CONTROLLER value=2")
                send("TAG_CHANGE Entity=\(id) tag=ZONE value=HAND")
                send("TAG_CHANGE Entity=\(id) tag=ZONE_POSITION value=\(id-9)")
            }
            send("FULL_ENTITY - Creating ID=68 CardID=")
            if !direct { send("tag=ZONE value=DECK") }
            send("tag=ZONE value=HAND")
            send("tag=CONTROLLER value=2")
            send("tag=ZONE_POSITION value=5")
            send("TAG_CHANGE Entity=1 tag=STEP value=BEGIN_MULLIGAN")
            if finish { send("TAG_CHANGE Entity=1 tag=STEP value=MAIN_READY") }
        }
        precondition(MetaCardArtStore.image("GAME_005") != nil,"Missing classic Coin art")
        func badges() -> [OpponentHandEntry.Badge] { model.state.match.opponentHand.map(\.badge) }
        for mode in ["GT_RANKED","GT_ARENA","GT_UNDERGROUND_ARENA"] {
            deal(first:1,mode:mode,finish:false)
            precondition(badges() == [.opening,.opening,.opening,.opening,.coin])
            send("Player EntityID=3 PlayerID=2")
            send("TAG_CHANGE Entity=2 tag=MULLIGAN_STATE value=DONE")
            precondition(badges().first == .opening)
            for (id,pos) in [(31,2),(32,4)] {
                send("FULL_ENTITY - Creating ID=\(id) CardID=")
                send("tag=ZONE value=DECK")
                send("tag=CONTROLLER value=2")
                send("TAG_CHANGE Entity=\(id) tag=ZONE value=HAND")
                send("TAG_CHANGE Entity=\(id) tag=ZONE_POSITION value=\(pos)")
                send("TAG_CHANGE Entity=\(pos+9) tag=ZONE value=DECK")
            }
            send("TAG_CHANGE Entity=3 tag=MULLIGAN_STATE value=DONE")
            precondition(badges() == [.kept,.replaced,.kept,.replaced,.coin])
            send("TAG_CHANGE Entity=1 tag=STEP value=MAIN_READY")
            let history = model.state.match.opponentHandEntries
            precondition(history.map(\.badge) == badges())
            let data = try! JSONEncoder().encode(history)
            precondition((try? JSONDecoder().decode([OpponentHandEntry].self,from:data)) == history)
            send("TAG_CHANGE Entity=31 tag=ZONE_POSITION value=1")
            send("TAG_CHANGE Entity=10 tag=ZONE_POSITION value=2")
            precondition(badges() == [.replaced,.kept,.kept,.replaced,.coin])
            send("TAG_CHANGE Entity=1 tag=TURN value=5")
            send("TAG_CHANGE Entity=31 tag=ZONE value=PLAY")
            send("TAG_CHANGE Entity=31 tag=ZONE value=HAND")
            send("TAG_CHANGE Entity=10 tag=CONTROLLER value=1")
            send("TAG_CHANGE Entity=10 tag=CONTROLLER value=2")
            precondition(badges() == [.round(3),.round(3),.kept,.replaced,.coin])
        }
        deal(first:1,finish:false)
        send("FULL_ENTITY - Creating ID=80 CardID=")
        send("tag=ZONE value=HAND")
        send("tag=CONTROLLER value=2")
        send("tag=ZONE_POSITION value=6")
        send("TAG_CHANGE Entity=1 tag=STEP value=MAIN_READY")
        precondition(badges() == [.kept,.kept,.kept,.kept,.coin,.opening])
        let legacyEntry = try! JSONDecoder().decode(OpponentHandEntry.self,from:Data(#"{"entityID":1,"turn":1,"fromMulligan":true}"#.utf8))
        precondition(legacyEntry.badge == .opening)
        print("PASS opponent keep/redraw/coin badges, reorder, bounce, transfer, generated card and old history")
        deal(first:2)
        precondition(zones(false)[1].cards.isEmpty)
        deal(first:1,direct:false)
        precondition(zones(false)[1].cards.isEmpty)
        deal(first:1)
        send("TAG_CHANGE Entity=68 tag=ZONE_POSITION value=3")
        for i in 14...16 {
            send("FULL_ENTITY - Creating ID=\(i) CardID=")
            send("tag=ZONE value=HAND")
            send("tag=CONTROLLER value=2")
        }
        precondition(zones()[1].total == 8 && zones()[1].cards.map(\.count) == [1,7])
        precondition(zones(false)[1].cards.first?.cardID == "GAME_005")
        precondition(model.state.match.opponentHand.filter { $0.isCoin == true }.count == 1)
        send("TAG_CHANGE Entity=68 tag=ZONE value=PLAY")
        send("TAG_CHANGE Entity=68 tag=ZONE value=HAND")
        precondition(zones(false)[1].cards.isEmpty)
        deal(first:1)
        send("CHANGE_ENTITY - Updating Entity=68 CardID=PRIVATE")
        precondition(zones(false)[1].cards.isEmpty)
        send("CREATE_GAME")
        model.state.match.me = 1
        model.state.match.type = "GT_RANKED"
        send("TAG_CHANGE Entity=1 tag=STEP value=MAIN_READY")
        precondition(model.state.match.opponentHand.isEmpty)
        for id in [89,90] {
            send("SHOW_ENTITY - Updating Entity=\(id) CardID=BE_726")
            send("tag=CONTROLLER value=2")
            send("tag=QUEST_PROGRESS_TOTAL value=2")
            send("tag=OBJECTIVE value=1")
            send("tag=ZONE value=SECRET")
        }
        send("TAG_CHANGE Entity=89 tag=QUEST_PROGRESS value=1")
        func sample(_ school:String?,_ type:String = "SPELL") -> RefCard {
            RefCard(id:"example",name:"测试",set:"",setName:nil,type:type,cost:nil,attack:nil,health:nil,
                text:nil,rarity:nil,classes:nil,spellSchool:school,races:nil,mechanics:nil,runeCosts:nil,
                isStandard:true,isWild:true,isArena:true)
        }
        let test = TrackerCounterSeed.spellSchools(in:[sample("FIRE"),sample("fire"),sample("HOLY"),sample(nil),sample("FEL","MINION")])
        precondition(test?.value == "2" && test?.cardID == nil && test?.icon == "schools")
        precondition(test?.explanation.contains("火焰 ×2") == true && test?.explanation.contains("神圣 ×1") == true)
        precondition(TrackerCounterSeed.spellSchools(in:[sample(nil),sample("NONE")]) == nil)
        let dig = TrackerCounterSeed.excavation(5,inferred:true)
        precondition(dig.value == "1/4" && dig.cardID == "WW_001" && dig.cardID == TrackerCounterSeed.excavation(3).cardID)
        let skills = TrackerCounterSeed.cthun(tags:["CTHUN_ABILITY1_USED":2,"CTHUN_ABILITY3_USED":1])
        precondition(skills.value == "2/4" && skills.cardID == "BE_013" && skills.explanation.contains("愤怒、凝视"))
        print("PASS fixed dig and CThun portraits, known spell schools, repeats and distinct abilities")
        let rituals = model.counterItems(2).filter { $0.cardID == "BE_726" }
        precondition(rituals.map(\.value) == ["1/2","0/2"] && rituals.allSatisfy { $0.label == "克苏恩仪式" })
        send("TAG_CHANGE Entity=89 tag=ZONE value=GRAVEYARD")
        precondition(model.counterItems(2).filter { $0.cardID == "BE_726" }.count == 1)
        print("PASS opening Coin, hand positions, use, transform, reset and concurrent objectives")
        print("PASS opponent deck and hand totals, reveal, hide, draw, return and transform")
    }

    static func checkBattleWidgets() {
        let card = FirestoneMulliganCardStat(cardId:"A",drawnBeforeMulligan:10,keptInMulligan:4,
            inHandAfterMulligan:8,inHandAfterMulliganThenWin:4)
        precondition(card.rate(baseline:0.25)?.impact == 25 && card.rate(baseline:0.75)?.impact == -25)
        precondition(card.rate(baseline:0.50)?.impact == 0 && card.rate(baseline:50)?.impact == nil)
        var counts = StatFrame()
        counts.rows = ["A/keep":[3,5],"A/kept":[2,3],"A/swap":[1,2]]
        func localImpact() -> Double? { StatSlice(frame:counts,prefix:"",source:"fixture").opening("A")?.impact }
        precondition(abs((localImpact() ?? 0)-100/6.0) < 0.0001)
        counts.rows["A/swap"] = [1,3]
        precondition(localImpact() == nil)
        print("PASS constructed signed impacts, rate units and inconsistent cohorts")
        var m = LiveMatch()
        func send(_ s:String) { m.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - "+s) }
        func tag(_ id:Int,_ name:String,_ value:String) {
            send("TAG_CHANGE Entity=\(id) tag=\(name) value=\(value)")
        }
        send("CREATE_GAME")
        m.me = 1
        m.firstPlayer = 2
        tag(20,"CONTROLLER","2")
        tag(20,"ZONE","HAND")
        tag(20,"ZONE_POSITION","1")
        tag(1,"STEP","MAIN_READY")
        tag(1,"TURN","3")
        tag(21,"ZONE","HAND")
        tag(21,"CONTROLLER","2")
        tag(21,"ZONE_POSITION","2")
        tag(21,"ZONE","HAND")
        if SettingsCenterBackend.shared.flag("dectrackerShowOpponentTurnDraw"), !OverlayPosition.shared.editing {
            for area in [CGRect(x:0,y:0,width:1512,height:895),CGRect(x:-1920,y:0,width:1920,height:1080)] {
                let title:CGFloat = area.minX < 0 ? 0 : 28
                let size = CGSize(width:area.width,height:area.height-title)
                let viewport = BattleMarkerViewport.make(area:area,title:title,match:m)!
                precondition(!viewport.crop.isEmpty && viewport.crop.height < area.height)
                for i in 0..<2 {
                    let p = OpponentHandLayout.corner(index:i,count:2,size:size)
                    let center = HUDMarker.center(key:"opponent.hand.\(i)",point:p,size:size)
                    let location = CGPoint(x:center.x,y:center.y+title)
                    precondition(viewport.crop.contains(location))
                    precondition(viewport.crop.midX + viewport.offset.width == area.width/2)
                    precondition(viewport.crop.midY + viewport.offset.height == area.height/2)
                }
            }
            print("PASS Battle markers: reduced window retains hand coordinates and title inset")
        }
        precondition(m.opponentHand.map(\.round) == [1,2])
        precondition(m.opponentHand.map { $0.fromMulligan == true } == [true,false])
        tag(21,"ZONE_POSITION","1")
        tag(20,"ZONE_POSITION","2")
        precondition(m.opponentHand.map(\.round) == [2,1])
        precondition(m.opponentHand.map { $0.fromMulligan == true } == [false,true])
        tag(20,"ZONE","PLAY")
        tag(1,"TURN","8")
        tag(20,"ZONE","HAND")
        tag(20,"ZONE_POSITION","2")
        precondition(m.opponentHand.map(\.round) == [2,4])
        precondition(m.opponentHand.map { $0.fromMulligan == true } == [false,false])
        precondition(m.opponentHandEntries.map(\.turn) == [1,3,8])
        precondition(m.opponentHandEntries.map { $0.fromMulligan == true } == [true,false,false])
        for (id,type) in [(30,"HERO"),(31,"MINION"),(32,"HERO_POWER")] {
            tag(id,"CONTROLLER","1")
            tag(id,"CARDTYPE",type)
            tag(id,"ZONE","PLAY")
        }
        tag(31,"ATK","3")
        precondition(m.attack(1) == 3)
        tag(30,"ATK","1")
        tag(32,"EXHAUSTED","1")
        precondition(m.attack(1) == 4 && m.attack(2) == 0)
        tag(30,"EXHAUSTED","1")
        precondition(m.attack(1) == 3)
        tag(30,"EXHAUSTED","0")
        tag(33,"CONTROLLER","1")
        tag(33,"CARDTYPE","WEAPON")
        tag(33,"ZONE","PLAY")
        tag(33,"ATK","3")
        tag(30,"ATK","4")
        precondition(m.attack(1) == 7)
        for status in ["FROZEN","CANT_ATTACK"] {
            tag(30,status,"1")
            precondition(m.attack(1) == 3)
            tag(30,status,"0")
        }
        tag(30,"ATK","0")
        tag(1,"TURN","9")
        precondition(m.attack(1) == 6)
        // Both players can have dormant minions. A 3/1 board and 3-attack
        // weapon stay at 7 while the 4-attack token sleeps.
        tag(34,"CONTROLLER","1"); tag(34,"CARDTYPE","MINION"); tag(34,"ZONE","PLAY"); tag(34,"ATK","1")
        send("FULL_ENTITY - Creating ID=35 CardID=EDR_840t")
        for pair in ["CONTROLLER value=1","CARDTYPE value=MINION","ATK value=4","DORMANT value=1","ZONE value=PLAY"] {
            send("tag="+pair)
        }
        precondition(m.attack(1) == 7 && m.cards(1,"PLAY").contains { $0.card == "EDR_840t" })
        tag(35,"DORMANT","0")
        tag(35,"DORMANT_AWAKENED_THIS_TURN","1")
        precondition(m.attack(1) == 11)
        tag(35,"DORMANT","1")
        tag(35,"CONTROLLER","2")
        precondition(m.attack(1) == 7 && m.attack(2) == 0)
        tag(35,"DORMANT","0")
        precondition(m.attack(2) == 4)
        tag(35,"DORMANT","1"); tag(35,"ZONE","HAND"); tag(35,"ZONE","PLAY")
        precondition(m.attack(2) == 4)
        tag(35,"ZONE","GRAVEYARD")
        print("PASS dormant board attack: 7 instead of 11, awakening, control change and replay")
        // Directly summoned opponent minion (no HAND visit) gets the summon turn recorded.
        tag(40,"CONTROLLER","2"); tag(40,"CARDTYPE","MINION"); tag(40,"ZONE","PLAY")
        precondition(m.cards(2,"PLAY").filter { $0.type == "MINION" }.contains { $0.entered == 9 })
        send("CREATE_GAME")
        precondition(m.opponentHandEntries.isEmpty && m.attack(1) == 0)
        // Prepare-created throwaway entities (FULL_ENTITY CardID=, no CARDTYPE) must not be counted
        // as phantom Unknown cards in Board/Other, while unknown hidden HAND cards stay counted.
        send("FULL_ENTITY - Creating ID=88 CardID=")
        send("tag=CONTROLLER value=2"); send("tag=ZONE value=PLAY")
        send("TAG_CHANGE Entity=88 tag=ZONE value=GRAVEYARD")
        precondition(m.cards(2,"PLAY").isEmpty && m.cards(2,"GRAVEYARD").isEmpty)
        send("FULL_ENTITY - Creating ID=89 CardID=")
        send("tag=CONTROLLER value=2"); send("tag=ZONE value=HAND")
        precondition(m.cards(2,"HAND").count == 1)
        for size in [CGSize(width:1512,height:866),CGSize(width:1920,height:1080),CGSize(width:1024,height:768)] {
            for n in 1...12 {
                var previous:CGFloat = 0
                for i in 0..<n {
                    let p = OpponentHandLayout.corner(index:i,count:n,size:size)
                    precondition(p.x > previous && p.x < size.width && p.y > 0 && p.y < size.height*0.08)
                    previous = p.x
                }
            }
        }
        let p = OpponentHandLayout.corner(index:0,count:5,size:CGSize(width:1512,height:866))
        precondition(p == CGPoint(x:593.5,y:30))
        let screen = CGRect(x:0,y:0,width:1512,height:982)
        let full = CGRect(x:0,y:0,width:1512,height:949)
        precondition(GameWindowLayout.fillsScreen(full,frame:screen,safeTop:32))
        precondition(GameWindowLayout.fillsScreen(screen,frame:screen,safeTop:0))
        precondition(!GameWindowLayout.fillsScreen(full,frame:screen,safeTop:0))
        precondition(!GameWindowLayout.fillsScreen(CGRect(x:0,y:49,width:1512,height:900),frame:screen,safeTop:32))
        let external = CGRect(x:-1920,y:150,width:1920,height:1080)
        precondition(GameWindowLayout.fillsScreen(external,frame:external,safeTop:0))
        precondition(!GameWindowLayout.fillsScreen(external.insetBy(dx:30,dy:0),frame:external,safeTop:0))
        for i in 0..<7 {
            let a = OpponentHandLayout.corner(index:i,count:7,size:full.size)
            let b = OpponentHandLayout.corner(index:i,count:7,size:CGSize(width:1512,height:866))
            precondition(abs(a.y/949 - b.y/866) < 0.00001)
        }
        print("PASS fullscreen hand markers on camera housing and external displays")
    }

    static func checkTimerProgress() {
        let seed = TrackerTimerSeed(turn:1,turnTime:"00:31",playerName:"P",opponentName:"O",
            playerTurnTime:"–",opponentTurnTime:"00:06",playerTotalTime:"00:25",opponentTotalTime:"00:06",playerWentFirst:false)
        precondition(seed.playerTurnProgress == nil)
        guard let p = seed.opponentTurnProgress else { preconditionFailure("no active timer progress") }
        precondition(abs(p - 6.0/75.0) < 0.0001)
        let atStart = TrackerTimerSeed(turn:1,turnTime:"00:00",playerName:"P",opponentName:"O",
            playerTurnTime:"00:00",opponentTurnTime:"–",playerTotalTime:"00:00",opponentTotalTime:"00:00",playerWentFirst:false)
        precondition(atStart.playerTurnProgress == 0)
        let atEnd = TrackerTimerSeed(turn:1,turnTime:"01:30",playerName:"P",opponentName:"O",
            playerTurnTime:"01:30",opponentTurnTime:"–",playerTotalTime:"01:30",opponentTotalTime:"00:00",playerWentFirst:false)
        precondition(atEnd.playerTurnProgress == 1)
        print("PASS: timer progress grows from 0 / 75s on active side only")
    }

    static func checkCounterAttribution() {
        // 莱恩国王 was hidden in my deck by the opponent: not in my deck list -> Opponent only.
        precondition(!LiveOverlay.playerCounterAllowsStartOfGame("TIME_875t", mechanics:["START_OF_GAME_KEYWORD"], deckCards:["TIME_020"]))
        // My own Start-of-Game card (布洛克斯加) is in my deck list -> stays in Player.
        precondition(LiveOverlay.playerCounterAllowsStartOfGame("TIME_020", mechanics:["START_OF_GAME_KEYWORD"], deckCards:["TIME_020"]))
        precondition(LiveOverlay.playerCounterAllowsStartOfGame("CATA_526", mechanics:["DEAL_DAMAGE"], deckCards:[]))
        let portals = ["第三道阿古斯传送门", "第一道阿古斯传送门", "最后一道阿古斯传送门", "第二道阿古斯传送门"]
            .map { TrackerCardSeed(name: $0, cost: 0, count: 1, marker: nil) }
            .sorted(by: trackerCardDisplayOrder).map(\.name)
        precondition(portals == ["第一道阿古斯传送门", "第二道阿古斯传送门", "第三道阿古斯传送门", "最后一道阿古斯传送门"],
                     "Argus portal chain must sort 1 → 2 → 3 → last, not by Unicode name order")
        print("PASS: opponent-inserted 莱恩国王 attributed to Opponent counters, own TIME_020 stays Player")
    }

    static func checkDeckCountAfterControlChange() {
        var m = LiveMatch()
        func send(_ s:String) { m.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - " + s) }
        send("CREATE_GAME")
        m.me = 1; m.format = "Standard"
        let deck = LiveDeck(name:"control test",code:"test",cards:["A":2],format:"Standard")
        for id in [10,11] {
            send("FULL_ENTITY - Creating ID=\(id) CardID=A")
            send("tag=CONTROLLER value=1"); send("tag=CARDTYPE value=MINION"); send("tag=ZONE value=DECK")
        }
        precondition(m.remaining(deck) == ["A":2])
        send("TAG_CHANGE Entity=10 tag=ZONE value=HAND")
        precondition(m.remaining(deck) == ["A":1])
        // 黑暗贿赂: the drawn card is given to the opponent -> CONTROLLER changes 1 -> 2.
        send("TAG_CHANGE Entity=[entityName=A id=10 zone=HAND zonePos=1 cardId=A player=1] tag=CONTROLLER value=2")
        precondition(m.remaining(deck) == ["A":1], "card handed to opponent must still be subtracted from our deck")
        // An opponent card with the same name must not be subtracted from our counts.
        send("FULL_ENTITY - Creating ID=99 CardID=A")
        send("tag=CONTROLLER value=2"); send("tag=CARDTYPE value=MINION"); send("tag=ZONE value=HAND")
        precondition(m.remaining(deck) == ["A":1])
        // A generated card shuffled into our deck (传送门) is not in deck.cards; it must not
        // make remaining() return nil (which used to blank the whole deck into Unknown).
        send("FULL_ENTITY - Creating ID=60 CardID=B")
        send("tag=CONTROLLER value=1"); send("tag=CARDTYPE value=SPELL"); send("tag=CREATOR value=39"); send("tag=ZONE value=DECK")
        precondition(m.remaining(deck) == ["A":1,"B":1], "generated card in deck must keep known deck list")
        print("PASS: deck counts survive 黑暗贿赂 control transfer and generated portal")

        send("CREATE_GAME")
        m.me = 2
        let original = LiveDeck(name:"transforms",code:"test",cards:["BE_204":2,"MEND_046":1],format:"Standard")
        send("FULL_ENTITY - Creating ID=41 CardID=")
        send("tag=CONTROLLER value=2"); send("tag=ZONE value=DECK")
        for (id,card,newCard) in [(27,"BE_204","CORE_TTN_866"),(29,"MEND_046","CORE_EX1_414"),(128,"BE_204","CORE_EX1_012")] {
            send("FULL_ENTITY - Creating ID=\(id) CardID=\(card)")
            send("tag=CONTROLLER value=2"); send("tag=CARDTYPE value=MINION")
            if id == 128 { send("tag=CREATOR value=29") }
            send("tag=ZONE value=DECK")
            send("TAG_CHANGE Entity=\(id) tag=ZONE value=HAND")
            send("TAG_CHANGE Entity=\(id) tag=ZONE value=PLAY")
            send("CHANGE_ENTITY - Updating Entity=\(id) CardID=\(newCard)")
            send("tag=CREATOR value=154")
            precondition(m.entities[id]?.generated == true && m.entities[id]?.card == newCard)
        }
        precondition(m.remaining(original) == ["BE_204":1])
        print("PASS: transformed originals remain deducted and generated copies stay separate")
    }

    static func checkDeckShuffles() {
        for mode in ["GT_RANKED","GT_ARENA","GT_UNDERGROUND_ARENA"] {
            var m = LiveMatch()
            func send(_ s:String) { m.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - " + s) }
            func make(_ id:Int,_ card:String,_ zone:String = "DECK",owner:Int = 1) {
                send("FULL_ENTITY - Creating ID=\(id) CardID=\(card)")
                send("tag=ZONE value=\(zone)")
                send("tag=CONTROLLER value=\(owner)")
            }
            func move(_ id:Int,_ zone:String) { send("TAG_CHANGE Entity=\(id) tag=ZONE value=\(zone)") }
            func trigger(_ source:Int) {
                send("BLOCK_START BlockType=TRIGGER Entity=\(source) TriggerKeyword=DEATHRATTLE")
            }
            func shuffle(_ owner:Int = 1) {
                send("SHUFFLE_DECK PlayerID=\(owner)")
                send("BLOCK_END")
            }
            send("CREATE_GAME")
            m.type = mode; m.me = 1
            let deck = LiveDeck(name:"return",code:"",cards:["VAC_958":2,"A":1],format:"Standard")
            func check(_ copies:Int,_ unknown:Int = 0) {
                let expected = copies == 0 ? ["A":1] : ["A":1,"VAC_958":copies]
                precondition(m.remaining(deck) == expected)
                precondition(m.cards(1,"DECK").count == copies + 1 + unknown)
            }
            make(10,"VAC_958"); make(11,""); make(12,"")
            send("TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_READY")
            move(10,"HAND"); move(10,"DECK"); check(2)
            move(10,"HAND"); check(1)
            var source = 10
            for round in 0..<4 {
                let id = 40 + round * 2
                move(source,"PLAY"); move(source,"GRAVEYARD")
                if round > 0 { send("BLOCK_START BlockType=PLAY Entity=\(source)") }
                trigger(source)
                make(id,""); make(id+1,"","SETASIDE"); move(id+1,"PLAY")
                move(source,"DECK"); move(source,"SETASIDE"); move(source,"GRAVEYARD")
                shuffle()
                if round > 0 { send("BLOCK_END") }
                check(2)
                precondition(m.entities[id]?.deckIdentity == "VAC_958" && m.entities[id+1]?.card == "")
                send("SHOW_ENTITY - Updating Entity=\(id) CardID=VAC_958")
                check(2)
                move(id,"HAND"); check(1)
                source = id
            }
            // An extra copy with or without CREATOR is never charged to
            // the second original still hidden in the library.
            make(60,"VAC_958"); check(2)
            make(61,"VAC_958"); send("tag=CREATOR value=10"); check(3)
            move(60,"HAND"); move(61,"HAND"); check(1)
            // An unrelated child, conflicting owner or multiple candidates
            // must remain unknown until actually shown.
            move(source,"GRAVEYARD")
            trigger(source)
            send("BLOCK_START BlockType=POWER Entity=10"); make(70,""); send("BLOCK_END")
            make(71,""); make(72,""); move(source,"DECK"); move(source,"GRAVEYARD"); shuffle()
            check(1,3)
            trigger(source); make(73,""); move(source,"DECK"); move(source,"GRAVEYARD"); shuffle(2)
            check(1,4)
            trigger(source); make(74,""); shuffle(); check(1,5)
            send("SHOW_ENTITY - Updating Entity=70 CardID=B")
            precondition(m.remaining(deck) == ["A":1,"VAC_958":1,"B":1])
            make(80,"TTN_482","GRAVEYARD",owner:2)
            trigger(80); make(81,"",owner:2)
            send("SHOW_ENTITY - Updating Entity=81 CardID=TTN_482")
            send("tag=REVEALED value=1")
            send("HIDE_ENTITY - Entity=81 tag=ZONE value=DECK")
            shuffle(2)
            precondition(LiveMatch.knownDeckCounts(in:m.cards(2,"DECK")) == ["TTN_482":1])
            move(81,"HAND")
            precondition(m.visible(2,"HAND").isEmpty && m.entities[81]?.knownReturn == false)
        }
        print("PASS deck shuffles: original, nested replacement, redraw, same-name copies, public reveals and ambiguous evidence in three modes")
    }

    static func checkArgusPortalCounter() {
        var m = LiveMatch(); m.me = 1
        func send(_ s: String) { m.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - " + s) }
        send("CREATE_GAME")
        // 开局：第一道阿古斯传送门已在牌库（phase 还是 waiting/mulligan），不算。
        send("FULL_ENTITY - Creating ID=14 CardID=")
        send("tag=ZONE value=DECK"); send("tag=CONTROLLER value=1")
        send("SHOW_ENTITY - Updating Entity=14 CardID=TIME_020t2")
        send("tag=CARDTYPE value=SPELL"); send("tag=ZONE value=DECK")
        precondition((m.argusPortalShuffles[1] ?? 0) == 0, "opening portal must not count")
        m.phase = .battle; m.turn = 2
        // A revealed opening portal (drawn by 塞纳留斯之斧) still must not count.
        send("SHOW_ENTITY - Updating Entity=14 CardID=TIME_020t2")
        send("tag=ZONE value=HAND")
        precondition((m.argusPortalShuffles[1] ?? 0) == 0, "opening portal shed by draw must not count")
        // Battle shuffle: unknown entity enters DECK, then SHOW reveals 第二道 → +1.
        send("FULL_ENTITY - Creating ID=162 CardID=")
        send("tag=ZONE value=DECK"); send("tag=CONTROLLER value=1"); send("tag=ENTITY_ID value=162")
        precondition((m.argusPortalShuffles[1] ?? 0) == 0, "unknown full entity must wait for the reveal")
        send("SHOW_ENTITY - Updating Entity=162 CardID=TIME_020t3")
        send("tag=CONTROLLER value=1"); send("tag=CARDTYPE value=SPELL"); send("tag=ZONE value=DECK")
        precondition((m.argusPortalShuffles[1] ?? 0) == 1, "battle-shuffled 第二道 portal must count 1")
        // Next portal via known card zone change → +1.
        send("FULL_ENTITY - Creating ID=163 CardID=TIME_020t4")
        send("tag=CONTROLLER value=1"); send("tag=CARDTYPE value=SPELL"); send("tag=ZONE value=DECK")
        precondition((m.argusPortalShuffles[1] ?? 0) == 2, "battle-shuffled 第三道 portal must count 2")
        let overlay = LiveOverlay()
        m.me = 1
        m.type = "GT_RANKED"
        overlay.state.scene = "GAMEPLAY"
        for (index,token) in ["TIME_020t2t","TIME_020t3t","TIME_020t4t","TIME_020t5t"].enumerated() {
            send("FULL_ENTITY - Creating ID=\(200+index) CardID="+token)
            send("tag=CONTROLLER value=2"); send("tag=CARDTYPE value=MINION"); send("tag=ZONE value=PLAY")
            overlay.state.match = m
            precondition(overlay.counterItems(1).first { $0.id == "argus-portal" }?.value == "2")
            precondition(!overlay.counterItems(2).contains { $0.id == "argus-portal" })
        }
        send("FULL_ENTITY - Creating ID=210 CardID=TIME_020t2")
        send("tag=CONTROLLER value=2"); send("tag=CARDTYPE value=SPELL"); send("tag=ZONE value=PLAY")
        overlay.state.match = m
        precondition(overlay.counterItems(2).first { $0.id == "argus-portal" }?.value == "0")
        print("PASS Argus: opponent summons do not start a counter, an opponent's actual portal does")
        // No assigned deck. The game shows the new portal, conceals its
        // position, then reveals the same entity again when drawn.
        var shuffled = LiveMatch()
        func event(_ text:String) { shuffled.consume("D 12:00:01.0000000 GameState.DebugPrintPower() - "+text) }
        event("CREATE_GAME")
        shuffled.me = 2
        shuffled.type = "GT_RANKED"
        shuffled.format = "Wild"
        for id in 10...12 {
            event("FULL_ENTITY - Creating ID=\(id) CardID=")
            event("tag=ZONE value=DECK"); event("tag=CONTROLLER value=2")
        }
        shuffled.phase = .battle
        let right = LiveWidget(model:overlay,slot:0)
        for (index,card) in ["TIME_020t3","TIME_020t4","TIME_020t5"].enumerated() {
            let id = 100+index
            event("FULL_ENTITY - Creating ID=\(id) CardID=")
            event("tag=ZONE value=DECK"); event("tag=CONTROLLER value=2")
            event("SHOW_ENTITY - Updating Entity=\(id) CardID="+card)
            event("tag=CARDTYPE value=SPELL"); event("tag=ZONE value=DECK")
            event("tag=CREATOR value=88"); event("tag=REVEALED value=1")
            event("HIDE_ENTITY - Entity=\(id) tag=ZONE value=DECK")
            event("TAG_CHANGE Entity=\(id) tag=REVEALED value=0")
            event("SHUFFLE_DECK PlayerID=2")
            overlay.state.match = shuffled
            let deck = right.trackerZones(grouped:true,showUnknown:true).first { $0.id == "Deck" }
            precondition(overlay.selected == nil && deck?.total == 4)
            precondition(deck?.cards.first { $0.cardID == card }?.count == 1)
            precondition(deck?.cards.first { $0.cardID == nil }?.count == 3)
            event("SHOW_ENTITY - Updating Entity=\(id) CardID="+card)
            event("tag=ZONE value=HAND")
            overlay.state.match = shuffled
            let zones = right.trackerZones(grouped:true,showUnknown:true)
            precondition(zones.first { $0.id == "Deck" }?.cards.contains { $0.cardID == card } == false)
            precondition(zones.first { $0.id == "Hand" }?.cards.first { $0.cardID == card }?.count == 1)
            precondition(shuffled.argusPortalShuffles[2] == index+1)
        }
        print("PASS Argus: second through final portals stay known after a shuffle without a deck code, then leave on draw")
        // Location round badge: LOCATION entering PLAY records entered turn.
        send("FULL_ENTITY - Creating ID=41 CardID=FIR_907")
        send("tag=CONTROLLER value=2"); send("tag=CARDTYPE value=LOCATION"); send("tag=ZONE value=PLAY")
        precondition(m.entities[41]?.entered == 2, "LOCATION entering PLAY must record its turn for the round badge")
        print("PASS: Argus portal counter (opening excluded, battle shuffles +1) + LOCATION turn badge")
    }

    static func checkReplayCardNames() {
        precondition(ReplayCardNames.fallback["JAIL_EVENT_101hp"] == "坍缩之星")
        precondition(ReplayCardNames.fallback["HERO_10cbp"] == "恶魔之爪")
        precondition(ReplayCardNames.fallback.count == 17)
        print("PASS: replay fallback names resolve hero powers such as JAIL_EVENT_101hp → 坍缩之星")
    }

    static func checkHiddenKingLlaneInDeck() {
        var m = LiveMatch()
        func send(_ s: String) { m.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - " + s) }
        send("CREATE_GAME")
        m.me = 1; m.format = "Standard"
        let deck = LiveDeck(name: "llane test", code: "test", cards: ["A": 2], format: "Standard")
        for id in [10, 11] {
            send("FULL_ENTITY - Creating ID=\(id) CardID=A")
            send("tag=CONTROLLER value=1"); send("tag=CARDTYPE value=MINION"); send("tag=ZONE value=DECK")
        }
        // Keep one truly unknown hidden deck card so remaining() must use its fallback path.
        send("FULL_ENTITY - Creating ID=77 CardID=")
        send("tag=CONTROLLER value=1"); send("tag=ZONE value=DECK")
        // The opponent's known TIME_875t starts a trigger that creates an empty-CardID card in our deck.
        send("FULL_ENTITY - Creating ID=59 CardID=TIME_875t")
        send("tag=CONTROLLER value=2"); send("tag=CARDTYPE value=MINION"); send("tag=ZONE value=DECK")
        send("BLOCK_START BlockType=TRIGGER Entity=[entityName=莱恩国王 id=59 zone=DECK zonePos=0 cardId=TIME_875t player=2] EffectIndex=0")
        send("FULL_ENTITY - Creating ID=74 CardID=")
        send("tag=ZONE value=DECK"); send("tag=CONTROLLER value=1"); send("tag=ENTITY_ID value=74")
        send("SHUFFLE_DECK PlayerID=1"); send("BLOCK_END")
        let rem = m.remaining(deck)
        precondition(rem == ["A": 2, "TIME_875t": 1], "hidden 莱恩国王 copy must merge into known deck instead of Unknown")
        // The opponent deck can also gain a known TIME_875t via our own trigger. Known cards
        // must be exposed for their deck column; genuinely hidden cards stay Unknown.
        send("FULL_ENTITY - Creating ID=78 CardID=")
        send("tag=CONTROLLER value=2"); send("tag=ZONE value=DECK")
        precondition(LiveMatch.knownDeckCounts(in:m.cards(2,"DECK")) == ["TIME_875t": 1], "opponent deck must show its known 莱恩国王")
        print("PASS: hidden 莱恩国王 shuffled into my deck is attributed from the trigger source")
    }

    static func checkLadderInference() {
        func r(_ rank:String,_ stars:Int?) -> LadderReading { .init(format:"Standard",rank:rank,stars:stars) }
        func p(_ rank:String,_ stars:Int?,_ won:Bool,_ streak:Int=0) -> LadderReading? {
            LadderInferenceEngine.predict(after:r(rank,stars),won:won,winStreakBefore:streak)?.reading
        }
        // Star progression and promotion/demotion boundaries.
        precondition(p("Diamond 5",1,true) == r("Diamond 5",2))
        precondition(p("Diamond 5",2,true) == r("Diamond 4",0))
        precondition(p("Diamond 4",0,false) == r("Diamond 5",2))
        precondition(p("Diamond 6",0,false) == r("Diamond 7",2))
        precondition(p("Diamond 5",0,false) == r("Diamond 5",0)) // rank floor
        precondition(p("Bronze 10",0,false) == r("Bronze 10",0))
        precondition(p("Diamond 1",2,true) == r("Diamond 1",3))
        precondition(p("Diamond 1",3,true) == r("Legend",nil))
        precondition(p("Legend",nil,true)?.rank == "Legend")
        precondition(p("Legend",nil,true)?.stars == nil)
        // Win-streak bonus applies below Diamond 5 only.
        precondition(p("Diamond 6",3,true,2) == r("Diamond 5",2))
        precondition(p("Diamond 5",2,true,2) == r("Diamond 4",0))
        precondition(p("Diamond 4",0,true,2) == r("Diamond 4",1))
        precondition(LadderInferenceEngine.equivalent(r("Diamond 5",3), r("Diamond 4",0)))
        // Annotation: a missing after becomes an inference; a next observed before verifies it.
        let deck: [String:Any] = ["id":"live-test","deckName":"Test","archetype":"","heroClass":"Mage","format":"Standard","rank":"Diamond 5","totalGames":0,"totalWins":0,"daysAgo":0,"usedLabel":"","cards":[],"replays":[],"stars":2]
        func game(_ id:String,_ t:Double,_ won:Bool,_ rank:String,_ stars:Int?,_ after:LadderReading?) -> LocalGame {
            var d = deck; d["rank"] = rank; d["stars"] = stars ?? NSNull()
            var o: [String:Any] = ["id":id,"deck":d,"type":"GT_RANKED","opponent":"Mage","me":1,"turns":5,"first":true,"won":won,"started":t,"opening":[:],"kept":[:],"events":[],"counters":[:],"elapsed":[:],"duration":10]
            if let after { o["after"] = ["format":after.format,"rank":after.rank as Any,"stars":after.stars as Any] }
            return try! JSONDecoder().decode(LocalGame.self, from:JSONSerialization.data(withJSONObject:o))
        }
        var games:[LocalGame] = [game("g1",0,false,"Diamond 5",2,nil), game("g2",10,true,"Unknown",nil,r("Diamond 5",2)), game("g3",20,true,"Unknown",nil,nil)]
        LadderInferenceEngine.annotate(&games)
        precondition(games[0].ladderInference?.reading == r("Diamond 5",1))
        precondition(games[0].isAfterInferred && games[0].currentStars == 1)
        precondition(games[1].inferredBefore == r("Diamond 5",1))
        precondition(games[1].ladderInference?.reading == r("Diamond 5",2))
        precondition(games[1].ladderInference?.matchedObservation == true)
        // The 2-game chain verified that the first game's D5 1★ inference agrees with the second OCR after.
        precondition(games[1].after == r("Diamond 5",2))
        precondition(games[1].progression == "Diamond 5 · 1★ → Diamond 5 · 2★")
        // With after observed, a conflicting prediction is recorded but never overrides OCR.
        var conflict:[LocalGame] = [game("c1",0,true,"Diamond 5",2,r("Diamond 5",2))]
        LadderInferenceEngine.annotate(&conflict)
        precondition(conflict[0].rank == "Diamond 5" && conflict[0].currentStars == 2)
        precondition(conflict[0].ladderInference?.matchedObservation == false)
        print("PASS: ladder inference (stars, floors, win streak, Legend, OCR verification)")
    }

    static func checkIdleOverlayWork() {
        var schedule = LobbyScanSchedule()
        let start = Date(timeIntervalSince1970:1000)
        let size = CGSize(width:1512,height:895)
        func due(_ t:Double, _ window:CGSize?, busy:Bool = false, settling:Bool = false, confirming:Bool = false) -> Bool {
            schedule.due(size:window,at:start.addingTimeInterval(t),busy:busy,settling:settling,confirming:confirming)
        }
        precondition(!due(0,nil) && due(0.4,size) && !due(0.8,size) && due(1.2,size))
        precondition(!due(4,size) && due(7.3,size))
        let old = schedule.generation
        schedule.clicked()
        precondition(schedule.generation != old && !due(7.4,size) && !due(7.7,size,busy:true))
        precondition(due(8,size) && due(8.8,size) && !due(10,size))
        precondition(due(10,size,settling:true) && due(11,size,confirming:true))
        let current = schedule.generation
        precondition(!due(11.1,nil,busy:true) && current != schedule.generation)
        let resized = CGSize(width:1920,height:1080)
        precondition(due(11.2,size) && due(11.3,resized))
        let idle = (0..<150).filter { due(15+Double($0)*0.4,resized) }
        precondition((9...10).contains(idle.count))
        let model = LiveOverlay()
        var invalidations = 0, dismissals = 0
        let changes = model.objectWillChange.sink { invalidations += 1 }
        let details = model.dismissDetails.sink { dismissals += 1 }
        for _ in 0..<100 { model.dismissDetails.send() }
        withExtendedLifetime((changes,details)) {
            precondition(invalidations == 0 && dismissals == 100)
        }
        print("PASS lobby backoff, click, resize, focus, settlement and 100 dismissals without global redraw")
    }

    // Exercise the real incremental reader. In particular, a network-only
    // change must publish a snapshot even if Power and LoadingScreen stop.
    static func checkTrackerFeed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent("Hearthstone_2026_11_10_23_00_00")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        func append(_ file:String, _ time:String, _ body:String) throws {
            let url = dir.appendingPathComponent(file+".log")
            let data = Data("D \(time).0000000 \(body)\n".utf8)
            if !FileManager.default.fileExists(atPath:url.path) { try data.write(to:url); return }
            let handle = try FileHandle(forWritingTo:url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf:data)
        }
        func start(_ stamp:String, _ type:String) throws {
            try append("Power",stamp,"GameState.DebugPrintPower() - CREATE_GAME")
            try append("Power",stamp,"GameState.DebugPrintGame() - GameType="+type)
            try append("Power",stamp,"GameState.DebugPrintPower() - TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_READY")
        }
        let feed = LiveFeed()
        try append("LoadingScreen","23:59:31","LoadingScreen.OnSceneLoaded() - prevMode=TOURNAMENT currMode=GAMEPLAY")
        try start("23:59:30","GT_RANKED")
        let first = await feed.poll(root:root)
        precondition(first?.phase == "Battle")
        try append("GameNetLogger","23:59:57","Network.DisconnectFromGameServer()")
        let retired = await feed.poll(root:root)
        guard retired?.phase == "", retired?.match.serial == 1 else {
            print("FAIL: disconnect alone left the previous battle on screen")
            throw CocoaError(.fileReadCorruptFile)
        }
        try append("LoadingScreen","23:59:59","LoadingScreen.OnSceneLoaded() - prevMode=GAMEPLAY currMode=HUB")
        let menu = await feed.poll(root:root)
        precondition(menu?.phase == "" && menu?.queuedDeck == nil)
        try append("GameNetLogger","00:00:10","GameMgr.OnGameSetup()")
        try append("LoadingScreen","00:00:13","LoadingScreen.OnSceneLoaded() - prevMode=DRAFT currMode=GAMEPLAY")
        let waiting = await feed.poll(root:root)
        precondition(waiting?.phase == "")
        try start("00:00:12","GT_ARENA")
        let arena = await feed.poll(root:root)
        precondition(arena?.phase == "Battle" && arena?.match.serial == 2)
        try append("GameNetLogger","00:00:15","GameMgr.OnGameSetup()")
        let next = await feed.poll(root:root)
        precondition(next?.phase == "" && next?.isArenaRecapPhase == false)
        try start("00:00:17","GT_UNDERGROUND_ARENA")
        let resumed = await feed.poll(root:root)
        precondition(resumed?.phase == "Battle" && resumed?.match.serial == 3)
        let replay = await LiveFeed().poll(root:root)
        precondition(replay?.phase == resumed?.phase && replay?.gameKey == resumed?.gameKey)
        // An older network batch arriving after CREATE_GAME must not
        // invalidate the new window. A subsequent disconnect must.
        try append("GameNetLogger","00:00:14","Network.OnGameServerDisconnectEvent()")
        let late = await feed.poll(root:root)
        precondition(late?.phase == "Battle")
        try append("GameNetLogger","00:01:00","Network.OnGameServerDisconnectEvent()")
        let disconnected = await feed.poll(root:root)
        precondition(disconnected?.phase == "")
        try append("Power","00:01:01","GameState.DebugPrintPower() - TAG_CHANGE Entity=GameEntity tag=STATE value=COMPLETE")
        let result = await feed.poll(root:root)
        precondition(result?.match.phase == .ended && result?.phase == "")
        print("PASS tracker feed: missing scene and result, menu, late Power, midnight, reconnect and cold replay")
    }

    private static func checkTrackerNames() {
        var m = LiveMatch()
        func line(_ text:String) { m.consume("D 12:00:02.0000000 "+text) }
        let start = "GameState.DebugPrintPower() - CREATE_GAME"
        let game = "GameState.DebugPrintGame() - "
        let task = "PowerTaskList.DebugPrintPower() -     TAG_CHANGE Entity="
        line(start)
        line(game+"GameType=GT_RANKED")
        line(game+"FormatType=FT_WILD")
        line(game+"PlayerID=1, PlayerName=UNKNOWN HUMAN PLAYER")
        line(game+"PlayerID=2, PlayerName=测试玩家#1111")
        line("GameState.DebugPrintPower() - TAG_CHANGE Entity=GameEntity tag=STEP value=BEGIN_MULLIGAN")
        line(task+"测试玩家#1111 tag=PLAYSTATE value=PLAYING")
        precondition(m.me == 2 && m.trackerName(2,streamer:false) == "测试玩家#1111")
        precondition(m.trackerName(1,streamer:false) == nil)
        line(task+"测试玩家#2222 tag=CURRENT_PLAYER value=1")
        line(task+"测试玩家#2222 tag=PLAYSTATE value=LOST")
        precondition(m.trackerName(1,streamer:false) == "测试玩家#2222" && m.phase == .mulligan)
        precondition(m.outcome == nil && m.events.isEmpty && m.serial == 1)
        precondition(m.trackerName(1,streamer:true) == nil && m.trackerName(2,streamer:true) == nil)
        var log = LiveDeckLog()
        let code = Data([0,1,2,1,7,1,9,0,1,8,29,0]).base64EncodedString()
        for body in ["Finding Game With Deck:","### Test","# Deck ID: 1",code] {
            log.consume("D 12:00:01.0000000 "+body)
        }
        let deck = log.queued(for:m)
        precondition(deck?.code == code && deck?.format == "Wild" && log.selected?.format == "Standard")
        m.format = "Twist"
        precondition(log.queued(for:m) == nil)
        m.format = "Wild"
        log.consume("D 12:00:01.5000000 Finding Game With Deck:")
        precondition(log.queued(for:m) == nil)
        line(start)
        precondition(m.trackerName(1,streamer:false) == nil && m.trackerName(2,streamer:false) == nil)
        line(game+"PlayerID=2, PlayerName=UNKNOWN HUMAN PLAYER")
        line(task+"新对手#3333 tag=CURRENT_PLAYER value=1")
        precondition(m.trackerName(2,streamer:false) == nil)
        line(game+"PlayerID=1, PlayerName=本机#4444")
        precondition(m.trackerName(2,streamer:false) == "新对手#3333")
        line(game+"PlayerID=2, PlayerName=正式名称#5555")
        precondition(m.trackerName(2,streamer:false) == "正式名称#5555")
        print("PASS Wild: early BattleTags for both seats, privacy, new games and explicit Standard queue")
    }

    private static func checkTrackerBoundaries() {
        var state = LiveSnapshot(scene:"GAMEPLAY",session:"/fixture/Hearthstone_2026_11_10_23_00_00")
        state.match.sessionDate = LiveFeed.date(URL(fileURLWithPath:state.session))
        func queue(_ stamp:String, _ lines:[String]) {
            for line in lines { state.decks.consume("I "+stamp+".0000000 "+line) }
        }
        func game(_ stamp:String,_ mode:String) {
            state.match.consume("D "+stamp+".0000000 GameState.DebugPrintPower() - CREATE_GAME")
            state.match.type = mode
            state.match.phase = .mulligan
            state.match.me = 1
        }
        let code = Data([0,1,1,1,7,1,9,0,1,8,29,0]).base64EncodedString()
        let finding = "Finding Game With Deck:"
        queue("23:57:00",[finding,"### First","# Deck ID: 12",code])
        game("23:57:12","GT_RANKED")
        precondition(state.queuedDeck?.name == "First")
        state.match.phase = .ended
        state.consumeScene("D 23:59:57.0000000 LoadingScreen.OnScenePreUnload() - prevMode=GAMEPLAY nextMode=TOURNAMENT")
        precondition(state.phase.isEmpty && state.queuedDeck == nil)
        state.consumeScene("D 23:59:58.0000000 LoadingScreen.OnSceneLoaded() - prevMode=GAMEPLAY currMode=TOURNAMENT")
        precondition(state.queuedDeck == nil)
        queue("23:59:59",[finding,"### Cancelled",code])
        queue("00:00:01",[finding,"### New"])
        state.consumeScene("D 00:00:03.0000000 LoadingScreen.OnSceneLoaded() - prevMode=TOURNAMENT currMode=GAMEPLAY")
        precondition(state.phase.isEmpty && state.queuedDeck == nil)
        game("00:00:04","GT_CASUAL")
        precondition(!state.phase.isEmpty && state.queuedDeck == nil)
        queue("00:00:05",[code])
        precondition(state.queuedDeck?.name == "New")
        state.consumeScene("D 00:01:00.0000000 LoadingScreen.OnSceneUnloaded() - prevMode=GAMEPLAY nextMode=GAMEPLAY")
        precondition(state.phase.isEmpty)
        game("00:01:01","GT_CASUAL")
        state.consumeScene("D 00:01:02.0000000 LoadingScreen.OnSceneLoaded() - prevMode=GAMEPLAY currMode=GAMEPLAY")
        precondition(!state.phase.isEmpty && state.queuedDeck == nil)
        var stale = DraftRun(id:"old",season:"")
        stale.cards = Array(repeating:"STALE",count:30)
        let launch = ["Starting Arena Game With Deck:","### ","# Deck ID: 42"]
        for (i,mode) in ["GT_ARENA","GT_UNDERGROUND_ARENA","GT_DRAFT"].enumerated() {
            queue("00:0"+String(i+2)+":00",launch)
            game("00:0"+String(i+2)+":05",mode)
            precondition(state.arenaRun(stale) == nil && state.queuedDeck == nil)
            queue("00:0"+String(i+2)+":06",[code])
            let current = state.arenaRun(stale)
            precondition(current?.id == "42" && current?.cards.count == 30 && current?.counts["STALE"] == nil)
            state.consumeScene("D 00:0"+String(i+2)+":30.0000000 LoadingScreen.OnSceneLoaded() - prevMode=GAMEPLAY currMode=DRAFT")
            precondition(state.arenaRun(stale) == nil)
            state.consumeScene("D 00:0"+String(i+2)+":40.0000000 LoadingScreen.OnSceneLoaded() - prevMode=DRAFT currMode=GAMEPLAY")
            precondition(!state.isArenaRecapPhase && state.phase.isEmpty)
        }
        print("PASS tracker isolation: midnight, cancelled queue, late code, reconnect, Arena and Underground")
    }

    @inline(never) private static func checkTrackerWithoutNetwork(_ header:String, mode:String) {
        var state = LiveSnapshot(scene:"GAMEPLAY")
        let power = " GameState.DebugPrintPower() - "
        state.match.consume("D 13:00:00.0000000"+power+"CREATE_GAME")
        state.match.type = "GT_RANKED"
        state.match.consume("D 13:00:02.0000000"+power+"TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_READY")
        state.consumeDeck("I 13:02:00.0000000 "+header)
        precondition(state.phase.isEmpty && state.queuedDeck == nil)
        state.match.consume("D 13:02:03.0000000"+power+"CREATE_GAME")
        state.match.type = mode
        state.match.consume("D 13:02:03.0000000 GameState.DebugPrintGame() - PlayerID=2, PlayerName=UNKNOWN HUMAN PLAYER")
        state.match.consume("D 13:02:03.0000000 GameState.DebugPrintGame() - PlayerID=1, PlayerName=Local")
        state.match.consume("D 13:02:04.0000000"+power+"TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_READY")
        precondition(state.phase == "Battle")
        state.match.consume("D 13:04:58.0000000"+power+"TAG_CHANGE Entity=Local tag=PLAYSTATE value=LOST")
        precondition(state.phase.isEmpty)
        state.match.consume("D 13:04:59.0000000"+power+"TAG_CHANGE Entity=GameEntity tag=STATE value=COMPLETE")
        precondition(state.phase == "Result")
        state.consumeScene("D 13:05:00.0000000 LoadingScreen.OnSceneLoaded() - currMode=HUB")
        state.consumeScene("D 13:05:06.0000000 LoadingScreen.OnSceneLoaded() - currMode=GAMEPLAY")
        precondition(state.phase.isEmpty)
        print("PASS tracker retirement without network logs:",mode,"requeue, terminal player, result, partial scene transitions")
    }

    static func run(_ path:String?) throws {
        checkTrackerNames()
        checkTrackerBoundaries()
        checkTrackerWithoutNetwork("Finding Game With Deck:",mode:"GT_RANKED")
        checkTrackerWithoutNetwork("Starting Arena Game With Deck:",mode:"GT_ARENA")
        checkIdleOverlayWork()
        checkBattleWidgets()
        checkOpponentZones()
        checkSecretHelper()
        checkTimerProgress()
        checkCounterAttribution()
        checkDeckCountAfterControlChange()
        checkDeckShuffles()
        checkHiddenKingLlaneInDeck()
        checkArgusPortalCounter()
        checkReplayCardNames()
        checkLadderInference()
        let index = ZhCardIndex.shared
        precondition(index.ids.count > 30000 && index.related.count > 2000)
        precondition(index.ids["122770"] == "CATA_526" && index.cards["CATA_526"]?.cost == 2)
        precondition(index.ids["95004"] == "REV_COIN2" && index.cards["REV_COIN2"]?.name == "幸运币")
        precondition(index.ids["120083"] == "TIME_020t2" && index.related["TIME_020"]?.contains("TIME_020t2") == true)
        precondition(index.cards["TIME_020t2"]?.reference(nil).name == "第一道阿古斯传送门")
        precondition(index.related.values.joined().allSatisfy { index.cards[$0] != nil })
        print("PASS zhCN full card index, token preview and relationship targets")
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
        precondition(match.observations.contains("spell_cast_no_trigger"))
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
            precondition(sample.phase.isEmpty == (type == "GT_BATTLEGROUNDS"))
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
        precondition(db.liveMatchup(deckID:d.id,opponent:"Warrior",mode:"Wild")?.wins == 1)
        precondition(db.liveMatchup(deckID:d.id,opponent:"Warrior",mode:"Standard")?.games == 0)
        precondition(db.liveMatchup(deckID:d.id,opponent:"Mage",mode:"Wild")?.games == 0)
        precondition(db.liveMatchup(deckID:d.id,opponent:"WARRIOR",mode:"Wild")?.winRate == 100)
        precondition(TrackerSideSeed.opponentLabel("DEATHKNIGHT") == "vs 死亡骑士")
        precondition(TrackerSideSeed.opponentLabel("Demon Hunter") == "vs 恶魔猎手")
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
            var quests = 0, openingCoins = 0, ritualCopies = 0
            for line in try String(contentsOf:dir.appendingPathComponent("Power.log"),encoding:.utf8).components(separatedBy:.newlines) {
                let old = replay.match.phase
                replay.match.consume(line)
                if line.contains("tag=QUEST_PROGRESS value=") { quests += 1 }
                let m = replay.match
                if old != m.phase && m.phase == .battle {
                    openingCoins += m.opponentHand.filter { $0.isCoin == true }.count
                    if m.constructed || m.isArena {
                        print("Opponent opening badges",m.opponentHand.map { String(describing:$0.badge) }.joined(separator:","))
                    }
                }
                if line.contains("tag=QUEST_PROGRESS value=") {
                    ritualCopies = max(ritualCopies,m.entities.values.filter { $0.card == "BE_726" && $0.zone == "SECRET" }.count)
                }
                if old != m.phase, m.constructed, let me = m.me {
                    stages.append(m.phase)
                    let deck = replay.queuedDeck.flatMap { m.remaining($0) }
                    print(m.phase.rawValue,m.format,"opening",m.opening.count,"decisions",m.decisions.count,"turn",m.turn,"hand",m.cards(me,"HAND").count,"deck",m.cards(me,"DECK").count,"resolved",deck?.values.reduce(0,+) ?? -1)
                    precondition(m.visible(3-me,"HAND").isEmpty && m.visible(3-me,"SECRET").isEmpty)
                    if let deck { precondition(deck.values.reduce(0,+)==m.cards(me,"DECK").count) }
                }
            }
            precondition(stages.contains(.mulligan) && stages.contains(.battle) && stages.contains(.ended))
            print("PASS: phase transitions, quest log lines",quests,"opening coins",openingCoins,"concurrent rituals",ritualCopies)
        }
        _ = NSApplication.shared
        let preview = LiveCardPreview(frame:.zero)
        let panel = NSPanel(contentRect:CGRect(x:-1600,y:-1600,width:272,height:408),styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        panel.contentView = preview
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        for i in 0..<150 {
            let tokens = Array(["one","two"].prefix(i%3))
            let size = LiveCardPreview.size(related:tokens.count)
            panel.setContentSize(size)
            preview.update(primary:String(i),tokens:tokens,load:false)
            for image in preview.subviews.compactMap({ $0 as? NSImageView }) where !image.isHidden {
                image.image = NSImage(size:NSSize(width:512,height:776))
            }
            panel.layoutIfNeeded()
            RunLoop.current.run(until:Date().addingTimeInterval(0.003))
            precondition(panel.frame.size == size && preview.subviews.filter({ !$0.isHidden }).count == tokens.count+1)
        }
        print("PASS: 150 hover panel changes and artwork updates with fixed geometry")
        precondition(LiveOverlay().checkWindows(ReferenceLibraryBackend()))
        precondition(LiveOverlay().checkArenaMulligan(ReferenceLibraryBackend()))
        print("PASS: arena mulligan left panel content height (22N+51) / right full height")
        var ended = LiveSnapshot()
        ended.scene = "GAMEPLAY"; ended.match.type = "GT_RANKED"; ended.match.phase = .ended
        precondition(ended.phase == "Result", "ended matches must retain a result phase for settlement")
        precondition(LadderReading(format:"Standard",rank:"Diamond 5",stars:1).localized == "标准 · 钻石 5 · 1★")
        print("PASS: nonactivating panel lifecycle and mouse passthrough")
    }
}

extension LiveChecks {
    static func checkSecretHelper() {
        let library = ReferenceLibraryBackend()
        let url = FSResources.roots.map { $0.appendingPathComponent("ReferenceLibrary/reference_library.json") }
            .first { FileManager.default.fileExists(atPath:$0.path) }!
        let data = try! JSONDecoder().decode(RefLibrary.self,from:Data(contentsOf:url))
        library.applyUpdatedLibrary(data)
        let catalog = Dictionary(data.cards.map { ($0.id,$0) },uniquingKeysWith:{ a,_ in a })
        var match = LiveMatch()
        func send(_ body:String) { match.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - "+body) }
        func list() -> [SecretCandidate] {
            guard let context = SecretContext(match:match,catalog:catalog) else { return [] }
            return SecretHelperEngine.candidates(context,library:library)
        }
        func possible(_ id:String) -> Bool { list().contains { $0.id == id && $0.isPossible } }
        send("CREATE_GAME")
        match.me = 1
        match.phase = .battle
        match.type = "GT_RANKED"
        match.format = "Standard"
        match.entities[20] = LiveEntity(owner:2,zone:"PLAY",type:"HERO",heroClass:"MAGE")
        match.entities[21] = LiveEntity(owner:2,zone:"SECRET",card:"PRIVATE",concealed:true)
        let original = list()
        precondition(original.count == 6 && original.allSatisfy { $0.isPossible && $0.playerClass == "mage" })
        precondition(Set(original.map(\.name)) == ["法术反制","寒冰护体","爆炸符文","无穷烈焰","绿洲盟军","秘法误导"])
        match.entities[21]?.card = "CORE_EX1_287"
        precondition(list().map(\.id) == original.map(\.id))
        match.played[1] = ["CS2_024","CS2_024"]
        match.played[2] = ["CS2_029"]
        precondition(list().prefix(2).allSatisfy { $0.school == "火焰" && $0.schoolCount == 1 })
        precondition(list().filter(\.isPossible).count == 6 && possible("CORE_EX1_289"))
        match.format = "Unknown"
        precondition(list().isEmpty)
        match.format = "Wild"
        precondition(list().count == 23 && possible("EX1_295"))
        match.entities[20]?.heroClass = "PALADIN"
        precondition(list().count == 15 && !possible("CORE_EX1_287"))
        match.entities[20]?.heroClass = "MAGE"
        for type in ["GT_ARENA","GT_DRAFT","GT_UNDERGROUND_ARENA"] {
            match.type = type
            precondition(list().count == 7 && possible("DEEP_000") && !possible("JAIL_315") && !possible("EX1_295"))
        }
        match.type = "GT_RANKED"
        match.format = "Standard"
        match.played = [:]
        match.entities[20]?.heroClass = "HUNTER"
        precondition(list().count == 5 && !possible("AV_113t1"))
        match.entities[22] = LiveEntity(owner:2,zone:"PLAY",card:"AV_113",type:"HERO")
        match.entities[21]?.creator = 22
        match.entities[21]?.generated = true
        precondition(list().count == 2 && possible("AV_113t1"))
        match.entities[22] = LiveEntity(owner:2,zone:"PLAY",card:"JAIL_321",type:"MINION")
        precondition(list().count == 6 && possible("CORE_EX1_287") && !possible("CORE_EX1_610"))
        match.entities[22]?.concealed = true
        precondition(possible("CORE_EX1_287") && possible("CORE_EX1_610"))
        match.entities[21] = LiveEntity(owner:2,zone:"SECRET")
        match.entities[20]?.heroClass = "MAGE"
        match.entities[30] = LiveEntity(owner:1,zone:"HAND",card:"CS2_029",type:"SPELL")
        send("BLOCK_START BlockType=PLAY Entity=30 Target=20")
        send("TAG_CHANGE Entity=30 tag=ZONE value=GRAVEYARD")
        send("BLOCK_END")
        precondition(list().filter(\.isPossible).count == 5 && list().last?.name == "法术反制" && !possible("CORE_EX1_287"))
        precondition(list().last?.hint.contains("施放法术") == true)
        match.entities[31] = LiveEntity(owner:1,zone:"HAND",type:"SPELL")
        send("TAG_CHANGE Entity=31 tag=ZONE value=SECRET")
        precondition(!possible("CORE_EX1_287"))
        match.entities[32] = LiveEntity(owner:2,zone:"HAND")
        send("TAG_CHANGE Entity=32 tag=ZONE value=SECRET")
        precondition(match.secretIDs().count == 2 && possible("CORE_EX1_287"))
        match.entities[33] = LiveEntity(owner:2,zone:"SECRET",type:"SPELL")
        send("TAG_CHANGE Entity=33 tag=OBJECTIVE value=1")
        precondition(match.secretIDs() == [21,32])
        send("TAG_CHANGE Entity=32 tag=ZONE value=GRAVEYARD")
        precondition(!possible("CORE_EX1_287"))
        match.entities[40] = LiveEntity(owner:1,zone:"PLAY",type:"HERO")
        send("BLOCK_START BlockType=ATTACK Entity=40 Target=20")
        send("BLOCK_END")
        precondition(!possible("CORE_EX1_289") && possible("JAIL_315"))
        match.entities[41] = LiveEntity(owner:1,zone:"PLAY",type:"MINION")
        for i in 42...48 { match.entities[i] = LiveEntity(owner:2,zone:"PLAY",type:"MINION") }
        send("BLOCK_START BlockType=ATTACK Entity=41 Target=42")
        send("BLOCK_END")
        precondition(!possible("JAIL_315") && possible("CORE_BAR_812"))
        match.entities[48] = nil
        match.entities[22] = nil
        send("BLOCK_START BlockType=ATTACK Entity=41 Target=42")
        send("BLOCK_END")
        precondition(!possible("CORE_BAR_812"))
        match.firstPlayer = 1
        match.turn = 1
        send("TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_END")
        send("TAG_CHANGE Entity=GameEntity tag=TURN value=2")
        precondition(!possible("END_024"))
        match.type = "GT_ARENA"
        precondition(possible("DEEP_000"))
        send("TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_ACTION")
        precondition(!possible("DEEP_000"))
        match.type = "GT_RANKED"
        match.format = "Wild"
        send("TAG_CHANGE Entity=GameEntity tag=TURN value=3")
        send("BLOCK_START BlockType=ATTACK Entity=41 Target=20")
        send("TAG_CHANGE Entity=20 tag=DAMAGE value=3")
        send("BLOCK_END")
        precondition(possible("EX1_295") && match.observations.contains("hero_damaged_no_trigger"))
        send("BLOCK_START BlockType=ATTACK Entity=41 Target=42")
        send("TAG_CHANGE Entity=42 tag=ZONE value=GRAVEYARD")
        send("BLOCK_END")
        precondition(!possible("AT_002") && !possible("FP1_018"))
        send("CREATE_GAME")
        precondition(match.secretEvidence.tests.isEmpty && list().isEmpty)
        print("PASS secrets: standard 6 (5+1), wild 23, arena 7, zhCN, schools, class, origins, separate slots, attacks, full board and end turn")
    }
}
