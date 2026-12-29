import Foundation

struct ArenaPick: Codable, Equatable {
    let offered:[String]
    let selected:String
    // Missing on old records. A nil deck cannot be reconstructed from the
    // final 30 cards or from later choices.
    var deckBefore:[String]? = nil
    var phase:String? = nil
}

private struct ArenaCounts {
    var offered = 0, selected = 0, runs = 0, six = 0
    var games = 0, won = 0, draws = 0, drawWins = 0

    mutating func finish(_ run:DraftRun) {
        guard run.finished && run.mode == "Underground" else { return }
        runs += 1
        if run.wins >= 6 { six += 1 }
    }
    func metrics(baseline:Double? = nil,baseGames:Int = 0) -> ArenaMetrics {
        let deck = ArenaMetrics.rate(won,games)
        let drawn = ArenaMetrics.rate(drawWins,draws)
        var m = ArenaMetrics(pickRate:ArenaMetrics.rate(selected,offered),
                             pr6:ArenaMetrics.rate(six,runs),deckWinRate:deck,drawnWinRate:drawn)
        if let baseline {
            if games >= 5 && games < baseGames { m.deckImpact = deck.map { $0-baseline } }
            if draws >= 5 && draws < baseGames { m.drawnImpact = drawn.map { $0-baseline } }
        }
        return m
    }
}

/// Rebuild from the saved evidence instead of incrementing counters on replay.
/// Each game contributes once per card ID, even if multiple copies were drawn.
struct ArenaLocalStats {
    var heroes = [String:ArenaMetrics]()
    var cards = [String:[String:ArenaMetrics]]()

    init() {}
    init(book:DraftBook, aliases:[String:String]) {
        var seen = Set<String>()
        var classes = [String:ArenaCounts]()
        var samples = [String:[String:ArenaCounts]]()
        func root(_ id:String) -> String { aliases[id] ?? id }
        for run in book.runs where run.season == book.season && run.heroClass != "Unknown" {
            let hero = run.heroClass
            if let offer = run.heroOffer, offer.contains(hero) {
                for id in Set(offer) { classes[id,default:.init()].offered += 1 }
                classes[hero,default:.init()].selected += 1
            }
            classes[hero,default:.init()].finish(run)
            // Class-wide stats cover the initial draft before the mode is confirmed.
            let scope = run.mode+"/"+hero
            var included = Set((run.picks ?? []).map { root($0.selected) })
            for pick in run.picks ?? [] where pick.offered.contains(pick.selected) {
                for id in Set(pick.offered.map(root)) { samples[hero,default:[:]][id,default:.init()].offered += 1 }
                samples[hero,default:[:]][root(pick.selected),default:.init()].selected += 1
            }
            for game in run.games {
                guard let won = game.won, let deck = game.deck, deck.count == 30, !deck.contains(""), !game.key.isEmpty, seen.insert(game.key).inserted else { continue }
                let ids = Set(deck.map(root))
                included.formUnion(ids)
                let draws = Set((game.draws ?? []).map(root)).intersection(ids)
                for bucket in [hero,scope] {
                    classes[bucket,default:.init()].games += 1
                    if won { classes[bucket,default:.init()].won += 1 }
                    for id in ids {
                        samples[bucket,default:[:]][id,default:.init()].games += 1
                        if won { samples[bucket,default:[:]][id,default:.init()].won += 1 }
                    }
                    for id in draws {
                        samples[bucket,default:[:]][id,default:.init()].draws += 1
                        if won { samples[bucket,default:[:]][id,default:.init()].drawWins += 1 }
                    }
                }
            }
            for id in included { samples[hero,default:[:]][id,default:.init()].finish(run) }
        }
        heroes = classes.mapValues { $0.metrics() }
        for (scope,counts) in samples {
            let baseline = heroes[scope]?.winRate
            cards[scope] = counts.mapValues { $0.metrics(baseline:baseline,baseGames:classes[scope]?.games ?? 0) }
        }
    }
}

extension ArenaMetrics {
    mutating func fillRates(from other:ArenaMetrics?) {
        pickRate = pickRate ?? other?.pickRate
        pr6 = pr6 ?? other?.pr6
    }
}
