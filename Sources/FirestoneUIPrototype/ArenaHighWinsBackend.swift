import Foundation
import SwiftUI

struct ArenaHighWinDeckCard: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
}

struct ArenaHighWinRun: Identifiable, Hashable {
    let id: String
    let dateGroup: String
    let wins: Int
    let losses: Int
    let heroClass: String

    var scoreLabel: String { "\(wins) - \(losses)" }
    var color: Color { wins >= 12 ? Color(hex: 0xffd24a) : Color(hex: 0xd97a3a) }
}

@MainActor
final class ArenaHighWinsBackend: ObservableObject {
    @Published var classFilter = "All classes"
    @Published var winsFilter = "11+ wins"
    @Published var selectedRunID: String? = nil
    @Published var isLoading = false

    let classOptions = ["All classes", "Death Knight", "Demon Hunter", "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]
    let winsOptions = ["11+ wins", "12+ wins"]
    let dateGroup = "Mar 17, 2024"
    let rows: [ArenaHighWinRun] = MockArenaHighWinData.runs
    let deck: [ArenaHighWinDeckCard] = MockArenaHighWinData.deck

    var filteredRows: [ArenaHighWinRun] {
        rows.filter { run in
            (classFilter == "All classes" || run.heroClass == classFilter)
                && (winsFilter == "11+ wins" || run.wins >= 12)
        }
    }

    var selectedRun: ArenaHighWinRun? {
        guard let selectedRunID else { return nil }
        return rows.first { $0.id == selectedRunID }
    }

    func open(_ run: ArenaHighWinRun) { selectedRunID = run.id }
    func closeDeck() { selectedRunID = nil }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 80_000_000)
        isLoading = false
    }

    func applyLaunchArguments() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--arena-high-win"), args.indices.contains(i + 1) else { return }
        let requested = args[i + 1]
        if rows.contains(where: { $0.id == requested }) { selectedRunID = requested }
    }
}

enum MockArenaHighWinData {
    static let runs: [ArenaHighWinRun] = [
        .init(id: "1", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Demon Hunter"),
        .init(id: "2", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Mage"),
        .init(id: "3", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Death Knight"),
        .init(id: "4", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Shaman"),
        .init(id: "5", dateGroup: "Mar 17, 2024", wins: 12, losses: 1, heroClass: "Warrior"),
        .init(id: "6", dateGroup: "Mar 17, 2024", wins: 12, losses: 1, heroClass: "Rogue"),
        .init(id: "7", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Druid"),
        .init(id: "8", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Paladin"),
        .init(id: "9", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Warlock"),
        .init(id: "10", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Priest"),
        .init(id: "11", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Hunter"),
        .init(id: "12", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Death Knight")
    ]

    static let deck: [ArenaHighWinDeckCard] = [
        .init(id: "d1", name: "Daring Fire-Eater", cost: 1), .init(id: "d2", name: "Scarab Keychain", cost: 1),
        .init(id: "d3", name: "Shivering Sorceress", cost: 1), .init(id: "d4", name: "Shooting Star", cost: 1),
        .init(id: "d5", name: "Synthesize", cost: 1), .init(id: "d6", name: "Wildfire", cost: 1),
        .init(id: "d7", name: "Arcanologist", cost: 2), .init(id: "d8", name: "Celestial Projectionist", cost: 2),
        .init(id: "d9", name: "Shimmering Tempest", cost: 2), .init(id: "d10", name: "Wild Pyromancer", cost: 2),
        .init(id: "d11", name: "Arcspitter", cost: 3), .init(id: "d12", name: "Fiddlfire Imp", cost: 3),
        .init(id: "d13", name: "Flame Ward", cost: 3), .init(id: "d14", name: "Flamewaker", cost: 3),
        .init(id: "d15", name: "Caricature Artist", cost: 4), .init(id: "d16", name: "Cold Case", cost: 4),
        .init(id: "d17", name: "Excavation Specialist", cost: 4), .init(id: "d18", name: "Reckless Apprentice", cost: 4),
        .init(id: "d19", name: "Triplewick Trickster", cost: 4), .init(id: "d20", name: "Burrow Buster", cost: 5),
        .init(id: "d21", name: "Spammy Arcanist", cost: 5), .init(id: "d22", name: "Star Power", cost: 5),
        .init(id: "d23", name: "Blastmage Miner", cost: 6), .init(id: "d24", name: "Arcane Defenders", cost: 8),
        .init(id: "d25", name: "Grand Finale", cost: 8), .init(id: "d26", name: "Sunset Volley", cost: 10),
        .init(id: "d27", name: "The Galactic Projection", cost: 10), .init(id: "d28", name: "Shimmering Tempest", cost: 2),
        .init(id: "d29", name: "Wildfire", cost: 1), .init(id: "d30", name: "Shooting Star", cost: 1)
    ]
}
