import Foundation
import SwiftUI

struct DuelsRunMatch: Identifiable, Hashable {
    let id: String
    let opponent: String
    let opponentClass: String
    let score: String
    let isWin: Bool
}

struct DuelsRunRecord: Identifiable, Hashable {
    let id: String
    let dateGroup: String
    let rating: Int
    let wins: Int
    let losses: Int
    let heroClass: String
    let matches: [DuelsRunMatch]
}

struct DuelsDeckRecord: Identifiable, Hashable {
    let id: String
    let title: String
    let heroClass: String
    let numberOfRuns: Int
    let avgWins: Double
    let lastPlayed: String
}

struct DuelsDeckCard: Identifiable, Hashable {
    let id: String
    let cost: Int
    let name: String
    let star: Bool
}

@MainActor
final class DuelsPersonalBackend: ObservableObject {
    @Published var runHeroFilter = "All Heroes"
    @Published var runMode = "All modes"
    @Published var runRank = "All ranks"
    @Published var runTime = "Past 30 days"
    @Published var deckHeroFilter = "All Heroes"
    @Published var deckMode = "All modes"
    @Published var deckRank = "All ranks"
    @Published var deckTime = "Past 30 days"
    @Published var deckSort = "Last played"
    @Published var expandedRunIDs: Set<String> = ["run2069"]
    @Published var selectedDeck: DuelsDeckRecord? = nil
    @Published var deckListMode = "Starter deck"
    @Published var isLoading = false

    let modeOptions = ["All modes", "Heroic", "Casual"]
    let rankOptions = ["All ranks", "Top 100", "Top 500"]
    let timeOptions = ["Past 30 days", "Past 7 days", "All time"]
    let deckSortOptions = ["Last played", "Avg. wins per run", "Number of runs"]
    let runs: [DuelsRunRecord] = MockDuelsPersonalData.runs
    let decks: [DuelsDeckRecord] = MockDuelsPersonalData.decks
    let deckCards: [DuelsDeckCard] = MockDuelsPersonalData.deckCards

    var heroOptions: [String] {
        ["All Heroes"] + Array(Set(runs.map(\.heroClass))).sorted()
    }
    var deckHeroOptions: [String] {
        ["All Heroes"] + Array(Set(decks.map(\.heroClass))).sorted()
    }

    var filteredRuns: [DuelsRunRecord] {
        runs.filter { runHeroFilter == "All Heroes" || $0.heroClass == runHeroFilter }
    }

    var runDateGroups: [(date: String, runs: [DuelsRunRecord])] {
        var grouped: [(String, [DuelsRunRecord])] = []
        for run in filteredRuns {
            if let index = grouped.firstIndex(where: { $0.0 == run.dateGroup }) { grouped[index].1.append(run) }
            else { grouped.append((run.dateGroup, [run])) }
        }
        return grouped.map { (date: $0.0, runs: $0.1) }
    }

    var filteredDecks: [DuelsDeckRecord] {
        let result = decks.filter { deckHeroFilter == "All Heroes" || $0.heroClass == deckHeroFilter }
        switch deckSort {
        case "Avg. wins per run": return result.sorted { $0.avgWins > $1.avgWins }
        case "Number of runs": return result.sorted { $0.numberOfRuns > $1.numberOfRuns }
        default: return result
        }
    }

    func toggleRun(_ id: String) {
        if expandedRunIDs.contains(id) { expandedRunIDs.remove(id) } else { expandedRunIDs.insert(id) }
    }

    func openDeck(_ deck: DuelsDeckRecord) { selectedDeck = deck }
    func closeDeck() { selectedDeck = nil }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--duels-deck"), args.indices.contains(i + 1),
           let deck = decks.first(where: { $0.id == args[i + 1] }) {
            selectedDeck = deck
        }
    }
}

enum MockDuelsPersonalData {
    static let runs: [DuelsRunRecord] = [
        .init(id: "run2069", dateGroup: "Oct 29, 2023", rating: 2069, wins: 2, losses: 2, heroClass: "Warrior", matches: [
            .init(id: "m1", opponent: "GeneralHavoc", opponentClass: "Druid", score: "0-0", isWin: false),
            .init(id: "m2", opponent: "Baba30130", opponentClass: "Shaman", score: "0-1", isWin: true),
            .init(id: "m3", opponent: "Nolas", opponentClass: "Rogue", score: "1-1", isWin: true),
            .init(id: "m4", opponent: "Zews", opponentClass: "Paladin", score: "2-1", isWin: true)
        ]),
        .init(id: "run1608", dateGroup: "Oct 26, 2023", rating: 1608, wins: 3, losses: 1, heroClass: "Druid", matches: []),
        .init(id: "run1200a", dateGroup: "Oct 26, 2023", rating: 1200, wins: 2, losses: 1, heroClass: "Mage", matches: []),
        .init(id: "run1200b", dateGroup: "Oct 20, 2023", rating: 1200, wins: 0, losses: 1, heroClass: "Rogue", matches: []),
        .init(id: "run1200c", dateGroup: "Oct 17, 2023", rating: 1200, wins: 0, losses: 1, heroClass: "Paladin", matches: []),
        .init(id: "run1200d", dateGroup: "Oct 17, 2023", rating: 1200, wins: 0, losses: 1, heroClass: "Paladin", matches: []),
        .init(id: "run1200e", dateGroup: "Oct 17, 2023", rating: 1200, wins: 0, losses: 2, heroClass: "Paladin", matches: [])
    ]
    static let decks: [DuelsDeckRecord] = [
        .init(id: "d01", title: "2.0 wins Warrior (Duels)", heroClass: "Warrior", numberOfRuns: 1, avgWins: 2.0, lastPlayed: "Oct 29, 2023"),
        .init(id: "d02", title: "3.0 wins Warlock (Duels)", heroClass: "Warlock", numberOfRuns: 1, avgWins: 3.0, lastPlayed: "Oct 26, 2023"),
        .init(id: "d03", title: "2.0 wins Druid (Duels)", heroClass: "Druid", numberOfRuns: 1, avgWins: 2.0, lastPlayed: "Oct 26, 2023"),
        .init(id: "d04", title: "0.0 wins Warrior (Duels)", heroClass: "Warrior", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 20, 2023"),
        .init(id: "d05", title: "0.0 wins Mage (Duels)", heroClass: "Mage", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 17, 2023"),
        .init(id: "d06", title: "0.0 wins Paladin (Duels)", heroClass: "Paladin", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 17, 2023"),
        .init(id: "d07", title: "0.0 wins Paladin (Duels)", heroClass: "Paladin", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 16, 2023"),
        .init(id: "d08", title: "0.0 wins Death Knight (Duels)", heroClass: "Death Knight", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 15, 2023"),
        .init(id: "d09", title: "0.0 wins Mage (Duels)", heroClass: "Mage", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 15, 2023"),
        .init(id: "d10", title: "0.0 wins Druid (Duels)", heroClass: "Druid", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 13, 2023"),
        .init(id: "d11", title: "0.0 wins Paladin (Duels)", heroClass: "Paladin", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 12, 2023"),
        .init(id: "d12", title: "0.0 wins Hunter (Duels)", heroClass: "Hunter", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 12, 2023"),
        .init(id: "d13", title: "0.0 wins Paladin (Duels)", heroClass: "Paladin", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 11, 2023"),
        .init(id: "d14", title: "0.0 wins Shaman (Duels)", heroClass: "Shaman", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 11, 2023"),
        .init(id: "d15", title: "0.0 wins Demon Hunter (Duels)", heroClass: "Demon Hunter", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 10, 2023"),
        .init(id: "d16", title: "0.0 wins Shaman (Duels)", heroClass: "Shaman", numberOfRuns: 1, avgWins: 0.0, lastPlayed: "Oct 10, 2023"),
        .init(id: "d17", title: "2.0 wins Paladin (Duels)", heroClass: "Paladin", numberOfRuns: 1, avgWins: 2.0, lastPlayed: "Oct 08, 2023"),
        .init(id: "d18", title: "2.0 wins Rogue (Duels)", heroClass: "Rogue", numberOfRuns: 1, avgWins: 2.0, lastPlayed: "Oct 07, 2023"),
        .init(id: "d19", title: "1.0 wins Death Knight (Duels)", heroClass: "Death Knight", numberOfRuns: 1, avgWins: 1.0, lastPlayed: "Oct 06, 2023"),
        .init(id: "d20", title: "1.0 wins Death Knight (Duels)", heroClass: "Death Knight", numberOfRuns: 1, avgWins: 1.0, lastPlayed: "Oct 05, 2023")
    ]
    static let deckCards: [DuelsDeckCard] = [
        .init(id: "c1", cost: 1, name: "Armor Vendor", star: false),
        .init(id: "c2", cost: 2, name: "Bash", star: false),
        .init(id: "c3", cost: 2, name: "Frozen Buckler", star: false),
        .init(id: "c4", cost: 2, name: "Guard the City", star: false),
        .init(id: "c5", cost: 2, name: "Shield Block", star: false),
        .init(id: "c6", cost: 3, name: "Bellowing Flames", star: false),
        .init(id: "c7", cost: 3, name: "Coldlight Oracle", star: false),
        .init(id: "c8", cost: 3, name: "Heavy Plate", star: false),
        .init(id: "c9", cost: 4, name: "Craftsman's Hammer", star: false),
        .init(id: "c10", cost: 4, name: "E.T.C., Band Manager", star: true),
        .init(id: "c11", cost: 7, name: "Rokara, the Valorous", star: true),
        .init(id: "c12", cost: 7, name: "Remornia, Living Blade", star: true),
        .init(id: "c13", cost: 8, name: "Geosculptor Yip", star: true),
        .init(id: "c14", cost: 4, name: "Igneous Lavagorger", star: false),
        .init(id: "c15", cost: 4, name: "Ignis, the Eternal Flame", star: true),
        .init(id: "c16", cost: 5, name: "Sanitize", star: false),
        .init(id: "c17", cost: 9, name: "Yogg-Saron, Unleashed", star: true),
        .init(id: "c18", cost: 10, name: "Shield Shatter", star: false)
    ]
}
