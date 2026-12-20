import Foundation
import SwiftUI

struct ArenaCardStatRow: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let totalDrawn: Int
    let drawnWR: Double
    let pickDelta: Double
    let totalOffered: Int
    let pickRate: Double
    let pickRate6Plus: Double
    let playerClass: String
    let cardClass: String
    let cardType: String
}

enum ArenaCardSort: String {
    case name, cost, totalDrawn, drawnWR, pickDelta, totalOffered, pickRate, pickRate6Plus
}

@MainActor
final class ArenaCardStatsBackend: ObservableObject {
    @Published var timeFilter = "Past 3 days"
    @Published var classFilter = "All classes"
    @Published var cardClassFilter = "All card classes"
    @Published var cardTypeFilter = "All card types"
    @Published var query = ""
    @Published var sort: ArenaCardSort = .drawnWR
    @Published var sortAscending = false
    @Published var isLoading = false

    let timeOptions = ["Past 3 days", "Past 7 days", "Past 30 days", "All time"]
    let classOptions = ["All classes", "Death Knight", "Mage", "Neutral"]
    let cardClassOptions = ["All card classes", "Death Knight", "Neutral", "Mage"]
    let cardTypeOptions = ["All card types", "Minion", "Spell", "Weapon"]
    let totalCardsDrafted = "940,833"
    let rows: [ArenaCardStatRow] = MockArenaCardData.rows

    var filteredRows: [ArenaCardStatRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = rows.filter { row in
            (needle.isEmpty || row.name.localizedCaseInsensitiveContains(needle))
                && (classFilter == "All classes" || row.playerClass == classFilter)
                && (cardClassFilter == "All card classes" || row.cardClass == cardClassFilter)
                && (cardTypeFilter == "All card types" || row.cardType == cardTypeFilter)
        }
        return filtered.sorted { a, b in
            let ascending: Bool
            let equal: Bool
            switch sort {
            case .name:
                return sortAscending
                    ? a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                    : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedDescending
            case .cost: equal = a.cost == b.cost; ascending = a.cost < b.cost
            case .totalDrawn: equal = a.totalDrawn == b.totalDrawn; ascending = a.totalDrawn < b.totalDrawn
            case .drawnWR: equal = a.drawnWR == b.drawnWR; ascending = a.drawnWR < b.drawnWR
            case .pickDelta: equal = a.pickDelta == b.pickDelta; ascending = a.pickDelta < b.pickDelta
            case .totalOffered: equal = a.totalOffered == b.totalOffered; ascending = a.totalOffered < b.totalOffered
            case .pickRate: equal = a.pickRate == b.pickRate; ascending = a.pickRate < b.pickRate
            case .pickRate6Plus: equal = a.pickRate6Plus == b.pickRate6Plus; ascending = a.pickRate6Plus < b.pickRate6Plus
            }
            if equal { return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }
            return sortAscending ? ascending : !ascending
        }
    }

    func sortBy(_ column: ArenaCardSort) {
        if sort == column { sortAscending.toggle() }
        else { sort = column; sortAscending = false }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 80_000_000)
        isLoading = false
    }
}

enum MockArenaCardData {
    static let rows: [ArenaCardStatRow] = [
        .init(id: "c1", name: "Drilly the Kid", cost: 4, totalDrawn: 12738, drawnWR: 68.2, pickDelta: -0.7, totalOffered: 873, pickRate: 46.3, pickRate6Plus: 45.5, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Minion"),
        .init(id: "c2", name: "Rheastrasza", cost: 8, totalDrawn: 7949, drawnWR: 65.6, pickDelta: -0.9, totalOffered: 475, pickRate: 49.5, pickRate6Plus: 48.6, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c3", name: "Trial by Fire", cost: 6, totalDrawn: 4535, drawnWR: 65.2, pickDelta: 3.2, totalOffered: 163, pickRate: 54.0, pickRate6Plus: 57.1, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c4", name: "Forge of Wills", cost: 3, totalDrawn: 5814, drawnWR: 64.6, pickDelta: 3.4, totalOffered: 268, pickRate: 47.0, pickRate6Plus: 50.4, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c5", name: "Velarok Windblade", cost: 3, totalDrawn: 7387, drawnWR: 64.5, pickDelta: 0.3, totalOffered: 752, pickRate: 39.0, pickRate6Plus: 39.3, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c6", name: "Prison of Yogg-Saron", cost: 7, totalDrawn: 8353, drawnWR: 63.6, pickDelta: 1.8, totalOffered: 869, pickRate: 39.2, pickRate6Plus: 41.0, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Spell"),
        .init(id: "c7", name: "Crusty the Crustacean", cost: 5, totalDrawn: 18264, drawnWR: 63.2, pickDelta: 5.0, totalOffered: 858, pickRate: 82.8, pickRate6Plus: 87.7, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c8", name: "Doctor Holli'dae", cost: 5, totalDrawn: 5464, drawnWR: 63.1, pickDelta: 1.4, totalOffered: 404, pickRate: 42.8, pickRate6Plus: 44.2, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c9", name: "Pop'gar the Putrid", cost: 4, totalDrawn: 5240, drawnWR: 63.1, pickDelta: -1.3, totalOffered: 402, pickRate: 46.5, pickRate6Plus: 45.2, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c10", name: "Chaos Creation", cost: 6, totalDrawn: 6844, drawnWR: 62.6, pickDelta: 0.4, totalOffered: 640, pickRate: 25.5, pickRate6Plus: 25.9, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c11", name: "Reska, the Pit Boss", cost: 20, totalDrawn: 1364, drawnWR: 62.5, pickDelta: 6.1, totalOffered: 164, pickRate: 45.1, pickRate6Plus: 51.2, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Minion"),
        .init(id: "c12", name: "Cerathine Fleetrunner", cost: 5, totalDrawn: 9708, drawnWR: 62.3, pickDelta: -0.8, totalOffered: 925, pickRate: 41.2, pickRate6Plus: 40.4, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c13", name: "Blast Charge", cost: 2, totalDrawn: 13664, drawnWR: 62.0, pickDelta: 2.1, totalOffered: 515, pickRate: 56.5, pickRate6Plus: 58.6, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c14", name: "Frostwyrm's Fury", cost: 7, totalDrawn: 977, drawnWR: 61.7, pickDelta: 14.3, totalOffered: 35, pickRate: 45.7, pickRate6Plus: 60.0, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c15", name: "Sludge on Wheels", cost: 3, totalDrawn: 33108, drawnWR: 61.7, pickDelta: 2.5, totalOffered: 1364, pickRate: 59.0, pickRate6Plus: 61.5, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c16", name: "Waste Remover", cost: 4, totalDrawn: 19684, drawnWR: 61.6, pickDelta: 5.5, totalOffered: 1193, pickRate: 37.0, pickRate6Plus: 42.5, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c17", name: "Raid Boss Onyxia", cost: 10, totalDrawn: 9506, drawnWR: 61.5, pickDelta: 0.3, totalOffered: 862, pickRate: 39.6, pickRate6Plus: 39.8, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c18", name: "Odyn, Prime Designate", cost: 8, totalDrawn: 3251, drawnWR: 61.2, pickDelta: 0.7, totalOffered: 234, pickRate: 44.4, pickRate6Plus: 45.1, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c19", name: "Burrow Buster", cost: 5, totalDrawn: 48964, drawnWR: 61.1, pickDelta: 3.4, totalOffered: 2085, pickRate: 49.8, pickRate6Plus: 53.2, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Minion"),
        .init(id: "c20", name: "Contraband Stash", cost: 5, totalDrawn: 27789, drawnWR: 61.1, pickDelta: 5.9, totalOffered: 1524, pickRate: 45.5, pickRate6Plus: 51.4, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell")
    ]
}
