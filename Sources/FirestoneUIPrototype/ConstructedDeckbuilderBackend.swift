import Foundation
import SwiftUI

@MainActor
final class ConstructedDeckbuilderBackend: ObservableObject {
    @Published var cardPool: [RefCard] = []
    @Published var selected: [String: Int] = [:]
    @Published var query = ""
    @Published var deckName = "Unnamed deck"
    @Published var heroClass = "Death Knight"
    @Published var format = "Wild"
    @Published var tribeFilter = "All tribes"
    @Published var costFilter = "All costs"
    @Published var savedMessage: String?

    let maxDeckSize = 30
    let formatOptions = ["Standard", "Wild"]
    let costOptions = ["All costs", "0", "1", "2", "3", "4", "5", "6", "7+"]
    let heroClassOptions = ["Death Knight", "Demon Hunter", "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]
    let runeOptions = ["Blood", "Frost", "Unholy"]

    private var didConfigure = false
    private var savedSelectionsByClass: [String: [String: Int]] = [:]
    private static let initialNames: [String: Int] = [
        "Horn of Winter": 1, "Bone Breaker": 1, "Noxious Cadaver": 1, "Runeforging": 1,
        "Ymirjar Frostbreaker": 2, "Cold Feet": 1, "Frozen Over": 1, "Mosh Pit": 2,
        "Acolyte of Death": 1, "Arcanite Ripper": 1, "Chillfallen Baron": 1
    ]

    func updateCardPool(with cards: [RefCard]) {
        cardPool = cards
    }

    func configure(with cards: [RefCard]) {
        cardPool = cards
        guard !didConfigure else { return }
        var deathKnightSelection: [String: Int] = [:]
        for (name, count) in Self.initialNames {
            if let card = cards.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame || $0.nameEN?.caseInsensitiveCompare(name) == .orderedSame }) {
                deathKnightSelection[card.id] = count
            }
        }
        savedSelectionsByClass["Death Knight"] = deathKnightSelection
        selected = deathKnightSelection
        didConfigure = true
    }

    func selectHeroClass(_ next: String) {
        guard next != heroClass, heroClassOptions.contains(next) else { return }
        savedSelectionsByClass[heroClass] = selected
        heroClass = next
        selected = savedSelectionsByClass[next] ?? [:]
        savedMessage = nil
    }

    // Firestone derives the three rune slots from the deck itself, not from a manual
    // fixed selection: for each rune type take the maximum requirement among selected
    // cards, then repeat that rune that many times (max 3 total).
    var runeCounts: [String: Int] {
        Dictionary(grouping: runes, by: { $0 }).mapValues { $0.count }
    }

    var runes: [String] {
        var maxima: [String: Int] = [:]
        for entry in selectedCards {
            for (key, kept) in entry.card.runeCosts ?? [:] {
                guard let label = runeLabel(forKey: key), kept > 0 else { continue }
                maxima[label] = max(maxima[label, default: 0], kept)
            }
        }
        let order = ["Frost", "Blood", "Unholy"]
        return order.flatMap { Array(repeating: $0, count: maxima[$0, default: 0]) }
    }

    var displayRunes: [String] {
        let current = runes
        return current + Array(repeating: "", count: max(0, 3 - current.count))
    }

    private func runeLabel(forKey key: String) -> String? {
        switch key {
        case "FROSTRUNE": return "Frost"
        case "BLOODRUNE": return "Blood"
        case "UNHOLYRUNE": return "Unholy"
        default: return nil
        }
    }

    func runeCostLabel(_ card: RefCard) -> String? {
        guard let costs = card.runeCosts, !costs.isEmpty else { return nil }
        let order = ["FROSTRUNE", "BLOODRUNE", "UNHOLYRUNE"]
        var parts: [String] = []
        for key in order {
            guard let n = costs[key], n > 0 else { continue }
            let label: String = key == "FROSTRUNE" ? "Frost" : (key == "BLOODRUNE" ? "Blood" : "Unholy")
            parts.append("\(n) \(label)")
        }
        return parts.joined(separator: " · ")
    }

    /// Firestone `isCardCompatibleWithRunes` (constructed-deckbuilder-cards.component.ts):
    /// freeRunes = 3 - dkRunes.length; runesMissing = Σ max(0, required - owned); allowed if
    /// runesMissing <= freeRunes. Adding a card auto-updates the derived rune set.
    private func isCardCompatibleWithRunes(_ card: RefCard, with runeList: [String]) -> Bool {
        guard let costs = card.runeCosts, !costs.isEmpty else { return true }
        let freeRunes = 3 - runeList.count
        var runesMissing = 0
        for (key, needed) in costs {
            guard let label = runeLabel(forKey: key) else { continue }
            let owned = runeList.filter { $0 == label }.count
            runesMissing += max(0, needed - owned)
        }
        return runesMissing <= freeRunes
    }

    var tribeOptions: [String] {
        let names = Set(cardPool.flatMap { ($0.races ?? []).map(refTribeLabel) })
        return ["All tribes"] + names.sorted()
    }

    var availableCount: Int { filteredCards.count }

    var filteredCards: [RefCard] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Derived runes scan/sort the selected cards; compute once per filter pass.
        // Calling the computed `runes` from inside this 6008-card closure made the
        // deckbuilder spin at 99% CPU in an endless layout loop.
        let activeRunes = runes
        let matched = cardPool.filter { card in
            let inFormat = format == "Standard" ? card.isStandard : card.isWild
            let classNames = (card.classes ?? []).map(refClassLabel)
            let classOK = classNames.contains(heroClass) || classNames.contains("Neutral")
            let tribeOK = tribeFilter == "All tribes" || (card.races ?? []).map(refTribeLabel).contains(tribeFilter)
            let cost = card.cost ?? 0
            let costOK: Bool = {
                switch costFilter {
                case "All costs": return true
                case "7+": return cost >= 7
                default: return cost == Int(costFilter)
                }
            }()
            let queryOK = trimmed.isEmpty || card.name.lowercased().contains(trimmed) || refPlainText(card.text).lowercased().contains(trimmed)
            let runeOK = heroClass != "Death Knight" || isCardCompatibleWithRunes(card, with: activeRunes)
            return inFormat && classOK && tribeOK && costOK && queryOK && runeOK
        }
        // Wild contains reprints of the same card (e.g. CS2_188 + CORE_CS2_188
        // "Abusive Sergeant"). Firestone shows one entry per card name; keep the
        // newest/Core printing (prefer isStandard) and drop other printings.
        let sorted = matched.sorted { a, b in
            let ca = a.cost ?? 0, cb = b.cost ?? 0
            if ca != cb { return ca < cb }
            let byName = a.name.localizedCaseInsensitiveCompare(b.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            if a.isStandard != b.isStandard { return a.isStandard }
            if (a.set == "Core") != (b.set == "Core") { return a.set == "Core" }
            return a.id < b.id
        }
        var seenNames = Set<String>()
        return sorted.filter { seenNames.insert($0.name.lowercased()).inserted }
    }

    var selectedCards: [(card: RefCard, count: Int)] {
        cardPool.compactMap { card in
            guard let count = selected[card.id], count > 0 else { return nil }
            return (card, count)
        }.sorted { a, b in
            let ca = a.card.cost ?? 0, cb = b.card.cost ?? 0
            return ca == cb ? a.card.name < b.card.name : ca < cb
        }
    }

    var totalCount: Int { selected.values.reduce(0, +) }
    var canAddMore: Bool { totalCount < maxDeckSize }

    func maxCopies(of card: RefCard) -> Int { card.rarity == "Legendary" ? 1 : 2 }
    func count(of card: RefCard) -> Int { selected[card.id, default: 0] }

    func add(_ card: RefCard) {
        let current = count(of: card)
        guard current < maxCopies(of: card), canAddMore else { return }
        if heroClass == "Death Knight" && !isCardCompatibleWithRunes(card, with: runes) { return }
        selected[card.id] = current + 1
        savedMessage = nil
    }

    func remove(_ card: RefCard) {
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
        let cleanName = deckName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !selected.isEmpty else { savedMessage = "Deck is empty — add cards first"; return }
        let cards: [DeckCard] = selected.compactMap { id, count in
            guard let c = cardPool.first(where: { $0.id == id }) else { return nil }
            return DeckCard(id: c.id, name: c.name, cost: c.cost ?? 0, count: count,
                            rarity: (c.rarity ?? "Common").capitalized,
                            isLegendary: (c.rarity ?? "").lowercased() == "legendary")
        }.sorted { ($0.cost, $0.name) < ($1.cost, $1.name) }
        let existing = MyDecksStore.shared.load()?.first(where: { $0.deckName == cleanName && $0.heroClass == heroClass && $0.format == format })
        let df = DateFormatter(); df.dateFormat = "MMM dd, yyyy"
        let deck = DeckSummary(id: existing?.id ?? "my-\(UUID().uuidString.prefix(8))", deckName: cleanName,
                               archetype: cleanName, heroClass: heroClass, format: format,
                               rank: existing?.rank ?? "Unranked", totalGames: existing?.totalGames ?? 0,
                               totalWins: existing?.totalWins ?? 0, daysAgo: 0, usedLabel: df.string(from: Date()),
                               cards: cards, replays: existing?.replays ?? [])
        _ = MyDecksStore.shared.upsert(deck)
        savedMessage = totalCount == maxDeckSize
            ? "Saved \"\(cleanName)\" to My Decks · \(cards.count) types / \(totalCount) cards"
            : "Saved draft \"\(cleanName)\" to My Decks · \(totalCount) / \(maxDeckSize) cards"
    }
}
