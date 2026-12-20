import Foundation
import SwiftUI

struct DuelsBuilderCard: Identifiable, Hashable {
    let id: String
    let cost: Int
    let name: String
    let description: String
    let attack: Int?
    let health: Int?
    let isSpell: Bool

    var minion: Bool { attack != nil && health != nil }
}

struct DuelsBuilderBucket: Identifiable, Hashable {
    let id: String
    let title: String
    let rows: [DuelsBuilderBucketRow]
}
struct DuelsBuilderBucketRow: Identifiable, Hashable {
    let id: String
    let cost: Int
    let name: String
    let percent: String
}

@MainActor
final class DuelsDeckbuilderBackend: ObservableObject {
    @Published var deckName = "Unnamed deck"
    @Published var query = ""
    @Published var showBuckets = true
    @Published var selectedIDs: Set<String> = ["dc16", "dc17"]
    @Published var isLoading = false

    let maxCards = 15
    let cards: [DuelsBuilderCard] = MockDuelsBuilderData.cards
    let buckets: [DuelsBuilderBucket] = MockDuelsBuilderData.buckets

    var filteredCards: [DuelsBuilderCard] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return cards.filter { needle.isEmpty || $0.name.localizedCaseInsensitiveContains(needle) || $0.description.localizedCaseInsensitiveContains(needle) }
    }
    var selectedCards: [DuelsBuilderCard] { cards.filter { selectedIDs.contains($0.id) } }

    func toggle(_ card: DuelsBuilderCard) {
        if selectedIDs.contains(card.id) { selectedIDs.remove(card.id) }
        else if selectedIDs.count < maxCards { selectedIDs.insert(card.id) }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
    }
}

enum MockDuelsBuilderData {
    private static func c(_ id: String, _ cost: Int, _ name: String, _ desc: String, _ a: Int? = nil, _ h: Int? = nil) -> DuelsBuilderCard {
        .init(id: id, cost: cost, name: name, description: desc, attack: a, health: h, isSpell: a == nil)
    }
    static let cards: [DuelsBuilderCard] = [
        c("dc1", 0, "Blur", "Your hero can't take damage this turn."),
        c("dc2", 0, "Sigil of Silence", "At the start of your next turn, Silence all enemy minions."),
        c("dc3", 1, "Calamity's Grasp", "Deathrattle: Add a random Outcast card to your hand.", 1, 2),
        c("dc4", 1, "Consume Magic", "Silence an enemy minion. Outcast: Draw a card."),
        c("dc5", 1, "Crimson Sigil Runner", "Outcast: Draw a card.", 1, 1),
        c("dc6", 1, "Double Jump", "Draw an Outcast card from your deck."),
        c("dc7", 1, "Dreadprison Glaive", "Honorable Kill: Deal damage equal to your hero's Attack to the enemy hero.", 1, 3),
        c("dc8", 1, "Feast of Souls", "Draw a card for each friendly minion that died this turn."),
        c("dc9", 1, "Felcream Blast", "Lifesteal. Deal 1 damage to a minion and its neighbors."),
        c("dc10", 1, "Fierce Outsider", "Rush Outcast: Your next Outcast card costs (1) less.", 2, 1),
        c("dc11", 1, "Final Showdown", "Questline: Draw 4 cards in one turn. Reward: Reduce the Cost of cards in your hand."),
        c("dc12", 1, "Fury (Rank 1)", "Give your hero +2 Attack this turn. (Upgrades each turn!)"),
        c("dc13", 1, "Illidari Studies", "Discover an Outcast card. Your next one costs (1) less."),
        c("dc14", 1, "Mana Burn", "Your opponent has 2 fewer Mana Crystals next turn."),
        c("dc15", 1, "Metamorphosis", "Replace your Hero Power with Demonic Onslaught."),
        c("dc16", 0, "Dispose of Evidence", "Draw an Outcast card. Outcast: Draw another."),
        c("dc17", 1, "Battlefiend", "After your hero attacks, gain +1 Attack.", 2, 2)
    ]
    static let buckets: [DuelsBuilderBucket] = [
        .init(id: "b1", title: "Ashes of Outland", rows: [
            .init(id: "a1", cost: 0, name: "Blur", percent: "1.2%"), .init(id: "a2", cost: 1, name: "Battlefiend", percent: "1.2%"),
            .init(id: "a3", cost: 1, name: "Consume Magic", percent: "4.5%"), .init(id: "a4", cost: 1, name: "Crimson Sigil Runner", percent: "1.3%"),
            .init(id: "a5", cost: 1, name: "Feast of Souls", percent: "1.6%"), .init(id: "a6", cost: 1, name: "Mana Burn", percent: "5.6%"),
            .init(id: "a7", cost: 1, name: "Twin Slice", percent: "1.9%"), .init(id: "a8", cost: 1, name: "Ur'zul Horror", percent: "1.4%")]),
        .init(id: "b2", title: "Core Rager", rows: [
            .init(id: "b1", cost: 1, name: "Battlefiend", percent: "0.4%"), .init(id: "b2", cost: 1, name: "Crimson Sigil Runner", percent: "0.5%"),
            .init(id: "b3", cost: 1, name: "Feast of Souls", percent: "0.8%"), .init(id: "b4", cost: 1, name: "Illidari Studies", percent: "0.8%"),
            .init(id: "b5", cost: 2, name: "Chaos Strike", percent: "0.6%"), .init(id: "b6", cost: 2, name: "Immolation Aura", percent: "0.5%"),
            .init(id: "b7", cost: 2, name: "Spectral Sight", percent: "0.4%"), .init(id: "b8", cost: 3, name: "Aldrachi Warblades", percent: "0.3%")]),
        .init(id: "b3", title: "Murderous Bucket", rows: [
            .init(id: "c1", cost: 0, name: "Dispose of Evidence", percent: "0.6%"), .init(id: "c2", cost: 0, name: "Battlefiend", percent: "0.5%"),
            .init(id: "c3", cost: 1, name: "Double Jump", percent: "0.5%"), .init(id: "c4", cost: 1, name: "Dreadprison Glaive", percent: "0.6%"),
            .init(id: "c5", cost: 1, name: "Felcream Blast", percent: "0.9%"), .init(id: "c6", cost: 1, name: "Fierce Outsider", percent: "0.5%"),
            .init(id: "c7", cost: 1, name: "Fury (Rank 1)", percent: "0.8%"), .init(id: "c8", cost: 1, name: "Illidari Studies", percent: "0.7%")])
    ]
}
