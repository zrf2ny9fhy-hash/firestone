import Foundation

// Explicit wire schema. Never encode tracker objects, account IDs, paths or raw log text.
struct TrainingSample:Encodable {
    let schema = 1
    let mode, build, rank, hero, outcome:String
    var opponent:String?
    var first:Bool?
    var turns:Int?
    var seconds:Int?
    var placement:Int?
    var deck:[String]?
    var run:String?
    struct Decision:Encodable {
        let turn:Int?
        let kind:String
        let cards:[String]
        var choice:String?
        var tier:Int?
        var stats:[[Int]]?
    }
    var events = [Decision]()

    static func build(_ games:[LocalGame],_ bg:[BGGame],_ runs:[DraftRun],excluding:Set<String>,salt:String) -> [String:Self] {
        var result = [String:Self]()
        func hash(_ kind:String,_ id:String) -> String { CloudRow.hash(salt+":"+kind+":"+id) }
        func deck(_ ids:[String]) -> [String]? {
            [30,40].contains(ids.count) && ids.allSatisfy(StatFrame.validID) ? ids.sorted() : nil
        }
        typealias A = CommunityAnalytics
        for g in games.sorted(by:{ $0.started > $1.started }) {
            guard !g.id.isEmpty, !excluding.contains(CloudRow.hash("constructed:"+g.id)),
                  (g.type == "GT_RANKED" && ["Standard","Wild","Twist"].contains(g.deck.format)) || g.deck.format == "Brawl",
                  result.count < 60, let won = g.won else { continue }
            var sample = Self(mode:g.deck.format,build:A.patch(g.clientBuild),rank:A.rank(g.deck.rank),hero:A.hero(g.deck.heroClass),
                              outcome:won ? "win":"loss",opponent:A.hero(g.opponent),first:g.first,turns:g.turns,seconds:g.duration)
            sample.deck = deck(g.deck.cards.flatMap { Array(repeating:$0.id,count:max(0,min(40,$0.count))) })
            let opening = g.opening.sorted { $0.key < $1.key }.map(\.value).filter(StatFrame.validID)
            if !opening.isEmpty { sample.events.append(.init(turn:0,kind:"opening",cards:opening)) }
            for (id,kept) in g.kept.sorted(by:{$0.key<$1.key}) where StatFrame.validID(id) {
                sample.events.append(.init(turn:0,kind:kept ? "keep":"swap",cards:[id]))
            }
            for e in g.events where e.player == g.me && ["Draw","Play"].contains(e.action) && StatFrame.validID(e.card) {
                sample.events.append(.init(turn:e.turn,kind:e.action.lowercased(),cards:[e.card]))
            }
            result[hash("constructed",g.id)] = sample
        }
        let merged = Set(bg.filter(\.ended).flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
        var taken = Set<String>()
        for g in bg.sorted(by:{ $0.start > $1.start }) {
            guard g.ended, let p = g.placement, (1...(g.duos ? 4:8)).contains(p),
                  !merged.contains(g.id), !excluding.contains(CloudRow.hash("bg:"+g.id)), StatFrame.validID(g.hero),
                  taken.count < 40, taken.insert(g.id).inserted else { continue }
            let bucket = g.ratingBefore.map { "mmr"+String(min(20,max(0,$0/1000))) } ?? "unknown"
            var sample = Self(mode:g.duos ? "duo":"solo",build:A.patch(g.clientBuild),rank:bucket,hero:g.hero,
                              outcome:"placed",seconds:g.duration,placement:p)
            if g.offers.count>1 && g.offers.contains(g.hero) && g.offers.allSatisfy(StatFrame.validID) {
                sample.events.append(.init(turn:0,kind:"selectHero",cards:g.offers,choice:g.hero))
            }
            for round in g.rounds {
                let units = round.mine.filter { StatFrame.validID($0.card) }
                let tier = round.players.first { $0.id == g.me }?.tier
                sample.events.append(.init(turn:round.id,kind:"board",cards:units.map(\.card),
                    tier:tier,stats:units.map { [$0.attack,$0.health,$0.golden ? 1:0] }))
            }
            result[hash("bg",g.id)] = sample
        }
        taken.removeAll()
        for r in runs.sorted(by:{ $0.created > $1.created }) {
            guard !r.games.isEmpty, ["Arena","Underground"].contains(r.mode),
                  !excluding.contains(CloudRow.hash("arena:"+r.id)), taken.count < 12, taken.insert(r.id).inserted else { continue }
            var picks = [Decision]()
            for pick in r.picks ?? [] where pick.offered.count==3 && pick.offered.allSatisfy(StatFrame.validID) && pick.offered.contains(pick.selected) {
                picks.append(.init(turn:nil,kind:"draft",cards:pick.offered,choice:pick.selected))
            }
            for game in r.games {
                guard let won = game.won,!game.key.isEmpty else { continue }
                var sample = Self(mode:r.mode,build:A.patch(r.patch),rank:"unknown",hero:A.hero(r.heroClass),
                                  outcome:won ? "win":"loss",opponent:A.hero(game.opponent),first:game.wentFirst,
                                  seconds:game.durationSeconds,deck:deck(game.deck ?? []),run:hash("run",r.id))
                // Run-wide draft choices appear once, never as a per-game observation.
                sample.events = picks
                picks = []
                // Older Arena rows only have draw IDs. Preserve unknown timing.
                if let events = game.events, let me = game.seat {
                    for e in events where e.player == me && e.action=="Draw" && StatFrame.validID(e.card) {
                        sample.events.append(.init(turn:e.turn,kind:"draw",cards:[e.card]))
                    }
                } else {
                    for id in game.draws ?? [] where StatFrame.validID(id) {
                        sample.events.append(.init(turn:nil,kind:"draw",cards:[id]))
                    }
                }
                result[hash("arena",game.key)] = sample
            }
        }
        return result
    }
}
