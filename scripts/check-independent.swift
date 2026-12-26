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
        hub.choice = .community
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
            try render(ArenaMetricPanel(metrics:b,stage:.redraft,recommended:true).frame(width:211,height:80),"metric.png",250,120)
        }
    }
}
