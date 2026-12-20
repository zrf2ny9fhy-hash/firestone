import Foundation
import SwiftUI

struct DuelsHighWinDeck: Identifiable, Hashable {
    let id: String
    let rating: Int
    let wins: Int
    let losses: Int
    let heroClass: String
    let secondaryClasses: [String]
    let dust: Int
    let passive1: String
    let passive2: String

    var score: String { "\(wins)-\(losses)" }
    var heroClasses: [String] { [heroClass] + secondaryClasses }
}

struct DuelsHighWinMatch: Identifiable, Hashable {
    let id: String
    let score: String
    let opponent: String
    let opponentClass: String
    let isWin: Bool
}

struct DuelsHighWinCard: Identifiable, Hashable {
    let id: String
    let cost: Int
    let name: String
    let star: Bool
}

@MainActor
final class DuelsHighWinsBackend: ObservableObject {
    @Published var heroFilter = "All Heroes"
    @Published var powerFilter = "All Hero Powers"
    @Published var signatureFilter = "All Signature Treasures"
    @Published var rankFilter = "All ranks"
    @Published var timeFilter = "Past 30 days"
    @Published var dustFilter = "All dusts"
    @Published var passivesFilter = "All passives"
    @Published var query = ""
    @Published var selectedDeckID: String? = nil
    @Published var isLoading = false

    let dateGroup = "Nov 07, 2023"
    let heroOptions = ["All Heroes", "Rogue", "Mage", "Warrior", "Druid", "Warlock", "Shaman"]
    let powerOptions = ["All Hero Powers", "Rogue's", "Mage's"]
    let signatureOptions = ["All Signature Treasures", "Wish", "Stargazing"]
    let rankOptions = ["All ranks", "Top 100", "Top 500"]
    let timeOptions = ["Past 30 days", "Past 7 days", "All time"]
    let dustOptions = ["All dusts", "0", "40", "200", "400", "440", "2000"]
    let passivesOptions = ["All passives", "Passives Pool 2"]
    let decks: [DuelsHighWinDeck] = MockDuelsHighWinData.decks
    let matches: [DuelsHighWinMatch] = MockDuelsHighWinData.matches
    let cards: [DuelsHighWinCard] = MockDuelsHighWinData.cards

    var filteredDecks: [DuelsHighWinDeck] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return decks.filter { deck in
            (needle.isEmpty || deck.heroClass.localizedCaseInsensitiveContains(needle) || deck.score.contains(needle))
                && (heroFilter == "All Heroes" || deck.heroClass == heroFilter)
                && (dustFilter == "All dusts" || String(deck.dust) == dustFilter)
        }
    }

    var selectedDeck: DuelsHighWinDeck? {
        guard let selectedDeckID else { return nil }
        return decks.first { $0.id == selectedDeckID }
    }

    func open(_ deck: DuelsHighWinDeck) { selectedDeckID = deck.id }
    func closeDeck() { selectedDeckID = nil }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--duels-high-win"), args.indices.contains(i + 1),
           decks.contains(where: { $0.id == args[i + 1] }) { selectedDeckID = args[i + 1] }
    }
}

enum MockDuelsHighWinData {
    static let decks: [DuelsHighWinDeck] = [
        .init(id: "hw1", rating: 4318, wins: 12, losses: 2, heroClass: "Rogue", secondaryClasses: ["Druid", "Warrior"], dust: 440, passive1: "sparkles", passive2: "bolt.fill"),
        .init(id: "hw2", rating: 5569, wins: 12, losses: 1, heroClass: "Rogue", secondaryClasses: ["Druid", "Warlock"], dust: 400, passive1: "sparkles", passive2: "bolt.fill"),
        .init(id: "hw3", rating: 5907, wins: 10, losses: 3, heroClass: "Rogue", secondaryClasses: ["Mage", "Warrior"], dust: 0, passive1: "flame.fill", passive2: "shield.fill"),
        .init(id: "hw4", rating: 7598, wins: 12, losses: 1, heroClass: "Rogue", secondaryClasses: ["Shaman", "Druid"], dust: 0, passive1: "bolt.fill", passive2: "flame.fill"),
        .init(id: "hw5", rating: 7850, wins: 11, losses: 3, heroClass: "Rogue", secondaryClasses: ["Mage", "Priest"], dust: 40, passive1: "sparkles", passive2: "bolt.fill"),
        .init(id: "hw6", rating: 6532, wins: 11, losses: 3, heroClass: "Rogue", secondaryClasses: ["Warlock", "Shaman"], dust: 40, passive1: "flame.fill", passive2: "sparkles"),
        .init(id: "hw7", rating: 5610, wins: 12, losses: 2, heroClass: "Rogue", secondaryClasses: ["Paladin", "Druid"], dust: 0, passive1: "shield.fill", passive2: "bolt.fill"),
        .init(id: "hw8", rating: 7688, wins: 12, losses: 1, heroClass: "Rogue", secondaryClasses: ["Shaman", "Mage"], dust: 0, passive1: "sparkles", passive2: "shield.fill"),
        .init(id: "hw9", rating: 8701, wins: 11, losses: 3, heroClass: "Rogue", secondaryClasses: ["Warlock", "Druid"], dust: 40, passive1: "bolt.fill", passive2: "flame.fill"),
        .init(id: "hw10", rating: 7562, wins: 10, losses: 3, heroClass: "Rogue", secondaryClasses: ["Paladin", "Hunter"], dust: 0, passive1: "shield.fill", passive2: "sparkles"),
        .init(id: "hw11", rating: 6604, wins: 10, losses: 3, heroClass: "Rogue", secondaryClasses: ["Mage", "Priest"], dust: 2000, passive1: "flame.fill", passive2: "bolt.fill"),
        .init(id: "hw12", rating: 8982, wins: 12, losses: 1, heroClass: "Rogue", secondaryClasses: ["Warlock", "Shaman"], dust: 200, passive1: "sparkles", passive2: "shield.fill"),
        .init(id: "hw13", rating: 6491, wins: 12, losses: 2, heroClass: "Rogue", secondaryClasses: ["Mage", "Druid"], dust: 0, passive1: "bolt.fill", passive2: "flame.fill")
    ]
    static let matches: [DuelsHighWinMatch] = [
        .init(id: "m1", score: "0-0", opponent: "Viper", opponentClass: "Mage", isWin: true),
        .init(id: "m2", score: "1-0", opponent: "Caelum", opponentClass: "Paladin", isWin: true),
        .init(id: "m3", score: "2-0", opponent: "ЗлойОлень", opponentClass: "Druid", isWin: true),
        .init(id: "m4", score: "3-0", opponent: "LordHrust", opponentClass: "Warrior", isWin: false),
        .init(id: "m5", score: "3-1", opponent: "KingDonni", opponentClass: "Warlock", isWin: true),
        .init(id: "m6", score: "4-1", opponent: "Тралп", opponentClass: "Shaman", isWin: true),
        .init(id: "m7", score: "5-1", opponent: "BARFOD", opponentClass: "Rogue", isWin: false),
        .init(id: "m8", score: "5-2", opponent: "Cherry", opponentClass: "Mage", isWin: true),
        .init(id: "m9", score: "6-2", opponent: "Yoko", opponentClass: "Hunter", isWin: true),
        .init(id: "m10", score: "7-2", opponent: "Мороженко", opponentClass: "Warrior", isWin: true),
        .init(id: "m11", score: "8-2", opponent: "MajinSimmo", opponentClass: "Shaman", isWin: true),
        .init(id: "m12", score: "9-2", opponent: "zwiesl", opponentClass: "Druid", isWin: true),
        .init(id: "m13", score: "10-2", opponent: "Ravol", opponentClass: "Paladin", isWin: true),
        .init(id: "m14", score: "11-2", opponent: "Balaur25", opponentClass: "Warlock", isWin: true)
    ]
    static let cards: [DuelsHighWinCard] = [
        .init(id: "c1", cost: 0, name: "Preparation", star: false),
        .init(id: "c2", cost: 1, name: "Assembly Line", star: false),
        .init(id: "c3", cost: 1, name: "Click-Clocker", star: false),
        .init(id: "c4", cost: 1, name: "Drone Deconstruction", star: false),
        .init(id: "c5", cost: 1, name: "Frequency Oscillator", star: false),
        .init(id: "c6", cost: 2, name: "From the Scrapheap", star: false),
        .init(id: "c7", cost: 2, name: "Invent-o-matic", star: false),
        .init(id: "c8", cost: 2, name: "Pit Stop", star: false),
        .init(id: "c9", cost: 2, name: "Serrated Bone Spike", star: false),
        .init(id: "c10", cost: 3, name: "Coppertail Snoop", star: false),
        .init(id: "c11", cost: 3, name: "Mimiron, the Mastermind", star: true),
        .init(id: "c12", cost: 3, name: "SP-3Y3-D3R", star: false),
        .init(id: "c13", cost: 4, name: "Tiny Worldbreaker", star: false),
        .init(id: "c14", cost: 5, name: "Lab Constructor", star: false),
        .init(id: "c15", cost: 6, name: "V-07-TR-0N Prime", star: true)
    ]
}
