import Foundation
import SwiftUI

struct BGCardRow: Identifiable, Hashable {
    let id: String
    let name: String
    let games: Int
    let impact: Double
    let tier: String
    var impactLabel: String { String(format: "%.2f", impact) }
}

@MainActor
final class BattlegroundsCardsBackend: ObservableObject {
    @Published var region = "All regions"
    @Published var patch = "Patch 31.2.2"
    @Published var cardType = "Minions"
    @Published var turn = "Turn 1"
    @Published var rank = "All ranks"
    @Published var query = ""
    @Published var sortAscending = true
    @Published var isLoading = false

    let regionOptions = ["All regions", "Americas", "Europe", "Asia", "China"]
    let patchOptions = ["Patch 31.2.2", "Patch 31.2.0", "Patch 30.6"]
    let typeOptions = ["Minions", "Spells", "Tavern Spells"]
    let turnOptions = ["Turn 1", "Turn 2", "Turn 3", "Turn 4", "Turn 5", "Turn 6"]
    let rankOptions = ["All ranks", "Top 50%", "Top 20%", "Top 1%"]
    let cards: [BGCardRow] = MockBGCardData.cards

    var filteredCards: [BGCardRow] {
        let filtered = cards.filter { $0.name.localizedCaseInsensitiveContains(query) || query.isEmpty }
        return filtered.sorted { sortAscending ? $0.impact < $1.impact : $0.impact > $1.impact }
    }

    var tiers: [(name: String, cards: [BGCardRow])] {
        ["Tier A", "Tier B", "Tier C"].compactMap { tier in
            let rows = filteredCards.filter { $0.tier == tier }
            return rows.isEmpty ? nil : (tier, rows)
        }
    }

    func toggleSort() { sortAscending.toggle() }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 90_000_000)
        isLoading = false
    }
}

enum MockBGCardData {
    static let cards: [BGCardRow] = [
        .init(id: "bubble", name: "Bubble Gunner", games: 284841, impact: -0.23, tier: "Tier A"),
        .init(id: "angler", name: "Deep-Sea Angler", games: 168645, impact: -0.14, tier: "Tier B"),
        .init(id: "myrmidon", name: "Mini-Myrmidon", games: 144289, impact: -0.14, tier: "Tier B"),
        .init(id: "bonehead", name: "Harmless Bonehead", games: 239303, impact: -0.14, tier: "Tier B"),
        .init(id: "molten", name: "Molten Rock", games: 198792, impact: -0.12, tier: "Tier B"),
        .init(id: "busker", name: "Southsea Busker", games: 154753, impact: -0.12, tier: "Tier B"),
        .init(id: "swamp", name: "Swampstriker", games: 153392, impact: -0.08, tier: "Tier B"),
        .init(id: "lullabot", name: "Lullabot", games: 161898, impact: -0.05, tier: "Tier B"),
        .init(id: "dragonling", name: "Misfit Dragonling", games: 175433, impact: -0.04, tier: "Tier B"),
        .init(id: "seer", name: "Ominous Seer", games: 379853, impact: -0.04, tier: "Tier B"),
        .init(id: "vermin", name: "Buzzing Vermin", games: 267103, impact: 0.00, tier: "Tier C"),
        .init(id: "rider", name: "Risen Rider", games: 234535, impact: 0.00, tier: "Tier C"),
        .init(id: "annoy", name: "Annoy-o-Tron", games: 125160, impact: 0.01, tier: "Tier C"),
        .init(id: "dweller", name: "Dune Dweller", games: 130801, impact: 0.01, tier: "Tier C"),
        .init(id: "manasaber", name: "Manasaber", games: 135301, impact: 0.02, tier: "Tier C"),
        .init(id: "scallywag", name: "Scallywag", games: 247228, impact: 0.02, tier: "Tier C"),
        .init(id: "relaxer", name: "Sun-Bacon Relaxer", games: 173253, impact: 0.04, tier: "Tier C")
    ]
}
