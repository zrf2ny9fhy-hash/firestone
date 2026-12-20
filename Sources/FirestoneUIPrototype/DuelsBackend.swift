import Foundation
import SwiftUI

struct DuelsLeaderboardRow: Identifiable, Hashable {
    let id: String
    let rank: Int
    let rating: Int
    let name: String
    let region: String
}

struct DuelsHeroStatRow: Identifiable, Hashable {
    let id: String
    let name: String
    let winrate: String
    let secondary: String?
    let runs: Int
    let runsSuffix: Int?
    let tier: String
    let histogram: [Double]

    var runsLabel: String {
        let base = runs.formatted() + " runs"
        if let runsSuffix { return base + " (\(runsSuffix))" }
        return base
    }
}

@MainActor
final class DuelsBackend: ObservableObject {
    @Published var leaderboardPool = "Heroic"
    @Published var leaderboardRank = "All ranks"
    @Published var heroSort = "Hero"
    @Published var heroFilter = "All Heroes"
    @Published var modeFilter = "All modes"
    @Published var heroRank = "All ranks"
    @Published var timeFilter = "Past 30 days"
    @Published var winrateMetric = "Global winrate"
    @Published var hideLowData = false
    @Published var isLoading = false

    let poolOptions = ["Heroic", "Casual"]
    let rankOptions = ["All ranks", "Top 100", "Top 500"]
    let heroSortOptions = ["Hero", "Opponent"]
    let heroOptions = ["All Heroes", "Rattlegore", "Infiltrator Lilian", "Drek'Thar", "Archwitch Willow", "Instructor Fireheart", "Turalyon, the Tenured", "Professor Slate", "Mozaki, Master Duelist"]
    let modeOptions = ["All modes", "Heroic", "Casual"]
    let timeOptions = ["Past 30 days", "Past 7 days", "All time"]
    let metricOptions = ["Global winrate", "Recent winrate", "Winrate first"]
    let leaderboardRows: [DuelsLeaderboardRow] = MockDuelsData.leaderboard
    let heroRows: [DuelsHeroStatRow] = MockDuelsData.heroes

    var displayedLeaderboard: [DuelsLeaderboardRow] { leaderboardRows }

    var displayedHeroes: [DuelsHeroStatRow] {
        heroRows.filter { row in
            (heroFilter == "All Heroes" || row.name == heroFilter)
                && (!hideLowData || row.runs >= 5000)
        }
    }

    var tiers: [(name: String, rows: [DuelsHeroStatRow])] {
        ["Tier A", "Tier B"].compactMap { tier in
            let rows = displayedHeroes.filter { $0.tier == tier }
            return rows.isEmpty ? nil : (tier, rows)
        }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
    }
}

enum MockDuelsData {
    static let leaderboard: [DuelsLeaderboardRow] = [
        .init(id: "l1", rank: 1, rating: 11216, name: "mlsniper", region: "Americas"),
        .init(id: "l2", rank: 2, rating: 10666, name: "Blondebronny", region: "Americas"),
        .init(id: "l3", rank: 3, rating: 10647, name: "CNcutyImp", region: "Americas"),
        .init(id: "l4", rank: 4, rating: 9909, name: "haiyue", region: "Americas"),
        .init(id: "l5", rank: 5, rating: 9903, name: "LOVEPSY", region: "Europe"),
        .init(id: "l6", rank: 6, rating: 9898, name: "Onefirst", region: "Asia-Pacific"),
        .init(id: "l7", rank: 7, rating: 9896, name: "Happy", region: "Americas"),
        .init(id: "l8", rank: 8, rating: 9777, name: "wnzlgwyr", region: "Asia-Pacific"),
        .init(id: "l9", rank: 9, rating: 9598, name: "Diablo", region: "Americas"),
        .init(id: "l10", rank: 10, rating: 9580, name: "StarRiver", region: "Americas"),
        .init(id: "l11", rank: 11, rating: 9322, name: "QingYuan", region: "Americas"),
        .init(id: "l12", rank: 12, rating: 9317, name: "heheda", region: "Europe"),
        .init(id: "l13", rank: 13, rating: 9244, name: "JlyHaTuK", region: "Europe"),
        .init(id: "l14", rank: 14, rating: 9231, name: "heng", region: "Europe"),
        .init(id: "l15", rank: 15, rating: 9218, name: "WHATEVER", region: "Americas")
    ]
    static let heroes: [DuelsHeroStatRow] = [
        .init(id: "h1", name: "Rattlegore", winrate: "63.04", secondary: "40.00", runs: 15009, runsSuffix: 2, tier: "Tier A", histogram: [3,4,5,6,7,8,8,7,6,5,4,3,2]),
        .init(id: "h2", name: "Infiltrator Lilian", winrate: "62.58", secondary: nil, runs: 7716, runsSuffix: nil, tier: "Tier A", histogram: [4,5,6,7,8,8,7,6,5,4,3,2,2]),
        .init(id: "h3", name: "Drek'Thar", winrate: "62.52", secondary: nil, runs: 3149, runsSuffix: nil, tier: "Tier A", histogram: [5,6,7,8,9,8,7,6,5,4,3,2,1]),
        .init(id: "h4", name: "Archwitch Willow", winrate: "62.13", secondary: "83.33", runs: 9990, runsSuffix: 2, tier: "Tier A", histogram: [3,4,5,6,7,8,8,7,6,5,4,3,3]),
        .init(id: "h5", name: "Instructor Fireheart", winrate: "58.12", secondary: "0.00", runs: 7665, runsSuffix: 3, tier: "Tier B", histogram: [5,6,6,7,7,7,6,6,5,4,3,2,1]),
        .init(id: "h6", name: "Turalyon, the Tenured", winrate: "56.64", secondary: "33.33", runs: 5708, runsSuffix: 4, tier: "Tier B", histogram: [5,6,7,7,7,6,6,5,4,4,3,2,2]),
        .init(id: "h7", name: "Professor Slate", winrate: "56.60", secondary: "0.00", runs: 3381, runsSuffix: 1, tier: "Tier B", histogram: [5,6,6,7,7,7,6,5,5,4,3,2,1]),
        .init(id: "h8", name: "Mozaki, Master Duelist", winrate: "56.17", secondary: nil, runs: 14596, runsSuffix: nil, tier: "Tier B", histogram: [8,7,8,7,6,6,5,4,4,3,2,2,2]),
        .init(id: "h9", name: "Drek'Thar", winrate: "56.12", secondary: nil, runs: 2323, runsSuffix: nil, tier: "Tier B", histogram: [6,7,7,8,7,6,6,5,4,4,3,2,2])
    ]
}
