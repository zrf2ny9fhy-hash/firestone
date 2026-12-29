import Foundation

struct ArenaOfficialCard: Codable {
    let id: String
    let dbfId: Int?
    var name: String
    var cost: Int?
    var rarity: String?
    var type: String?
    var text: String?
    var health: Int?
    var relatedCardDbfIds: [Int]?
    // Optional in older zhCN caches and the compact token catalog.
    var attack: Int?
    var races: [String]?
    var mechanics: [String]?

    func fillingGaps(_ fallback: Self?) -> Self {
        var result = self
        if name.isEmpty { result.name = fallback?.name ?? "" }
        result.health = health ?? fallback?.health
        result.attack = attack ?? fallback?.attack
        result.races = races ?? fallback?.races
        result.mechanics = mechanics ?? fallback?.mechanics
        result.cost = cost ?? fallback?.cost
        result.rarity = (rarity ?? fallback?.rarity)?.uppercased()
        result.type = (type ?? fallback?.type)?.uppercased()
        if text?.isEmpty != false { result.text = fallback?.text }
        return result
    }

    // Preserve the reference library's rules and format membership. Tokens missing
    // from an older cache can still be rendered and hovered by their exact ID.
    func reference(_ base: RefCard?) -> RefCard {
        RefCard(id:id, name:name.isEmpty ? base?.name ?? id : name, nameEN:base?.nameEN,
                set:base?.set ?? "", setName:base?.setName, type:base?.type ?? type ?? "",
                cost:cost ?? base?.cost, attack:base?.attack, health:health ?? base?.health,
                text:text ?? base?.text, rarity:rarity ?? base?.rarity, classes:base?.classes,
                spellSchool:base?.spellSchool, races:base?.races, mechanics:base?.mechanics,
                runeCosts:base?.runeCosts, isStandard:base?.isStandard ?? false,
                isWild:base?.isWild ?? false, isArena:base?.isArena ?? false)
    }
}

/// One snapshot for log decoding (background) and card previews (main thread).
struct ZhCardIndex {
    let cards: [String:ArenaOfficialCard]
    let ids: [String:String]
    let related: [String:[String]]
    static let cache = ReferenceLibraryCache.directoryURL.appendingPathComponent("cards-zhCN-v1.json")
    private static let lock = NSLock()
    private static var current = ZhCardIndex()
    static var shared: Self { lock.withLock { current } }
    static func install(_ index: Self) { lock.withLock { current = index } }

    static func validated(_ data: Data) -> [ArenaOfficialCard]? {
        guard let cards = try? JSONDecoder().decode([ArenaOfficialCard].self,from:data),
              cards.count > 30000, Set(cards.map(\.id)).count == cards.count,
              cards.filter({ $0.relatedCardDbfIds?.isEmpty == false }).count > 2000 else { return nil }
        let ids = Set(cards.compactMap(\.dbfId))
        guard ids.count == cards.count,
              cards.allSatisfy({ ($0.relatedCardDbfIds ?? []).allSatisfy(ids.contains) }) else { return nil }
        return cards
    }

    init(update: [ArenaOfficialCard]? = nil) {
        func bundled<T:Decodable>(_ name:String) -> T? {
            for root in FSResources.roots {
                if let data = try? Data(contentsOf:root.appendingPathComponent(name)),
                   let value = try? JSONDecoder().decode(T.self,from:data) { return value }
            }
            return nil
        }
        var dbf: [String:String] = bundled("ReferenceLibrary/deck_ids.json") ?? [:]
        var links: [String:[String]] = bundled("ReferenceLibrary/live_related.json") ?? [:]
        let collectible: [ArenaOfficialCard] = bundled("OfficialCardsZhCN.json") ?? []
        let full: [ArenaOfficialCard] = bundled("OfficialAllCardsZhCN.json") ?? []
        let latest = update ?? (try? Data(contentsOf:Self.cache)).flatMap(Self.validated) ?? []
        var byID = [String:ArenaOfficialCard]()
        for source in [collectible, full, latest] {
            for c in source {
                if let number = c.dbfId { dbf[String(number)] = c.id }
                byID[c.id] = c.fillingGaps(byID[c.id])
            }
            for c in source {
                if let targets = c.relatedCardDbfIds {
                    links[c.id] = targets.compactMap { dbf[String($0)] }
                }
            }
        }
        cards = byID
        ids = dbf
        related = links
    }
}

@MainActor
final class OfficialCardCatalog: ObservableObject {
    static let shared = OfficialCardCatalog()
    @Published private(set) var byID = ZhCardIndex.shared.cards
    private var started = false

    init() { Task { await loadIfNeeded() } }

    func apply(_ index: ZhCardIndex) {
        ZhCardIndex.install(index)
        byID.merge(index.cards) { _, primary in primary }
    }

    func loadIfNeeded() async {
        if started { return }
        started = true
        // The all-card feed already includes collectibles. It may fill holes, but
        // cannot replace a localized entry or discard a relationship on arrival.
        guard let url = URL(string: "https://api.hearthstonejson.com/v1/latest/zhCN/cards.json"),
              let (data, _) = try? await URLSession.shared.data(from:url),
              let all = try? JSONDecoder().decode([ArenaOfficialCard].self,from:data) else {
            started = false
            return
        }
        var merged = byID
        for c in all { merged[c.id] = merged[c.id]?.fillingGaps(c) ?? c }
        byID = merged
    }

    func name(_ id: String) -> String? {
        guard let name = byID[id]?.name, !name.isEmpty else { return nil }
        return name
    }
    func cost(_ id: String) -> Int? { byID[id]?.cost }
    func reference(_ id:String, fallback: RefCard? = nil) -> RefCard? {
        byID[id]?.reference(fallback) ?? fallback
    }
}
