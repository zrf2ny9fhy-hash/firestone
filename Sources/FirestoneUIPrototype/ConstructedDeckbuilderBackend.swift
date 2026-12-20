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
    @Published var runes: [String] = ["Frost", "Frost", "Blood"]
    @Published var runeMessage: String?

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

    func configure(with cards: [RefCard]) {
        guard !didConfigure else { return }
        cardPool = cards
        var deathKnightSelection: [String: Int] = [:]
        for (name, count) in Self.initialNames {
            if let card = cards.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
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
        runeMessage = nil
    }

    var runeCounts: [String: Int] {
        Dictionary(grouping: runes, by: { $0 }).mapValues { $0.count }
    }

    private func runeKey(_ name: String) -> String {
        switch name { case "Blood": return "BLOODRUNE"; case "Frost": return "FROSTRUNE"; default: return "UNHOLYRUNE" }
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

    private func runeCompatible(_ card: RefCard, with runeList: [String]) -> Bool {
        guard let costs = card.runeCosts, !costs.isEmpty else { return true }
        let counts = Dictionary(grouping: runeList, by: { $0 }).mapValues { $0.count }
        for (key, needed) in costs {
            let label: String
            switch key { case "FROSTRUNE": label = "Frost"; case "BLOODRUNE": label = "Blood"; case "UNHOLYRUNE": label = "Unholy"; default: continue }
            if counts[label, default: 0] < needed { return false }
        }
        return true
    }

    var tribeOptions: [String] {
        let names = Set(cardPool.flatMap { ($0.races ?? []).map(refTribeLabel) })
        return ["All tribes"] + names.sorted()
    }

    var availableCount: Int { filteredCards.count }

    var filteredCards: [RefCard] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return cardPool.filter { card in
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
            let runeOK = heroClass != "Death Knight" || runeCompatible(card, with: runes)
            return inFormat && classOK && tribeOK && costOK && queryOK && runeOK
        }.sorted { a, b in
            let ca = a.cost ?? 0, cb = b.cost ?? 0
            return ca == cb ? a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending : ca < cb
        }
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
        if heroClass == "Death Knight" && !runeCompatible(card, with: runes) { return }
        selected[card.id] = current + 1
        savedMessage = nil
    }

    func remove(_ card: RefCard) {
        let current = count(of: card)
        guard current > 0 else { return }
        if current == 1 { selected.removeValue(forKey: card.id) } else { selected[card.id] = current - 1 }
        savedMessage = nil
    }

    func cycleRune(at index: Int) {
        guard heroClass == "Death Knight", runes.indices.contains(index) else { return }
        let current = runes[index]
        let next = runeOptions[(runeOptions.firstIndex(of: current) ?? 0) + 1 == runeOptions.count ? 0 : (runeOptions.firstIndex(of: current) ?? 0) + 1]
        var candidate = runes
        candidate[index] = next
        if let blocker = selectedCards.first(where: { !runeCompatible($0.card, with: candidate) }) {
            runeMessage = "Run e change blocked: \(blocker.card.name) requires \(runeCostLabel(blocker.card) ?? "different runes"). Move the runes to a compatible combination first."
            return
        }
        runes = candidate
        runeMessage = nil
        savedMessage = nil
    }

    func clear() {
        selected = [:]
        savedMessage = nil
        runeMessage = nil
    }

    func save() {
        savedMessage = totalCount == maxDeckSize
            ? "Saved \"\(deckName)\" — UI prototype only"
            : "Saved draft \"\(deckName)\" (\(totalCount) / \(maxDeckSize)) — UI prototype only"
    }
}
