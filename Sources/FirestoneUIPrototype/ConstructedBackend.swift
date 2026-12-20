import Foundation
import SwiftUI

struct DeckCard: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
    let rarity: String
    let isLegendary: Bool
}

struct DeckReplay: Identifiable, Hashable {
    let id: String
    let opponent: String
    let result: String
    let turn: Int
    let date: String
}

struct DeckSummary: Identifiable, Hashable {
    let id: String
    let deckName: String
    let archetype: String
    let heroClass: String
    let format: String
    let rank: String
    let totalGames: Int
    let totalWins: Int
    let daysAgo: Int
    let usedLabel: String
    let cards: [DeckCard]
    let replays: [DeckReplay]

    var winRate: Double { totalGames > 0 ? Double(totalWins) / Double(totalGames) * 100 : 0 }
    var winRateLabel: String { String(format: "%.2f%%", winRate) }

    static func == (lhs: DeckSummary, rhs: DeckSummary) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
final class ConstructedBackend: ObservableObject {
    @Published var decks: [DeckSummary] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var query = ""
    @Published var formatFilter = "All formats"
    @Published var timeFilter = "All time"
    @Published var rankFilter = "All ranks"

    let formatOptions = ["All formats", "Standard", "Wild", "Twist"]
    let timeOptions = ["All time", "Past 30 days", "Past 7 days"]
    let rankOptions = ["All ranks", "Diamond", "Legend"]

    init() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--deck-query"), args.indices.contains(i + 1) { query = args[i + 1] }
        if args.contains("--empty-decks") { query = "__no_such_deck__" }
    }

    var filteredDecks: [DeckSummary] {
        decks.filter { deck in
            let formatOK = formatFilter == "All formats" || deck.format == formatFilter
            let rankOK = rankFilter == "All ranks" || deck.rank == rankFilter
            let timeOK: Bool
            switch timeFilter {
            case "Past 7 days": timeOK = deck.daysAgo <= 7
            case "Past 30 days": timeOK = deck.daysAgo <= 30
            default: timeOK = true
            }
            let searchOK = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || deck.deckName.localizedCaseInsensitiveContains(query)
                || deck.archetype.localizedCaseInsensitiveContains(query)
                || deck.heroClass.localizedCaseInsensitiveContains(query)
            return formatOK && rankOK && timeOK && searchOK
        }
    }

    func clearFilters() {
        query = ""; formatFilter = "All formats"; timeFilter = "All time"; rankFilter = "All ranks"
    }

    func loadIfNeeded() async {
        guard decks.isEmpty, !isLoading else { return }
        await reload()
    }

    func reload() async {
        isLoading = true
        loadError = nil
        do {
            try await Task.sleep(nanoseconds: 280_000_000)
            decks = MockDeckData.decks
        } catch {
            loadError = "The mock deck service could not load."
        }
        isLoading = false
    }
}

enum MockDeckData {
    static let rainbowCards: [DeckCard] = [
        .init(id: "c1", name: "Arcane Artificer", cost: 1, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c2", name: "Arcane Wyrm", cost: 1, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c3", name: "Discovery of Magic", cost: 1, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c4", name: "Flame Geyser", cost: 2, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c5", name: "Cosmic Keyboard", cost: 2, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c6", name: "Infinitize the Maxitude", cost: 2, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c7", name: "Prismatic Elemental", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c8", name: "Molten Rune", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c9", name: "Reverberations", cost: 3, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c10", name: "Cold Case", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c11", name: "Inquisitive Creation", cost: 4, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c12", name: "Volume Up", cost: 4, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c13", name: "Lady Naz'jar", cost: 5, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c14", name: "Star Power", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c15", name: "Wisdom of Norgannon", cost: 5, count: 2, rarity: "Epic", isLegendary: false),
        .init(id: "c16", name: "Norgannon", cost: 6, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c17", name: "Sif", cost: 6, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c18", name: "Elemental Inspiration", cost: 7, count: 2, rarity: "Common", isLegendary: false)
    ]

    static let replays: [DeckReplay] = [
        .init(id: "r1", opponent: "ironic", result: "Win", turn: 10, date: "Nov 07, 2023"),
        .init(id: "r2", opponent: "Marcellous", result: "Win", turn: 9, date: "Nov 06, 2023"),
        .init(id: "r3", opponent: "Dommer4", result: "Loss", turn: 8, date: "Nov 05, 2023"),
        .init(id: "r4", opponent: "NullSpace", result: "Win", turn: 13, date: "Nov 04, 2023"),
        .init(id: "r5", opponent: "ДикийВолк", result: "Win", turn: 7, date: "Nov 03, 2023"),
        .init(id: "r6", opponent: "Minimono", result: "Win", turn: 12, date: "Nov 02, 2023"),
        .init(id: "r7", opponent: "НужныйЗмей", result: "Win", turn: 9, date: "Nov 01, 2023"),
        .init(id: "r8", opponent: "God0Ex", result: "Win", turn: 8, date: "Oct 31, 2023")
    ]

    static let decks: [DeckSummary] = [
        .init(id: "d01", deckName: "Rainbow Mage", archetype: "Rainbow Mage", heroClass: "Mage", format: "Standard", rank: "Legend", totalGames: 14, totalWins: 8, daysAgo: 0, usedLabel: "Nov 07, 2023", cards: rainbowCards, replays: replays),
        .init(id: "d02", deckName: "Totem Shaman", archetype: "Totem Shaman", heroClass: "Shaman", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 1, usedLabel: "Nov 06, 2023", cards: [], replays: []),
        .init(id: "d03", deckName: "UUU Plague DK", archetype: "Plague Death Knight", heroClass: "Death Knight", format: "Standard", rank: "Diamond", totalGames: 6, totalWins: 3, daysAgo: 8, usedLabel: "Oct 30, 2023", cards: [], replays: []),
        .init(id: "d04", deckName: "Custom Paladin2", archetype: "Custom Paladin", heroClass: "Paladin", format: "Standard", rank: "Diamond", totalGames: 8, totalWins: 6, daysAgo: 11, usedLabel: "Oct 27, 2023", cards: [], replays: []),
        .init(id: "d05", deckName: "Unknown Druid", archetype: "Druid", heroClass: "Druid", format: "Wild", rank: "Diamond", totalGames: 2, totalWins: 0, daysAgo: 13, usedLabel: "Oct 25, 2023", cards: [], replays: []),
        .init(id: "d06", deckName: "Rainbow Mage", archetype: "Rainbow Mage", heroClass: "Mage", format: "Standard", rank: "Legend", totalGames: 3, totalWins: 3, daysAgo: 19, usedLabel: "Oct 19, 2023", cards: rainbowCards, replays: replays),
        .init(id: "d07", deckName: "Custom Paladin", archetype: "Paladin", heroClass: "Paladin", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 49, usedLabel: "Oct 02, 2023", cards: [], replays: []),
        .init(id: "d08", deckName: "warlock", archetype: "Warlock", heroClass: "Warlock", format: "Wild", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 53, usedLabel: "Sep 28, 2023", cards: [], replays: []),
        .init(id: "d09", deckName: "Broken Discolock", archetype: "Discolock", heroClass: "Warlock", format: "Wild", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 58, usedLabel: "Sep 23, 2023", cards: [], replays: []),
        .init(id: "d10", deckName: "Discolock", archetype: "Discolock", heroClass: "Warlock", format: "Wild", rank: "Diamond", totalGames: 8, totalWins: 4, daysAgo: 59, usedLabel: "Sep 22, 2023", cards: [], replays: []),
        .init(id: "d11", deckName: "Odin Warrior", archetype: "Odin Warrior", heroClass: "Warrior", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 60, usedLabel: "Sep 21, 2023", cards: [], replays: []),
        .init(id: "d12", deckName: "Treant Druid", archetype: "Treant Druid", heroClass: "Druid", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 62, usedLabel: "Sep 19, 2023", cards: [], replays: []),
        .init(id: "d13", deckName: "Control Warlock", archetype: "Control Warlock", heroClass: "Warlock", format: "Standard", rank: "Diamond", totalGames: 2, totalWins: 1, daysAgo: 105, usedLabel: "Sep 07, 2023", cards: [], replays: []),
        .init(id: "d14", deckName: "Custom Hunter", archetype: "Custom Hunter", heroClass: "Hunter", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 106, usedLabel: "Sep 06, 2023", cards: [], replays: []),
        .init(id: "d15", deckName: "Dredge", archetype: "Dredge", heroClass: "Warrior", format: "Wild", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 110, usedLabel: "Sep 02, 2023", cards: [], replays: []),
        .init(id: "d16", deckName: "Nature Shaman", archetype: "Nature Shaman", heroClass: "Shaman", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 130, usedLabel: "Aug 11, 2023", cards: [], replays: [])
    ]
}
