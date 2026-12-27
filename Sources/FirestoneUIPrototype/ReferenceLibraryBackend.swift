import Foundation
import SwiftUI

struct RefMeta: Codable, Hashable {
    let source: String
    let cardsJsonSha256: String?
    let cardsUrl: String?
    let generated: String?
    let definitions: [String: String]?
    let counts: [String: Int]?
    let standardSets: [String]?
    let arenaSets: [String]?
    let wildSets: [String]?
}
struct RefLibrary: Codable {
    let meta: RefMeta
    let setNames: [String: String]
    let cards: [RefCard]
    var tokens: [RefCard]? = nil
    let heroes: [RefHero]
    let trinkets: [RefTrinket]
    var minions: [RefMinion]
    var tavernSpells: [TavernSpell]? = nil
    var bgOfficial: [String:BGTavernCard]? = nil
    var officialArt: [String:OfficialArt]? = nil
}
struct RefCard: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    var nameEN: String? = nil
    let set: String
    let setName: String?
    let type: String
    let cost: Int?
    let attack: Int?
    let health: Int?
    let text: String?
    let rarity: String?
    let classes: [String]?
    let spellSchool: String?
    let races: [String]?
    let mechanics: [String]?
    let runeCosts: [String: Int]?
    let isStandard: Bool
    let isWild: Bool
    let isArena: Bool
}
struct RefHeroPower: Codable, Hashable {
    let name: String?
    let text: String?
    let cost: Int?
}
struct RefHero: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let health: Int
    let armor: Int
    let classes: [String]
    let heroPower: RefHeroPower?
}
struct RefTrinket: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let text: String?
    let cost: Int?
    let slot: String
    let isBaconPool: Bool
    let mechanics: [String]?
}
struct RefMinion: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let text: String?
    let tier: Int
    let attack: Int
    let health: Int
    let races: [String]?
    let isBaconPool: Bool
    let mechanics: [String]?
    var timewarpedCost: Int? = nil
    var timewarped: Bool { mechanics?.contains("BACON_TIMEWARPED") == true }
}

func refPlainText(_ value: String?) -> String {
    guard let value else { return "" }
    return value
        .replacingOccurrences(of: "<b>", with: "")
        .replacingOccurrences(of: "</b>", with: "")
        .replacingOccurrences(of: "<i>", with: "")
        .replacingOccurrences(of: "</i>", with: "")
        .replacingOccurrences(of: "<br>", with: " ")
        .replacingOccurrences(of: "[x]", with: "")
        .replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

func refClassLabel(_ raw: String) -> String {
    switch raw.uppercased() {
    case "DEATHKNIGHT": return "Death Knight"
    case "DEMONHUNTER": return "Demon Hunter"
    case "NEUTRAL": return "Neutral"
    default: return raw.prefix(1).uppercased() + raw.dropFirst().lowercased()
    }
}

@MainActor
final class ReferenceLibraryBackend: ObservableObject {
    @Published var data: RefLibrary? = nil
    private(set) var secretCards = [String:RefCard]()
    private(set) var bgOfficial = BGTavernCard.bundled
    private(set) var bgNames = [String:String]()
    private(set) var bgPoolIDs = Set<String>()
    private(set) var bgSpells = [TavernSpell]()

    private func install(_ library: RefLibrary) {
        OfficialArt.install(library.officialArt, tavern: library.bgOfficial)
        var library = library
        // Older cached reference libraries only kept prices on the token cards.
        if library.minions.contains(where: { $0.timewarped && $0.timewarpedCost == nil }) {
            var prices = [String:Int]()
            if library.tokens == nil, let url = Self.locateLibrary(), let data = try? Data(contentsOf:url),
               let bundled = try? JSONDecoder().decode(RefLibrary.self,from:data) {
                for token in bundled.tokens ?? [] { prices[token.id] = token.cost }
            }
            for token in library.tokens ?? [] { prices[token.id] = token.cost }
            for i in library.minions.indices where library.minions[i].timewarped {
                let m = library.minions[i]
                library.minions[i].timewarpedCost = m.timewarpedCost ?? prices[m.id]
            }
        }
        let fresh = library.bgOfficial ?? [:]
        bgOfficial = BGTavernCard.bundled.merging(fresh) { _, new in new }
        var index = [String:String]()
        for c in library.heroes { index[c.id] = c.name }
        for c in library.minions { index[c.id] = c.name }
        for c in library.trinkets { index[c.id] = c.name }
        let updated = library.tavernSpells ?? []
        let base = updated.isEmpty ? bgOfficial.compactMap { $1.spell($0) } : updated
        bgSpells = base.map { spell in
            var value = bgOfficial[spell.id]?.spell(spell.id) ?? spell
            if value.name == spell.name && value.text == nil { value.text = spell.text }
            index[spell.id] = value.name
            return value
        }.sorted { ($0.tier,$0.id) < ($1.tier,$1.id) }
        bgPoolIDs = Set(library.minions.lazy.filter { $0.isBaconPool && self.bgOfficial[$0.id]?.kind == 4 }.map(\.id))
        bgPoolIDs.formUnion(bgSpells.lazy.filter { self.bgOfficial[$0.id]?.kind == 42 }.map(\.id))
        bgNames = index
        var resolved = library
        resolved.tavernSpells = bgSpells
        let secretIDs = Set(SecretHelperEngine.config.flatMap { $0.secrets.map(\.cardId) })
        secretCards = Dictionary(resolved.cards.filter { secretIDs.contains($0.id) }.map { ($0.id,$0) }, uniquingKeysWith: { first,_ in first })
        data = resolved
    }
    @Published var supplementCards: [RefCard] = []
    private var supplementByName: [String: RefCard] = [:]
    @Published var isLoading = false
    @Published var isLoaded = false
    @Published var dataGeneration = 0
    @Published var errorMessage: String? = nil

    @Published var cardFormat = "Standard"
    @Published var cardClass = "All classes"
    @Published var cardType = "All types"
    @Published var cardCost = "All costs"
    @Published var cardSort = "Mana"
    @Published var cardQuery = ""
    @Published var selectedCard: RefCard? = nil

    @Published var heroQuery = ""
    @Published var heroClass = "All classes"

    @Published var trinketSlot = "All slots"
    @Published var trinketPool = "Current pool"
    @Published var trinketQuery = ""

    @Published var minionTier = "All tiers"
    @Published var minionTribe = "All tribes"
    @Published var minionPool = "Current pool"
    @Published var minionQuery = ""

    let cardFormats = ["Standard", "Wild", "Arena"]
    let cardTypes = ["All types", "Minion", "Spell", "Weapon", "Location"]
    let cardCosts = ["All costs", "0", "1", "2", "3", "4", "5", "6", "7+"]
    let cardSorts = ["Mana", "Name", "Class"]
    let trinketSlots = ["All slots", "Lesser", "Greater"]
    let trinketPools = ["Current pool", "All trinkets"]
    let minionPools = ["Current pool", "All tiered minions"]

    func loadIfNeeded(preferCachedUpdate: Bool = true) async {
        guard !isLoaded, !isLoading else { return }
        isLoading = true
        defer { isLoading = false; isLoaded = true }
        var candidates: [URL] = []
        if preferCachedUpdate, FileManager.default.fileExists(atPath: ReferenceLibraryCache.libraryURL.path) {
            candidates.append(ReferenceLibraryCache.libraryURL)
        }
        if let bundled = Self.locateLibrary() { candidates.append(bundled) }
        var decoded: RefLibrary?
        var lastError: Error?
        for url in candidates {
            do { decoded = try JSONDecoder().decode(RefLibrary.self, from: try Data(contentsOf: url)); break }
            catch { lastError = error }
        }
        guard let decoded else {
            errorMessage = "Could not decode reference library: \(lastError?.localizedDescription ?? "not found")"
            return
        }
        install(decoded)
        dataGeneration += 1
        // Current live meta snapshots contain cards newer than the bundled reference-data;
        // load them from raw cards_enUS only for name lookup (never alters `cards` counts).
        if let supURL = Self.locateSupplement() {
            do {
                let supplement = try JSONDecoder().decode([RefCard].self, from: try Data(contentsOf: supURL))
                supplementCards = supplement
                supplementByName = Dictionary(uniqueKeysWithValues: supplement.map { ($0.name.lowercased(), $0) })
            } catch { /* the updated snapshot works without the legacy supplement */ }
        }
        errorMessage = nil
    }

    /// Used by ReferenceLibraryAutoUpdater after rebuilding from the latest remote data.
    func applyUpdatedLibrary(_ library: RefLibrary) {
        install(library)
        dataGeneration += 1
        isLoaded = true
        errorMessage = nil
    }

    private static func locateSupplement() -> URL? {
        let roots = FSResources.roots
        for root in roots {
            if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                while let url = e.nextObject() as? URL {
                    if url.lastPathComponent == "meta_card_supplement.json" { return url }
                }
            }
        }
        return nil
    }

    private static func locateLibrary() -> URL? {
        let roots = FSResources.roots
        let fm = FileManager.default
        for root in roots {
            if let e = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                while let url = e.nextObject() as? URL {
                    if url.lastPathComponent == "reference_library.json" { return url }
                }
            }
        }
        return nil
    }

    var cards: [RefCard] { data?.cards ?? [] }
    var tokens: [RefCard] { data?.tokens ?? [] }
    var heroes: [RefHero] { data?.heroes ?? [] }
    var trinkets: [RefTrinket] { data?.trinkets ?? [] }
    var minions: [RefMinion] { data?.minions ?? [] }

    var cardClassOptions: [String] {
        let names = Set(cards.flatMap { ($0.classes ?? []).map(refClassLabel) })
        return ["All classes"] + names.sorted()
    }
    var heroClassOptions: [String] {
        let names = Set(heroes.flatMap { $0.classes.map(refClassLabel) })
        return ["All classes"] + names.sorted()
    }
    var minionTribeOptions: [String] {
        let names = Set(minions.flatMap { ($0.races ?? []).map { $0.replacingOccurrences(of: "_", with: " ").capitalized } })
        return ["All tribes"] + names.sorted()
    }
    var minionTierOptions: [String] { ["All tiers"] + (1...7).map { "Tier \($0)" } }

    var cardModeTotal: Int {
        switch cardFormat { case "Standard": return cards.filter { $0.isStandard }.count; case "Arena": return cards.filter { $0.isArena }.count; default: return cards.filter { $0.isWild }.count }
    }
    var filteredCards: [RefCard] {
        let q = cardQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = cards.filter { card in
            let inFormat = cardFormat == "Standard" ? card.isStandard : (cardFormat == "Arena" ? card.isArena : card.isWild)
            let classOK = cardClass == "All classes" || (card.classes ?? []).map(refClassLabel).contains(cardClass)
            let typeOK = cardType == "All types" || card.type == cardType
            let cost: Int? = card.cost
            let costOK: Bool = {
                switch cardCost {
                case "All costs": return true
                case "7+": return (cost ?? 0) >= 7
                default: return cost == Int(cardCost)
                }
            }()
            let qOK = q.isEmpty || card.name.localizedCaseInsensitiveContains(q) || (card.nameEN?.localizedCaseInsensitiveContains(q) ?? false) || refPlainText(card.text).localizedCaseInsensitiveContains(q)
            return inFormat && classOK && typeOK && costOK && qOK
        }
        switch cardSort {
        case "Name": result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case "Class": result.sort { (($0.classes ?? []).first ?? "") < (($1.classes ?? []).first ?? "") }
        default: result.sort { let a = $0.cost ?? 0, b = $1.cost ?? 0; return a == b ? $0.name < $1.name : a < b }
        }
        return result
    }

    var filteredHeroes: [RefHero] {
        let q = heroQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return heroes.filter { hero in
            (heroClass == "All classes" || hero.classes.map(refClassLabel).contains(heroClass))
                && (q.isEmpty || hero.name.localizedCaseInsensitiveContains(q) || (hero.heroPower?.name ?? "").localizedCaseInsensitiveContains(q))
        }
    }

    var filteredTrinkets: [RefTrinket] {
        let q = trinketQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return trinkets.filter { t in
            (trinketSlot == "All slots" || t.slot == trinketSlot)
                && (trinketPool == "Current pool" ? t.isBaconPool : true)
                && (q.isEmpty || t.name.localizedCaseInsensitiveContains(q) || refPlainText(t.text).localizedCaseInsensitiveContains(q))
        }
    }

    var filteredMinions: [RefMinion] {
        let q = minionQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return minions.filter { m in
            (minionTier == "All tiers" || m.tier == Int(minionTier.replacingOccurrences(of: "Tier ", with: "")))
                && (minionTribe == "All tribes" || (m.races ?? []).map { $0.replacingOccurrences(of: "_", with: " ").capitalized }.contains(minionTribe))
                && (minionPool == "Current pool" ? m.isBaconPool : true)
                && (q.isEmpty || m.name.localizedCaseInsensitiveContains(q) || refPlainText(m.text).localizedCaseInsensitiveContains(q))
        }.sorted { $0.tier == $1.tier ? $0.name < $1.name : $0.tier < $1.tier }
    }
}

extension ReferenceLibraryBackend {
    func hero(named name: String) -> RefHero? {
        heroes.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
    func card(named name: String) -> RefCard? {
        if let card = cards.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return card }
        if let card = cards.first(where: { $0.nameEN?.caseInsensitiveCompare(name) == .orderedSame }) { return card }
        if let card = tokens.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return card }
        if let card = tokens.first(where: { $0.nameEN?.caseInsensitiveCompare(name) == .orderedSame }) { return card }
        return supplementByName[name.lowercased()]
    }
}
