import Foundation
import SwiftUI

struct BGPerfectGame: Identifiable, Hashable {
    let id: String
    let dateGroup: String
    let rating: Int
    let heroName: String
    let duration: String
    let lineup: [String]
    let tribes: [String]

    var perfectLabel: String { "Perfect!" }
}

@MainActor
final class BattlegroundsPerfectGamesBackend: ObservableObject {
    @Published var heroFilter = "All heroes"
    @Published var rankFilter = "All ranks"
    @Published var anomalyFilter = "All anomalies"
    @Published var tribeFilter = "All tribes"
    @Published var isLoading = false

    let heroOptions = ["All heroes", "Queen Azshara", "Shudderwock", "Al'Akir", "Reno Jackson"]
    let rankFilterOptions = ["All ranks", "Top 100", "Top 50%", "Top 20%"]
    let anomalyOptions = ["All anomalies", "No anomalies", "Anomalies active"]
    let tribeOptions = ["All tribes", "Beasts", "Mechs", "Murlocs", "Undead", "Dragons", "Demons"]

    let games: [BGPerfectGame] = MockBGPerfectData.games

    var filteredGames: [BGPerfectGame] {
        games.filter { game in
            (heroFilter == "All heroes" || game.heroName == heroFilter)
                && (tribeFilter == "All tribes" || game.tribes.contains(tribeFilter))
        }
    }

    var dateGroups: [(date: String, games: [BGPerfectGame])] {
        let dates = Array(Set(filteredGames.map(\.dateGroup))).sorted()
        return dates.map { date in (date, filteredGames.filter { $0.dateGroup == date }) }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 100_000_000)
        isLoading = false
    }
}

enum MockBGPerfectData {
    static let games: [BGPerfectGame] = [
        .init(id: "pg1", dateGroup: "Jun 14, 2023", rating: 5348, heroName: "Queen Azshara", duration: "27:41 min", lineup: ["Naga", "Beast", "Mech", "Murloc", "Dragon", "Demon", "Undead"], tribes: ["Naga", "Mechs"]),
        .init(id: "pg2", dateGroup: "Jun 14, 2023", rating: 4177, heroName: "Shudderwock", duration: "28:55 min", lineup: ["Mech", "Beast", "Naga", "Dragon", "Demon", "Murloc", "Undead"], tribes: ["Beasts", "Mechs"]),
        .init(id: "pg3", dateGroup: "Jun 14, 2023", rating: 7966, heroName: "Al'Akir", duration: "31:35 min", lineup: ["Dragon", "Murloc", "Mech", "Demon", "Beast", "Naga", "Undead"], tribes: ["Dragons", "Murlocs"]),
        .init(id: "pg4", dateGroup: "Jun 14, 2023", rating: 5754, heroName: "Queen Azshara", duration: "33:35 min", lineup: ["Murloc", "Beast", "Mech", "Dragon", "Demon", "Naga", "Undead"], tribes: ["Murlocs", "Beasts"]),
        .init(id: "pg5", dateGroup: "Jun 14, 2023", rating: 5454, heroName: "Reno Jackson", duration: "30:38 min", lineup: ["Beast", "Mech", "Naga", "Undead", "Dragon", "Murloc", "Demon"], tribes: ["Beasts", "Undead"]),
        .init(id: "pg6", dateGroup: "Jun 14, 2023", rating: 6000, heroName: "Shudderwock", duration: "27:46 min", lineup: ["Mech", "Murloc", "Dragon", "Demon", "Beast", "Naga", "Undead"], tribes: ["Mechs", "Murlocs"]),
        .init(id: "pg7", dateGroup: "Jun 14, 2023", rating: 5000, heroName: "Al'Akir", duration: "30:51 min", lineup: ["Demon", "Beast", "Mech", "Naga", "Dragon", "Murloc", "Undead"], tribes: ["Demons", "Mechs"]),
        .init(id: "pg8", dateGroup: "Jun 14, 2023", rating: 5340, heroName: "Reno Jackson", duration: "29:01 min", lineup: ["Dragon", "Beast", "Mech", "Demon", "Naga", "Murloc", "Undead"], tribes: ["Dragons", "Beasts"]),
        .init(id: "pg9", dateGroup: "Jun 14, 2023", rating: 5135, heroName: "Queen Azshara", duration: "21:19 min", lineup: ["Naga", "Demon", "Mech", "Murloc", "Beast", "Dragon", "Undead"], tribes: ["Naga", "Demons"])
    ]
}
