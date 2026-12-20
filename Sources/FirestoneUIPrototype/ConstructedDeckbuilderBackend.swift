import Foundation
import SwiftUI

struct BuilderCard: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let maxCopies: Int
    let text: String
    let type: String
}

@MainActor
final class ConstructedDeckbuilderBackend: ObservableObject {
    @Published var cardPool: [BuilderCard] = MockBuilderData.cards
    @Published var selected: [String: Int] = MockBuilderData.initialSelection
    @Published var query = ""
    @Published var deckName = "Unnamed deck"
    @Published var heroClass = "Death Knight"
    @Published var savedMessage: String?

    let maxDeckSize = 30

    var filteredCards: [BuilderCard] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return cardPool }
        return cardPool.filter { $0.name.localizedCaseInsensitiveContains(trimmed) || $0.text.contains(trimmed) }
    }

    var selectedCards: [(card: BuilderCard, count: Int)] {
        cardPool.compactMap { card in
            guard let count = selected[card.id], count > 0 else { return nil }
            return (card, count)
        }
    }

    var totalCount: Int { selected.values.reduce(0, +) }
    var canAddMore: Bool { totalCount < maxDeckSize }

    func count(of card: BuilderCard) -> Int { selected[card.id, default: 0] }

    func add(_ card: BuilderCard) {
        let current = count(of: card)
        guard current < card.maxCopies, canAddMore else { return }
        selected[card.id] = current + 1
        savedMessage = nil
    }

    func remove(_ card: BuilderCard) {
        let current = count(of: card)
        guard current > 0 else { return }
        if current == 1 { selected.removeValue(forKey: card.id) } else { selected[card.id] = current - 1 }
        savedMessage = nil
    }

    func clear() {
        selected = [:]
        savedMessage = nil
    }

    func save() {
        savedMessage = totalCount == maxDeckSize
            ? "Saved \"\(deckName)\" — UI prototype only"
            : "Saved draft \"\(deckName)\" (\(totalCount) / \(maxDeckSize)) — UI prototype only"
    }
}

enum MockBuilderData {
    static let selectedIDs = ["horn", "bone", "noxious", "runeforging", "ymirjar", "coldfeet", "frozenover", "moshpit", "acolyte", "arcanite", "chillfallen"]

    static let initialSelection: [String: Int] = [
        "horn": 1, "bone": 1, "noxious": 1, "runeforging": 1, "ymirjar": 2,
        "coldfeet": 1, "frozenover": 1, "moshpit": 2, "acolyte": 1, "arcanite": 1, "chillfallen": 1
    ]

    static let cards: [BuilderCard] = [
        .init(id: "horn", name: "Horn of Winter", cost: 0, maxCopies: 2, text: "Draw a card. Give a friendly Undead +1/+1.", type: "Spell"),
        .init(id: "bone", name: "Bone Breaker", cost: 1, maxCopies: 2, text: "After your hero attacks a minion, deal 2 damage to the enemy hero.", type: "Minion"),
        .init(id: "noxious", name: "Noxious Cadaver", cost: 1, maxCopies: 2, text: "Poisonous. Battlecry: Deal 1 damage.", type: "Minion"),
        .init(id: "runeforging", name: "Runeforging", cost: 1, maxCopies: 2, text: "Draw a weapon. Spend a Corpse to reduce its Cost by (1).", type: "Spell"),
        .init(id: "ymirjar", name: "Ymirjar Frostbreaker", cost: 1, maxCopies: 2, text: "Your next spell this turn costs (1) less.", type: "Minion"),
        .init(id: "coldfeet", name: "Cold Feet", cost: 2, maxCopies: 2, text: "Enemy minions cost (5) more next turn.", type: "Spell"),
        .init(id: "frozenover", name: "Frozen Over", cost: 2, maxCopies: 2, text: "Freeze an enemy minion.", type: "Spell"),
        .init(id: "moshpit", name: "Mosh Pit", cost: 2, maxCopies: 2, text: "Summon two 1/1 Undead.", type: "Spell"),
        .init(id: "acolyte", name: "Acolyte of Death", cost: 3, maxCopies: 2, text: "After you cast a spell, draw a card.", type: "Minion"),
        .init(id: "arcanite", name: "Arcanite Ripper", cost: 3, maxCopies: 2, text: "After you spend a Corpse, gain +1 Attack.", type: "Weapon"),
        .init(id: "chillfallen", name: "Chillfallen Baron", cost: 3, maxCopies: 1, text: "Battlecry: Draw a card. Gain 2 Corpses.", type: "Minion"),
        .init(id: "runes", name: "Runes of Darkness", cost: 1, maxCopies: 2, text: "Discover a weapon.", type: "Spell"),
        .init(id: "skeleton", name: "Skeletal Sidekick", cost: 1, maxCopies: 2, text: "Battlecry: Give a friendly Undead +2 Attack.", type: "Minion"),
        .init(id: "chiller", name: "Deathchiller", cost: 2, maxCopies: 2, text: "After you cast a spell, deal 1 damage to two random enemies.", type: "Minion"),
        .init(id: "defrost", name: "Defrost", cost: 2, maxCopies: 2, text: "Draw a card. Spend 2 Corpses to draw another.", type: "Spell"),
        .init(id: "harbinger", name: "Harbinger of Winter", cost: 2, maxCopies: 2, text: "Deathrattle: Draw a Frost spell.", type: "Minion"),
        .init(id: "navigation", name: "Northern Navigation", cost: 3, maxCopies: 2, text: "Discover a Frost spell.", type: "Spell"),
        .init(id: "obliterate", name: "Obliterate", cost: 3, maxCopies: 2, text: "Destroy a minion. Your hero takes 3 damage.", type: "Spell"),
        .init(id: "bloodworm", name: "Vicious Bloodworm", cost: 3, maxCopies: 2, text: "Battlecry: Give a friendly Undead +1/+1.", type: "Minion")
    ]
}
