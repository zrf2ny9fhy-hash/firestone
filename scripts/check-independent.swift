import AppKit
import SwiftUI
@testable import FirestoneUIPrototype

@main @MainActor struct TestStatistics {
    static func main() async throws {
        _ = NSApplication.shared
        FSFonts.registerAll()
        let suite = "firestone-stats-test-"+UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let hub = IndependentStats(defaults:defaults)
        precondition(!hub.consent && hub.choice == .auto && hub.minutes == 30)
        precondition(FirestoneAccess.modes.allSatisfy { $0.allows(hub.source($0)) })
        hub.select(.local,for:.arena)
        hub.select(.firestone,for:.constructed)
        let restored = IndependentStats(defaults:defaults)
        precondition(restored.source(.arena) == .local && restored.source(.constructed) == .firestone)
        precondition(restored.source(.battlegrounds) == .auto && !restored.consent)
        precondition(!FirestoneAccess.arena.allows(FirestoneAccess.arena.preference(in:defaults)))
        hub.select(nil,for:.arena)
        precondition(hub.source(.arena) == .auto && hub.source(.constructed) == .firestone)
        hub.choice = .community
        precondition(hub.overrides.isEmpty && FirestoneAccess.modes.allSatisfy { !$0.allows($0.preference(in:defaults)) })
        precondition(FirestoneFeed.recent(Date()) && !FirestoneFeed.recent(Date().addingTimeInterval(-172801)))
        precondition(!FirestoneFeed.recent("not a timestamp") && !FirestoneFeed.recent(Date().addingTimeInterval(3600)))
        precondition(hub.bg(false).source == "自建社区" && hub.bg(false).heroes().isEmpty)
        hub.choice = .auto
        precondition(hub.bg(false).source == "本机")
        var match = LiveMatch()
        match.type = "GT_RANKED"
        match.me = 1
        match.outcome = true
        match.decisions = ["A":true,"B":false]
        let deck = DeckSummary(id:"private-id",deckName:"private-name",archetype:"",heroClass:"Mage",format:"Standard",
                               rank:"Diamond",totalGames:0,totalWins:0,daysAgo:0,usedLabel:"",cards:[],replays:[])
        let g = LocalGame(FinishedMatch(key:"private-key",match:match,deck:nil),deck:deck)
        match.outcome = false
        match.decisions = ["A":false]
        let h = LocalGame(FinishedMatch(key:"other",match:match,deck:nil),deck:deck)
        let meta = ConstructedMetaBackend()
        meta.loadPersonal([g,g,h])
        precondition(meta.filteredRows.count == 1 && meta.filteredRows.first?.games == 2 && meta.filteredRows.first?.wins == 1)
        precondition(StatsChoice.selectable.contains(.firestone) && FirestoneAccess.available)
        let previous = UserDefaults.standard.object(forKey:"stats.source")
        UserDefaults.standard.set(StatsChoice.firestone.rawValue,forKey:"stats.source")
        for path in ["constructed/stats/decks/","constructed/stats/archetypes/standard/legend/last-patch/mulligan-mage.gz.json","bgs/hero-stats/","bgs/duo/hero-stats/","arena/stats/classes/","arena/stats/cards/","arena/stats/draft/"] {
            precondition(FirestoneAccess.permits(URL(string:"https://static.zerotoheroes.com/api/"+path)!))
        }
        for path in ["bgs/card-stats/","bgs/leaderboards/","bgs/bgs-perfect-games.json","arena/stats/decks/","arena/stats/legendary-buckets/","tavern-brawl/"] {
            precondition(!FirestoneAccess.permits(URL(string:"https://static.zerotoheroes.com/api/"+path)!))
        }
        UserDefaults.standard.set(StatsChoice.auto.rawValue,forKey:"stats.source")
        for path in ["constructed/stats/decks/", "bgs/hero-stats/", "arena/stats/draft/"] {
            precondition(FirestoneAccess.permits(URL(string:"https://static.zerotoheroes.com/api/"+path)!))
        }
        UserDefaults.standard.set(StatsChoice.local.rawValue,forKey:"stats.source")
        for path in ["constructed/stats/decks/", "bgs/hero-stats/", "arena/stats/draft/", "tavern-brawl/"] {
            precondition(!FirestoneAccess.permits(URL(string:"https://static.zerotoheroes.com/api/"+path)!))
        }
        UserDefaults.standard.set(previous,forKey:"stats.source")
        let archetype = FirestoneMulliganArchetype(id:1,name:"A",totalGames:100,winrate:0.5,coreCards:["a","b","c","d"],cardsData:[])
        precondition(FirestoneMulliganBackend.match([archetype],deck:["a":2]) == nil)
        precondition(FirestoneMulliganBackend.match([archetype],deck:["a":1,"b":2,"d":1])?.id == 1)
        let raw = #"""
        {"format":"standard","rankBracket":"legend","timePeriod":"last-patch","lastUpdated":"2026-01-01","dataPoints":1000,"deckStats":[
        {"format":"standard","playerClass":"warrior","archetypeName":"warrior","totalGames":333,"totalWins":123,"winrate":0.3694,"archetypeCoreCards":[],"decklist":"one","cardVariations":{"added":["A","A","B"]}},
        {"format":"standard","playerClass":"warrior","archetypeName":"warrior","totalGames":667,"totalWins":333,"winrate":0.4993,"archetypeCoreCards":[],"decklist":"two","cardVariations":{"added":["A","C"]}},
        {"format":"standard","playerClass":"warrior","totalGames":667,"totalWins":333,"decklist":"two"},
        {"format":"standard","playerClass":"warrior","totalGames":667,"totalWins":668,"decklist":"bad"}
        ]}
        """#
        let input = Data(raw.utf8)
        let scope = "standard/legend/last-patch"
        let wrong = try? ConstructedMetaBackend.decodeOverview(input,key:"wild/legend/last-patch")
        precondition(wrong == nil)
        let converted = meta.convert(try ConstructedMetaBackend.decodeOverview(input,key:scope)).decks
        precondition(converted.count == 2 && abs(converted[0].winrate - 12300.0/333) < 0.00001)
        let common = meta.highlights(converted)
        precondition(common.label == "高频卡" && common.ids == ["A"] && common.coverage["A"] == 2)
        precondition(meta.highlights([converted[0]]).label == "牌表")
        let core = MetaCardEntry(id:"A",name:"A",cost:1,count:1,isLegendary:false)
        let withCore = MetaDeckRow(id:"third",heroClass:"Warrior",archetype:"Warrior",cost:1,winrate:50,games:2,
            detail:MetaDeckDetail(format:"Standard",coreCards:[core],removedCards:[],addedCards:[]))
        precondition(meta.highlights(converted+[withCore]).label == "核心卡")
        precondition(SetArtwork.urls.count == 63 && Set(SetArtwork.urls.values).count == 63)
        print("PASS scoped automatic Firestone display, mode overrides, offline fallback, stale rejection, local deduplication, exact wins, missing core, deck coverage, mulligan matching and artwork map")
        if CommandLine.arguments.contains("--audit-cache") {
            let url = SetArtwork.directory.deletingLastPathComponent().appendingPathComponent("community/constructed-v2-standard-legend-last-patch.json")
            let batch = try ConstructedMetaBackend.decodeOverview(Data(contentsOf:url),key:scope)
            let snapshot = meta.convert(batch)
            let warrior = snapshot.decks.filter { $0.archetype == "Warrior" && $0.games >= 200 }
            let top = meta.highlights(warrior)
            print("CACHE",snapshot.lastUpdated,snapshot.decks.count,snapshot.dataPoints,warrior.count,warrior.reduce(0){$0+$1.games},warrior.compactMap(\.wins).reduce(0,+),top.label,top.ids.count,top.coverage.values.filter { $0 == warrior.count }.count)
            for key in SetArtwork.urls.keys {
                let image = NSImage(contentsOf:SetArtwork.directory.appendingPathComponent(key))
                precondition(image?.isValid == true,key)
            }
            print("PASS cached collection artwork")
        }
        var run = DraftRun(id:"r",season:"season",mode:"Underground",heroClass:"Mage")
        run.picks = [ArenaPick(offered:["A","B","C"],selected:"B")]
        run.games = (0..<6).map { ArenaOutcome(key:String($0),won:true,opponent:"",deck:Array(repeating:"B",count:30),draws:["B","B","C"]) }
        run.games.append(ArenaOutcome(key:"x",won:false,opponent:""))
        var bg = BGGame(id:"b",start:Date(),mode:"GT_BATTLEGROUNDS",hero:"hero",offers:["hero","z"],placement:3,ended:true)
        var part = bg
        part.id = "piece"
        bg.segments = ["b","piece"]
        var duo = bg
        duo.id = "d"
        duo.segments = nil
        duo.mode = "DUO"
        let extended = CommunityAnalytics.build([g,g,h],[part,bg,duo],[run,run],excluding:[])
        precondition(extended["Standard/unknown/diamond/mage/game/all"] == [1,2])
        precondition(extended["Underground/unknown/unknown/mage/pick/B"] == [1,1])
        let samples = TrainingSample.build([g,g,h],[part,bg,duo],[run,run],excluding:[CloudRow.hash("constructed:"+h.id)],salt:"fixture")
        precondition(samples.count == 10)
        precondition(samples.values.flatMap(\.events).filter { $0.kind=="draft" }.count == 1)
        let wire = try JSONEncoder().encode(samples)
        precondition(!String(decoding:wire,as:UTF8.self).contains("private"))
        precondition(samples.values.first { $0.mode == "Standard" }?.events.contains(where:{ $0.kind == "keep" }) == true)
        print("PASS analytics scopes, match consent payload, draft grouping, reconnect and restored exclusions")
        let frame = StatFrame.build([g,g,h],[part,bg,duo],[run,run])
        precondition(frame.valid())
        let data = try JSONEncoder().encode(frame.rows)
        precondition(!String(decoding:data,as:UTF8.self).contains("private"))
        let slice = StatSlice(frame:frame,prefix:"deck/Standard/mage/",source:"本机")
        precondition(slice.opening("A")?.kept == 50 && slice.opening("A")?.impact == 100)
        precondition(slice.opening("B")?.kept == 0 && slice.opening("B")?.impact == nil)
        precondition(slice.opening("C") == nil && slice.games == 2 && slice.detail("A").contains("起手 2"))
        let arena = StatSlice(frame:frame,prefix:"arena/Underground/mage/",source:"本机")
        let b = arena.arena("B")
        precondition(b.games == 6 && b.drawn == 6 && b.pickRate == 100 && b.highWinPickRate == 100)
        precondition(arena.arena("C").drawRate == nil && arena.arena("C").highWinPickRate == 0)
        var low = b
        low.deckWinRate = 40
        precondition(ArenaMetricLayer.best([b,low]) == 0)
        low.games = 4
        precondition(ArenaMetricLayer.best([b,low]) == nil)
        let heroes = StatSlice(frame:frame,prefix:"bg/solo/all/",source:"本机").heroes()
        precondition(heroes.first { $0.id == "hero" }?.games == 1 && heroes.first { $0.id == "z" }?.pickRate == 0)
        precondition(frame.rows["bg/duo/all/hero/place"] == [0,0,1,0])
        precondition(BGHeroRecommendation.best(["hero","z"],stats:heroes,duo:false) == nil)
        let options = [BGImport.Stat(id:"a",games:4,average:2),BGImport.Stat(id:"b",games:8,average:5)]
        precondition(BGHeroRecommendation.best(["a","b"],stats:options,duo:false) == "a")
        precondition(BGHeroRecommendation.best(["a","b"],stats:options,duo:true) == nil)
        print("PASS default privacy, sample groups, selection, deck, draw, pick, six wins, reconnect, duo, confidence")
        if CommandLine.arguments.contains("--personal") {
            let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/FirestoneUIPrototype")
            let decoder = JSONDecoder()
            let games = try CloudLocal.rows(root,"tracker_stats","SELECT payload FROM constructed_games").map { try decoder.decode(LocalGame.self,from:$0) }
            let gamesBG = try CloudLocal.rows(root,"battlegrounds","SELECT snapshot FROM bg_games WHERE ended=1").map { try decoder.decode(BGGame.self,from:$0) }
            let book = try decoder.decode(DraftBook.self,from:Data(contentsOf:root.appendingPathComponent("arena-runs.json")))
            let snapshot = StatFrame.build(games,gamesBG,book.runs)
            precondition(snapshot.valid())
            for (prefix,kind) in [("deck/","/game"),("deck/","/keep"),("bg/","/place"),("arena/","/game"),("arena/","/pick")] {
                let group = snapshot.rows.filter { $0.key.hasPrefix(prefix) && $0.key.hasSuffix(kind) }.values
                print(prefix,kind,group.reduce(0) { $0 + (kind == "/place" ? $1.reduce(0,+) : $1[1]) })
            }
        }
        if CommandLine.arguments.contains("--online") {
            let result = try await CommunityAPI.read()
            precondition(result.valid())
            print("PASS real community GET",result.rows.count)
        }
        if let idx = CommandLine.arguments.firstIndex(of:"--render"), CommandLine.arguments.count > idx+1 {
            let directory = URL(fileURLWithPath:CommandLine.arguments[idx+1])
            func render<V:View>(_ view:V,_ file:String,_ w:CGFloat,_ h:CGFloat) throws {
                let content = NSHostingView(rootView:view.frame(width:w,height:h).font(FSFont.ui(13)).foregroundStyle(SC.text).background(SC.bg).preferredColorScheme(.dark))
                content.frame = CGRect(x:0,y:0,width:w,height:h)
                content.layoutSubtreeIfNeeded()
                let image = content.bitmapImageRepForCachingDisplay(in:content.bounds)!
                content.cacheDisplay(in:content.bounds,to:image)
                try image.representation(using:.png,properties:[:])!.write(to:directory.appendingPathComponent(file))
            }
            try render(StatisticsSettings(),"settings.png",607,620)
            let library = ReferenceLibraryBackend()
            await library.loadIfNeeded()
            let area = CGRect(x:-12000,y:-12000,width:1040,height:640)
            let panel = NSPanel(contentRect:area,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            let host = NSHostingView(rootView:AccountProgressView(section:"cards",title:"卡牌").environmentObject(library).environmentObject(PrototypeStore()).background(FS.background).preferredColorScheme(.dark))
            host.sizingOptions = []
            panel.contentView = host
            panel.orderFrontRegardless()
            defer { panel.orderOut(nil) }
            try await Task.sleep(nanoseconds:1_100_000_000)
            host.layoutSubtreeIfNeeded()
            let picture = host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:picture)
            try picture.representation(using:.png,properties:[:])!.write(to:directory.appendingPathComponent("collection.png"))
            try render(ArenaMetricPanel(metrics:b,stage:.redraft,recommended:true).frame(width:211,height:80),"metric.png",250,120)
        }
    }
}
