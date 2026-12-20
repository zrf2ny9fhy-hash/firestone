import Foundation
import SwiftUI

struct BGHero: Identifiable, Hashable {
    let id: String
    let name: String
    let tier: String
    let games: Int
    let avgPlacement: Double
    let distribution: [Double]
    let bestTribes: [String]
    let top1Rate: Double
    let top4Rate: Double
    let pickRate: Double
    let netMmr: Int

    var gamesLabel: String { games.formatted() }
    var avgLabel: String { String(format: "%.2f", avgPlacement) }
}

@MainActor
final class BattlegroundsHeroesBackend: ObservableObject {
    @Published var heroes: [BGHero] = MockBGHeroes.heroes
    @Published var rankFilter = "Top 50% (6200+)"
    @Published var anomalyFilter = "All anomalies"
    @Published var tribeFilter = "All tribes"
    @Published var patchFilter = "Last patch"
    @Published var tierFilter = "All tiers"
    @Published var trueRank = false
    @Published var isLoading = false

    let rankOptions = ["Top 50% (6200+)", "Top 20%", "Top 1%"]
    let anomalyOptions = ["All anomalies", "No anomalies", "Anomalies active"]
    let tribeOptions = ["All tribes", "Beasts", "Dragons", "Mechs", "Murlocs", "Undead", "Pirates", "Naga", "Demons", "Quilboar"]
    let patchOptions = ["Last patch", "Patch 29.2", "Patch 29.0"]
    let tierOptions = ["All tiers", "Tier A", "Tier B"]

    var filteredHeroes: [BGHero] {
        heroes.filter { hero in
            (tierFilter == "All tiers" || hero.tier == tierFilter)
                && (tribeFilter == "All tribes" || hero.bestTribes.contains(tribeFilter))
        }
    }

    var tiers: [(name: String, heroes: [BGHero])] {
        ["Tier A", "Tier B"].compactMap { tier in
            let rows = filteredHeroes.filter { $0.tier == tier }
            return rows.isEmpty ? nil : (tier, rows)
        }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 120_000_000)
        isLoading = false
    }
}

enum MockBGHeroes {
    static let heroes: [BGHero] = [
        .init(id: "queen-azshara", name: "Queen Azshara", tier: "Tier A", games: 2511, avgPlacement: 4.15, distribution: [19, 15, 13, 12, 11, 10, 10, 10], bestTribes: ["Naga", "Beasts", "Mechs"], top1Rate: 25.4, top4Rate: 63.1, pickRate: 18.2, netMmr: 36),
        .init(id: "alexstrasza", name: "Alexstrasza", tier: "Tier A", games: 2284, avgPlacement: 4.20, distribution: [18, 14, 13, 12, 11, 11, 10, 11], bestTribes: ["Dragons", "Beasts", "Murlocs"], top1Rate: 23.6, top4Rate: 61.2, pickRate: 16.8, netMmr: 31),
        .init(id: "ambassador-faelin", name: "Ambassador Faelin", tier: "Tier A", games: 4941, avgPlacement: 4.23, distribution: [17, 14, 13, 12, 11, 11, 11, 11], bestTribes: ["Murlocs", "Naga", "Mechs"], top1Rate: 22.8, top4Rate: 60.5, pickRate: 22.4, netMmr: 27),
        .init(id: "patchwerk", name: "Patchwerk", tier: "Tier A", games: 3408, avgPlacement: 4.23, distribution: [17, 14, 13, 12, 11, 11, 11, 11], bestTribes: ["Undead", "Mechs", "Beasts"], top1Rate: 23.0, top4Rate: 60.0, pickRate: 14.1, netMmr: 26),
        .init(id: "chenvaala", name: "Chenvaala", tier: "Tier A", games: 2907, avgPlacement: 4.23, distribution: [17, 14, 13, 12, 11, 11, 11, 11], bestTribes: ["Elementals", "Naga", "Mechs"], top1Rate: 22.5, top4Rate: 59.8, pickRate: 12.6, netMmr: 25),
        .init(id: "shudderwock", name: "Shudderwock", tier: "Tier A", games: 8495, avgPlacement: 4.25, distribution: [17, 14, 13, 12, 11, 11, 11, 11], bestTribes: ["Murlocs", "Beasts", "Dragons"], top1Rate: 22.0, top4Rate: 59.3, pickRate: 27.8, netMmr: 24),
        .init(id: "alakir", name: "Al'Akir", tier: "Tier A", games: 5187, avgPlacement: 4.25, distribution: [17, 14, 13, 12, 11, 11, 11, 11], bestTribes: ["Elementals", "Mechs", "Dragons"], top1Rate: 22.1, top4Rate: 59.0, pickRate: 19.0, netMmr: 23),
        .init(id: "great-akazamzarak", name: "The Great Akazamzarak", tier: "Tier B", games: 3366, avgPlacement: 4.28, distribution: [16, 14, 13, 12, 12, 11, 11, 11], bestTribes: ["Mechs", "Undead", "Beasts"], top1Rate: 21.2, top4Rate: 58.1, pickRate: 15.5, netMmr: 20),
        .init(id: "queen-wagtoggle", name: "Queen Wagtoggle", tier: "Tier B", games: 1912, avgPlacement: 4.28, distribution: [16, 14, 13, 12, 12, 11, 11, 11], bestTribes: ["Mechs", "Demons", "Naga"], top1Rate: 21.0, top4Rate: 57.8, pickRate: 11.2, netMmr: 19),
        .init(id: "sire-denathrius", name: "Sire Denathrius", tier: "Tier B", games: 10, avgPlacement: 4.70, distribution: [14, 13, 12, 12, 12, 12, 12, 13], bestTribes: ["Undead", "Demons", "Dragons"], top1Rate: 30.0, top4Rate: 40.0, pickRate: 4.0, netMmr: 23),
        .init(id: "guff-runetotem", name: "Guff Runetotem", tier: "Tier B", games: 2795, avgPlacement: 4.30, distribution: [16, 14, 13, 12, 12, 11, 11, 11], bestTribes: ["Beasts", "Murlocs", "Mechs"], top1Rate: 20.4, top4Rate: 57.2, pickRate: 13.1, netMmr: 18),
        .init(id: "zephrys", name: "Zephrys, the Great", tier: "Tier B", games: 2388, avgPlacement: 4.32, distribution: [16, 14, 13, 12, 12, 11, 11, 11], bestTribes: ["Elementals", "Dragons", "Beasts"], top1Rate: 20.0, top4Rate: 56.7, pickRate: 12.0, netMmr: 17)
    ]
}
