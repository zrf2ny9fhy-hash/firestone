import Foundation

enum ArenaCommunity {
    @MainActor static var localPeriods:[String] {
        let builds = Set(ArenaStore.shared.book.runs.compactMap(\.patch).filter { $0.hasPrefix("客户端 ") })
        return ["All time", "Current season", "Past 7 days", "Past 3 days"] + builds.sorted(by:>)
    }
    static func rate(_ numerator:Int?, _ denominator:Int?) -> Double? {
        guard let n = numerator, let d = denominator, d > 0, n >= 0, n <= d else { return nil }
        return Double(n) * 100 / Double(d)
    }

    static func hero(_ key: String) -> String {
        switch key.lowercased() {
        case "deathknight": return "Death Knight"
        case "demonhunter": return "Demon Hunter"
        default: return key.capitalized
        }
    }

    static func path(mode: String, patch: String) -> String {
        let pool = mode == "Underground Arena" ? "arena-underground" : mode == "Arena" ? "arena" : "all"
        let window: String
        switch patch {
        case "Past 7 days": window = "past-7"
        case "Past 3 days": window = "past-3"
        case "Current season": window = "current-season"
        case "Past 20 days", "All time": window = "past-20"
        default: window = "last-patch"
        }
        return "\(pool)/\(window)"
    }

    static func grade(_ rate:Double,among rates:[Double]) -> String {
        let n = Double(max(1,rates.count))
        let mean = rates.reduce(0,+)/n
        let sigma = sqrt(rates.reduce(0) { $0 + pow($1-mean,2) }/n)
        let z = sigma > 0 ? (rate-mean)/sigma : 0
        return z >= 3 ? "S" : z >= 1 ? "A" : z >= 0 ? "B" : z >= -1 ? "C" : z >= -2 ? "D" : "E"
    }

    struct Classes: Decodable {
        struct Bucket: Decodable { let wins, total: Int }
        struct Match: Decodable { let opponentClass: String; let totalGames, totalsWins: Int }
        struct Entry: Decodable {
            let playerClass: String
            let totalGames, totalsWins: Int
            let winsDistribution: [Bucket]
            let matchups: [Match]?
        }
        let lastUpdated: String
        let stats: [Entry]

        func ranked() -> [ArenaTierClassRow] {
            let groups = Dictionary(grouping: stats.filter { $0.totalGames > 0 }, by: \.playerClass)
            func counts(_ entries: [Entry]) -> [Double] {
                var result = [Double](repeating: 0, count: 13)
                for entry in entries {
                    for b in entry.winsDistribution where result.indices.contains(b.wins) {
                        result[b.wins] += Double(b.total)
                    }
                }
                return result
            }
            let overall = counts(stats)
            let total = overall.reduce(0,+)
            var rows = groups.map { key, entries in
                let games = entries.reduce(0) { $0 + $1.totalGames }
                let wins = entries.reduce(0) { $0 + $1.totalsWins }
                let raw = counts(entries)
                let n = raw.reduce(0,+)
                let profile = raw.indices.map { i in
                    overall[i] > 0 && n > 0 ? 100 * (raw[i] / n) / (overall[i] / total) : 0
                }
                let matches = Dictionary(grouping: entries.flatMap { $0.matchups ?? [] }, by: \.opponentClass)
                let detail = matches.compactMap { opponent, records -> (String, Double, Int)? in
                    let played = records.reduce(0) { $0 + $1.totalGames }
                    guard played > 0 else { return nil }
                    return (hero(opponent), 100 * Double(records.reduce(0) { $0 + $1.totalsWins }) / Double(played), played)
                }.sorted { ($0.1,$0.0) > ($1.1,$1.0) }
                return ArenaTierClassRow(id:key, heroClass:hero(key), winrate:Double(wins)*100/Double(games),
                    games:games, tier:"", winsProfile:profile, counts:raw,
                    matchups:detail.map { .init(name:$0.0, winrate:$0.1, games:$0.2) })
            }
            let rates = rows.map(\.winrate)
            for i in rows.indices {
                rows[i].tier = "Tier " + ArenaCommunity.grade(rows[i].winrate,among:rates)
            }
            return rows.sorted { ($0.winrate, $0.id) > ($1.winrate, $1.id) }
        }
    }

    struct Decks: Decodable {
        struct Entry: Decodable {
            let id, wins, losses: Int
            let creationDate, playerClass, decklist: String
            let deckScore: Double?
            let notableCards: [String]?
        }
        let lastUpdated: String
        let runs: [Entry]
        func list() -> [ArenaHighWinRun] {
            let date = ISO8601DateFormatter()
            date.formatOptions.insert(.withFractionalSeconds)
            let short = ISO8601DateFormatter()
            let day = DateFormatter()
            day.dateFormat = "yyyy年M月d日"
            var seen = Set<Int>()
            return runs.sorted { $0.creationDate > $1.creationDate }.compactMap { item in
                guard seen.insert(item.id).inserted, item.wins >= 10,
                      let time = date.date(from:item.creationDate) ?? short.date(from:item.creationDate),
                      !item.decklist.isEmpty else { return nil }
                return ArenaHighWinRun(id:"public-\(item.id)", dateGroup:day.string(from:time), wins:item.wins,
                    losses:item.losses, heroClass:hero(item.playerClass), code:item.decklist, score:item.deckScore,
                    notable:item.notableCards ?? [])
            }
        }
    }

    static func fetch<T: Decodable>(_ type: T.Type, path: String, refresh: Bool) async throws -> (T,Bool) {
        let url = URL(string:"https://static.zerotoheroes.com/api/arena/stats/\(path)/overview.gz.json")!
        return try await CommunityCache.read(url:url, key:"arena-"+path.replacingOccurrences(of:"/",with:"-"),refresh:refresh) { data in
            let value = try JSONDecoder().decode(type, from:data)
            if let batch = value as? Classes {
                guard FirestoneFeed.recent(batch.lastUpdated), !batch.ranked().isEmpty else {
                    throw URLError(.cannotParseResponse)
                }
            }
            return value
        }
    }
}
