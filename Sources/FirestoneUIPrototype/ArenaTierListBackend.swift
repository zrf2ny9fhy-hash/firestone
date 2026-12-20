import Foundation
import SwiftUI

struct ArenaTierClassRow: Identifiable, Hashable {
    let id: String
    let heroClass: String
    let winrate: Double
    let games: Int
    let tier: String
    let winsProfile: [Double]

    var winrateLabel: String { String(format: "%.1f%%", winrate) }
}

@MainActor
final class ArenaTierListBackend: ObservableObject {
    @Published var timeFilter = "Past 3 days"
    @Published var isLoading = false

    let timeOptions = ["Past 3 days", "Past 7 days", "Past 30 days", "All time"]
    let totalGames = "553,255"
    let rows: [ArenaTierClassRow] = MockArenaTierData.rows

    var tiers: [(name: String, rows: [ArenaTierClassRow])] {
        ["Tier A", "Tier B", "Tier C"].compactMap { tier in
            let filtered = rows.filter { $0.tier == tier }
            return filtered.isEmpty ? nil : (tier, filtered)
        }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 90_000_000)
        isLoading = false
    }
}

enum MockArenaTierData {
    private static func profile(scale: Double) -> [Double] {
        [2, 3, 3, 4, 5, 5, 6, 7, 8, 9, 10, 11, 12].map { Double($0) * scale }
    }
    static let rows: [ArenaTierClassRow] = [
        .init(id: "t1", heroClass: "Warlock", winrate: 59.1, games: 70546, tier: "Tier A", winsProfile: profile(scale: 1.30)),
        .init(id: "t2", heroClass: "Rogue", winrate: 57.8, games: 133489, tier: "Tier A", winsProfile: profile(scale: 1.22)),
        .init(id: "t3", heroClass: "Hunter", winrate: 57.0, games: 26115, tier: "Tier B", winsProfile: profile(scale: 1.17)),
        .init(id: "t4", heroClass: "Shaman", winrate: 56.8, games: 64065, tier: "Tier B", winsProfile: profile(scale: 1.16)),
        .init(id: "t5", heroClass: "Death Knight", winrate: 54.6, games: 34087, tier: "Tier B", winsProfile: profile(scale: 1.10)),
        .init(id: "t6", heroClass: "Warrior", winrate: 54.4, games: 39802, tier: "Tier C", winsProfile: profile(scale: 1.07)),
        .init(id: "t7", heroClass: "Druid", winrate: 53.4, games: 32432, tier: "Tier C", winsProfile: profile(scale: 1.03)),
        .init(id: "t8", heroClass: "Mage", winrate: 53.1, games: 54367, tier: "Tier C", winsProfile: profile(scale: 1.01)),
        .init(id: "t9", heroClass: "Paladin", winrate: 52.4, games: 42310, tier: "Tier C", winsProfile: profile(scale: 0.98)),
        .init(id: "t10", heroClass: "Priest", winrate: 51.9, games: 40218, tier: "Tier C", winsProfile: profile(scale: 0.96)),
        .init(id: "t11", heroClass: "Demon Hunter", winrate: 51.6, games: 30111, tier: "Tier C", winsProfile: profile(scale: 0.95))
    ]
}
