import Foundation
import SwiftUI

struct CollectionSetSummary: Identifiable, Hashable {
    let id: String
    let title: String
    let owned: Int
    let total: Int
    let goldOwned: Int
    let goldTotal: Int
    let isMini: Bool
    let symbol: String
    let complete: Bool
}

struct CollectionCardItem: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let attack: Int?
    let health: Int?
    let description: String
    let owned: Int
    let ownedGold: Int?
    let playerClass: String
    let cardType: String
    let rarity: String
    let setName: String
    let flavor: String?
    let hasSounds: Bool
}

@MainActor
final class CollectionCardsBackend: ObservableObject {
    @Published var filter = "All"
    @Published var query = ""
    @Published var setQuery = ""
    @Published var rarityFilter = "Any rarity"
    @Published var classFilter = "All classes"
    @Published var cardTypeFilter = "All"
    @Published var selectedSetID: String? = nil
    @Published var selectedCardID: String? = nil
    @Published var isLoading = false

    let filterOptions = ["All", "Standard", "Wild", "Classic"]
    let rarityOptions = ["Any rarity", "Free", "Common", "Rare", "Epic", "Legendary"]
    let classOptions = ["All classes", "Death Knight", "Druid", "Hunter", "Mage", "Neutral", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]
    let typeOptions = ["All", "Minion", "Spell", "Weapon"]
    let sets: [CollectionSetSummary] = MockCollectionCardsData.sets
    let cards: [CollectionCardItem] = MockCollectionCardsData.cards

    var filteredSets: [CollectionSetSummary] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return sets.filter { needle.isEmpty || $0.title.localizedCaseInsensitiveContains(needle) }
    }

    var selectedSet: CollectionSetSummary? {
        guard let selectedSetID else { return nil }
        return sets.first { $0.id == selectedSetID }
    }

    var selectedCard: CollectionCardItem? {
        guard let selectedCardID else { return nil }
        return cards.first { $0.id == selectedCardID }
    }

    var selectedSetCards: [CollectionCardItem] {
        let source = cards.filter { $0.setName == selectedSet?.title }
        return source.filter { card in
            (rarityFilter == "Any rarity" || card.rarity == rarityFilter)
                && (classFilter == "All classes" || card.playerClass == classFilter)
                && (cardTypeFilter == "All" || card.cardType.hasPrefix(cardTypeFilter))
                && (setQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || card.name.localizedCaseInsensitiveContains(setQuery))
        }
    }

    func openSet(_ set: CollectionSetSummary) { selectedSetID = set.id; selectedCardID = nil; setQuery = "" }
    func openCard(_ card: CollectionCardItem) { selectedCardID = card.id }
    func closeCard() { selectedCardID = nil }
    func closeSet() { selectedSetID = nil; selectedCardID = nil; setQuery = ""; rarityFilter = "Any rarity"; classFilter = "All classes"; cardTypeFilter = "All" }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--collection-set"), args.indices.contains(i + 1), let set = sets.first(where: { $0.id == args[i + 1] }) { openSet(set) }
        if let i = args.firstIndex(of: "--collection-card"), args.indices.contains(i + 1), let card = cards.first(where: { $0.id == args[i + 1] }) { selectedCardID = card.id }
    }
}

enum MockCollectionCardsData {
    static let sets: [CollectionSetSummary] = [
        .init(id: "badlands", title: "Showdown in the Badlands", owned: 1, total: 263, goldOwned: 0, goldTotal: 263, isMini: false, symbol: "sun.horizon.fill", complete: false),
        .init(id: "titans-mini", title: "Titans", owned: 69, total: 72, goldOwned: 1, goldTotal: 72, isMini: true, symbol: "sparkles", complete: false),
        .init(id: "caverns", title: "Caverns of Time", owned: 151, total: 269, goldOwned: 5, goldTotal: 269, isMini: false, symbol: "hourglass", complete: false),
        .init(id: "titans", title: "Titans", owned: 253, total: 263, goldOwned: 87, goldTotal: 263, isMini: false, symbol: "star.circle.fill", complete: false),
        .init(id: "festival-mini", title: "Festival of Legends", owned: 68, total: 72, goldOwned: 1, goldTotal: 72, isMini: true, symbol: "ticket.fill", complete: false),
        .init(id: "festival", title: "Festival of Legends", owned: 249, total: 263, goldOwned: 102, goldTotal: 263, isMini: false, symbol: "music.note", complete: false),
        .init(id: "lich-mini", title: "March of the Lich King", owned: 65, total: 72, goldOwned: 2, goldTotal: 72, isMini: true, symbol: "snowflake", complete: false),
        .init(id: "lich-mini2", title: "March of the Lich King", owned: 49, total: 49, goldOwned: 1, goldTotal: 49, isMini: true, symbol: "snowflake", complete: true),
        .init(id: "lich", title: "March of the Lich King", owned: 258, total: 263, goldOwned: 91, goldTotal: 263, isMini: false, symbol: "snowflake.circle.fill", complete: false),
        .init(id: "nathria-mini", title: "Castle Nathria", owned: 63, total: 66, goldOwned: 4, goldTotal: 66, isMini: true, symbol: "building.columns.fill", complete: false),
        .init(id: "nathria", title: "Castle Nathria", owned: 229, total: 245, goldOwned: 77, goldTotal: 245, isMini: false, symbol: "building.columns.fill", complete: false),
        .init(id: "sunken-mini", title: "Sunken City", owned: 66, total: 66, goldOwned: 2, goldTotal: 66, isMini: true, symbol: "water.waves", complete: true),
        .init(id: "sunken", title: "Sunken City", owned: 232, total: 245, goldOwned: 41, goldTotal: 245, isMini: false, symbol: "water.waves", complete: false),
        .init(id: "alterac-mini", title: "Fractured in Alterac Valley", owned: 64, total: 66, goldOwned: 5, goldTotal: 66, isMini: true, symbol: "mountain.2.fill", complete: false),
        .init(id: "alterac", title: "Fractured in Alterac Valley", owned: 225, total: 245, goldOwned: 64, goldTotal: 245, isMini: false, symbol: "mountain.2.fill", complete: false),
        .init(id: "stormwind-mini", title: "United in Stormwind", owned: 63, total: 66, goldOwned: 0, goldTotal: 66, isMini: true, symbol: "flag.fill", complete: false),
        .init(id: "stormwind", title: "United in Stormwind", owned: 233, total: 245, goldOwned: 32, goldTotal: 245, isMini: false, symbol: "flag.fill", complete: false),
        .init(id: "barrens-mini", title: "Forged in the Barrens", owned: 64, total: 66, goldOwned: 1, goldTotal: 66, isMini: true, symbol: "flame.fill", complete: false),
        .init(id: "barrens", title: "Forged in the Barrens", owned: 233, total: 245, goldOwned: 28, goldTotal: 245, isMini: false, symbol: "flame.fill", complete: false),
        .init(id: "darkmoon-mini", title: "Darkmoon Faire", owned: 66, total: 66, goldOwned: 0, goldTotal: 66, isMini: true, symbol: "moon.stars.fill", complete: true),
        .init(id: "darkmoon", title: "Darkmoon Faire", owned: 233, total: 245, goldOwned: 10, goldTotal: 245, isMini: false, symbol: "moon.stars.fill", complete: false),
        .init(id: "scholomance", title: "Scholomance Academy", owned: 219, total: 245, goldOwned: 3, goldTotal: 245, isMini: false, symbol: "graduationcap.fill", complete: false),
        .init(id: "ashes", title: "Ashes of Outland", owned: 215, total: 245, goldOwned: 7, goldTotal: 245, isMini: false, symbol: "flame.fill", complete: false),
        .init(id: "dh-initiate", title: "Demon Hunter Initiate", owned: 38, total: 38, goldOwned: 0, goldTotal: 38, isMini: false, symbol: "bolt.fill", complete: true),
        .init(id: "dragons-mini", title: "Descent of Dragons", owned: 66, total: 66, goldOwned: 0, goldTotal: 66, isMini: true, symbol: "bird.fill", complete: true),
        .init(id: "dragons", title: "Descent of Dragons", owned: 220, total: 252, goldOwned: 9, goldTotal: 252, isMini: false, symbol: "bird.fill", complete: false),
        .init(id: "uldum", title: "Saviors of Uldum", owned: 205, total: 247, goldOwned: 4, goldTotal: 247, isMini: false, symbol: "sun.max.fill", complete: false),
        .init(id: "shadows", title: "Rise of Shadows", owned: 223, total: 248, goldOwned: 3, goldTotal: 248, isMini: false, symbol: "lock.fill", complete: false),
        .init(id: "rumble", title: "Rastakhan's Rumble", owned: 179, total: 247, goldOwned: 1, goldTotal: 247, isMini: false, symbol: "shield.fill", complete: false),
        .init(id: "boomsday", title: "The Boomsday Project", owned: 202, total: 248, goldOwned: 7, goldTotal: 248, isMini: false, symbol: "gearshape.fill", complete: false),
        .init(id: "witchwood", title: "The Witchwood", owned: 215, total: 247, goldOwned: 1, goldTotal: 247, isMini: false, symbol: "tree.fill", complete: false),
        .init(id: "kobolds", title: "Kobolds & Catacombs", owned: 192, total: 247, goldOwned: 3, goldTotal: 247, isMini: false, symbol: "diamond.fill", complete: false),
        .init(id: "frozen-throne", title: "Knights of the Frozen Throne", owned: 210, total: 247, goldOwned: 4, goldTotal: 247, isMini: false, symbol: "snowflake", complete: false),
        .init(id: "ungoro", title: "Journey to Un'Goro", owned: 197, total: 247, goldOwned: 2, goldTotal: 247, isMini: false, symbol: "leaf.fill", complete: false),
        .init(id: "gadgetzan", title: "Mean Streets of Gadgetzan", owned: 207, total: 244, goldOwned: 1, goldTotal: 244, isMini: false, symbol: "building.2.fill", complete: false),
        .init(id: "galakrond", title: "Galakrond's Awakening", owned: 85, total: 85, goldOwned: 0, goldTotal: 85, isMini: false, symbol: "bolt.circle.fill", complete: true),
        .init(id: "whispers", title: "Whispers of the Old Gods", owned: 202, total: 247, goldOwned: 0, goldTotal: 247, isMini: false, symbol: "eye.fill", complete: false),
        .init(id: "explorers", title: "The League of Explorers", owned: 84, total: 85, goldOwned: 1, goldTotal: 85, isMini: false, symbol: "map.fill", complete: false),
        .init(id: "grand-tournament", title: "The Grand Tournament", owned: 83, total: 244, goldOwned: 10, goldTotal: 244, isMini: false, symbol: "trophy.fill", complete: false),
        .init(id: "blackrock", title: "Blackrock Mountain", owned: 39, total: 57, goldOwned: 0, goldTotal: 57, isMini: false, symbol: "flame.circle.fill", complete: false),
        .init(id: "gvg", title: "Goblins vs Gnomes", owned: 10, total: 226, goldOwned: 0, goldTotal: 226, isMini: false, symbol: "gearshape.2.fill", complete: false),
        .init(id: "naxx", title: "Curse of Naxxramas", owned: 4, total: 54, goldOwned: 0, goldTotal: 54, isMini: false, symbol: "skull.fill", complete: false),
        .init(id: "core", title: "Core", owned: 525, total: 525, goldOwned: 437, goldTotal: 525, isMini: false, symbol: "circle.hexagongrid.fill", complete: true),
        .init(id: "legacy", title: "Legacy", owned: 758, total: 809, goldOwned: 337, goldTotal: 809, isMini: false, symbol: "archivebox.fill", complete: false)
    ]

    static let cards: [CollectionCardItem] = [
        .init(id: "ct1", name: "Ancient Totem", cost: 0, attack: 0, health: 3, description: "At the start of your turn, summon a 1/1 Totem.", owned: 13, ownedGold: 1, playerClass: "Neutral", cardType: "Minion - Totem", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: true),
        .init(id: "ct2", name: "Always a Bigger Jormungar", cost: 1, attack: nil, health: nil, description: "Give a minion +2 Attack and \"Excess damage dealt by attacks hits the enemy hero.\"", owned: 6, ownedGold: 1, playerClass: "Neutral", cardType: "Spell", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: false),
        .init(id: "ct3", name: "Astral Automaton", cost: 1, attack: 1, health: 2, description: "Has +1/+1 for each other Astral Automaton you've summoned this game.", owned: 8, ownedGold: 1, playerClass: "Neutral", cardType: "Minion - Mech", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: true),
        .init(id: "ct4", name: "Awakening Tremors", cost: 1, attack: nil, health: nil, description: "Get three 4/1 Worms. They cost (1).", owned: 18, ownedGold: nil, playerClass: "Neutral", cardType: "Spell", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: false),
        .init(id: "ct5", name: "Chaotic Consumption", cost: 1, attack: nil, health: nil, description: "Destroy a friendly minion to destroy an enemy minion.", owned: 2, ownedGold: 1, playerClass: "Neutral", cardType: "Spell", rarity: "Rare", setName: "Titans", flavor: nil, hasSounds: false),
        .init(id: "ct6", name: "Discovery of Magic", cost: 1, attack: nil, health: nil, description: "Discover a spell from a spell school you haven't cast this game (from any class).", owned: 4, ownedGold: 1, playerClass: "Neutral", cardType: "Spell", rarity: "Rare", setName: "Titans", flavor: nil, hasSounds: false),
        .init(id: "ct7", name: "Drone Deconstructor", cost: 1, attack: 1, health: 2, description: "Battlecry: Get a 1/1 Magnetic Sparkbot with a random bonus effect.", owned: 11, ownedGold: nil, playerClass: "Neutral", cardType: "Minion - Mech", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: true),
        .init(id: "ct8", name: "Forest Seedlings", cost: 1, attack: nil, health: nil, description: "Summon two 1/1 Saplings. (Blossoms in 2 turns.)", owned: 15, ownedGold: 1, playerClass: "Neutral", cardType: "Spell", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: false),
        .init(id: "ct9", name: "Gear Shift", cost: 1, attack: nil, health: nil, description: "Shuffle the two left-most cards in your hand into your deck. Draw 3 cards.", owned: 6, ownedGold: nil, playerClass: "Neutral", cardType: "Spell", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: false),
        .init(id: "ct10", name: "Lightning Reflexes", cost: 1, attack: nil, health: nil, description: "Discover a Nature spell. If you play it this turn, Discover another.", owned: 8, ownedGold: nil, playerClass: "Neutral", cardType: "Spell", rarity: "Common", setName: "Titans", flavor: nil, hasSounds: false),
        .init(id: "flint", name: "Flint Firearm", cost: 3, attack: 3, health: 3, description: "Battlecry: Get a random Quickdraw card. If you play it this turn, repeat this.", owned: 1, ownedGold: nil, playerClass: "Neutral", cardType: "Minion", rarity: "Legendary", setName: "Showdown in the Badlands", flavor: "You'll never guess why they call him that.", hasSounds: true)
    ]
}
