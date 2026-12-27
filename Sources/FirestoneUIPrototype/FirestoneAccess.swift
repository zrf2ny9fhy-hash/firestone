import Foundation

// Written display grant for desktop and overlay aggregates only. Recheck on
// any upstream policy or Mac release change. No ingestion or training use.
enum FirestoneAccess:String,Hashable {
    case constructed, arena, battlegrounds, brawl, highWins, legendaryBuckets
    private static let granted:Set<Self> = [.constructed,.arena,.battlegrounds]
    static let modes:[Self] = [.arena,.constructed,.battlegrounds]
    var preferenceKey:String { "stats.source." + rawValue }
    var title:String {
        switch self {
        case .arena: return "竞技场"
        case .constructed: return "构筑"
        case .battlegrounds: return "酒馆战棋"
        default: return rawValue
        }
    }
    func allows(_ choice:StatsChoice) -> Bool {
        Self.granted.contains(self) && (choice == .auto || choice == .firestone)
    }
    func preference(in defaults:UserDefaults = .standard) -> StatsChoice {
        let saved = defaults.string(forKey:preferenceKey) ?? defaults.string(forKey:"stats.source")
        return saved.flatMap(StatsChoice.init(rawValue:)) ?? .auto
    }
    var enabled:Bool { allows(preference()) }
    static var available:Bool { !granted.isEmpty }
    static let pending = "未启用该项统计或不在展示授权范围内"

    static func permits(_ url:URL) -> Bool {
        guard ["static.zerotoheroes.com","static.firestoneapp.com"].contains(url.host?.lowercased() ?? "") else { return true }
        let path = url.standardized.path.lowercased()+"/"
        guard path.hasPrefix("/api/") else { return true }
        guard url.scheme=="https" else { return false }
        if path.hasPrefix("/api/constructed/stats/decks/") || (path.hasPrefix("/api/constructed/stats/archetypes/") && path.contains("/mulligan-")) { return constructed.enabled }
        if ["classes","draft","cards"].contains(where:{ path.hasPrefix("/api/arena/stats/"+$0+"/") }) { return arena.enabled }
        if path.hasPrefix("/api/bgs/hero-stats/") || path.hasPrefix("/api/bgs/duo/hero-stats/") { return battlegrounds.enabled }
        return false
    }
}
