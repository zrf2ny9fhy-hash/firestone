import Foundation

// An in-memory view of the two Arena feeds. Never add these to DraftBook,
// the independent counters or the user's imported statistics.
@MainActor final class FirestoneDraft {
    static let shared = FirestoneDraft()
    private var request:Task<Void,Never>?
    private var key = ""
    private var fetched = Date.distantPast
    private var display = ArenaStatsFile()
    func reset() {
        request?.cancel()
        request = nil
        key = ""
        fetched = .distantPast
        display = ArenaStatsFile()
    }
    func current(mode:String,hero:String) -> ArenaStatsFile {
        let slug = StatFrame.slug(hero)
        let token = mode+"/"+slug
        if token == key && (request != nil || Date().timeIntervalSince(fetched) < 300) { return display }
        reset()
        let pool = mode == "Underground" ? "Underground Arena" : "Arena"
        let label = mode == "Underground" ? "Firestone 地下" : "Firestone 普通"
        display.feedLabel = label+" · 加载中"
        key = token
        request = Task {
            let path = ArenaCommunity.path(mode:pool,patch:"最近补丁")
            let classes = try? await ArenaCommunity.fetch(ArenaCommunity.Classes.self,path:"classes/"+path,refresh:false)
            guard !Task.isCancelled, key == token else { return }
            if let classes, !classes.0.stats.isEmpty, StatFrame.classes.contains(slug) {
                display = Self.adapt(label:label,classes:classes.0.ranked(),
                                     classDate:String(classes.0.lastUpdated.prefix(10)) + (classes.1 ? " · 缓存" : ""),
                                     cards:[],offersDate:"",gamesDate:"")
                IndependentStats.shared.draftReady()
            }
            let cards = ArenaCardStatsBackend(overlayOnly:true)
            if StatFrame.classes.contains(slug) {
                cards.arenaType = pool
                cards.classFilter = ArenaCommunity.hero(slug)
                await cards.loadFirestoneStatsIfNeeded()
            }
            guard !Task.isCancelled, key == token, IndependentStats.shared.uses(.arena) else { return }
            let stamp = String((classes?.0.lastUpdated ?? "").prefix(10)) + (classes?.1 == true ? " · 缓存" : "")
            display = Self.adapt(label:label,classes:classes?.0.ranked() ?? [],classDate:stamp,
                                 cards:cards.firestoneRows ?? [],offersDate:cards.updated,gamesDate:cards.cardUpdated)
            fetched = Date()
            request = nil
            IndependentStats.shared.draftReady()
        }
        return display
    }

    static func adapt(label:String,classes:[ArenaTierClassRow],classDate:String,
                      cards:[ArenaCardStatRow],offersDate:String,gamesDate:String) -> ArenaStatsFile {
        var result = ArenaStatsFile()
        result.feedLabel = label+" · 暂无对应样本"
        var baselines = [String:Double]()
        for row in classes where row.games > 0 && (0...100).contains(row.winrate) {
            baselines[row.heroClass] = row.winrate
            result.independentHeroes[StatFrame.slug(row.heroClass)] =
                ArenaMetrics(deckWinRate:row.winrate,sourceInfo:label+" · "+classDate,games:row.games,
                             heroGrade:row.tier.split(separator:" ").last.map(String.init))
        }
        result.classes = baselines
        var table = [String:ArenaMetrics]()
        for card in cards {
            var m = ArenaMetrics(pickRate:card.pickRate,deckWinRate:card.deckWR,highWinPickRate:card.pickRate6Plus,
                offeredCount:card.totalOffered,sixCount:card.highOffers,sourceInfo:label+" · "+offersDate)
            m.games = card.totalGames
            m.drawn = gamesDate.isEmpty ? nil : card.totalDrawn
            m.drawnWinRate = card.drawnWR
            m.keptPct = card.keptPct
            m.mulliganWR = card.mulliganWR
            m.evidence = label+" · 最近补丁 · 选牌 "+offersDate+" · 对局 "+(gamesDate.isEmpty ? "暂无" : gamesDate)+" · 职业 "+classDate
            table[card.id] = m
        }
        result.cards = table
        return result
    }
}
