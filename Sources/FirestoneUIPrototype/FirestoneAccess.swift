import Foundation

// Written display grant for desktop and overlay aggregates only. Recheck on
// any upstream policy or Mac release change. No ingestion or training use.
enum FirestoneAccess:Hashable {
    case constructed, arena, battlegrounds, brawl, highWins, legendaryBuckets
    private static let granted:Set<Self> = [.constructed,.arena,.battlegrounds]
    static var selected:Bool { UserDefaults.standard.string(forKey:"stats.source") == StatsChoice.firestone.rawValue }
    var enabled:Bool { Self.selected && Self.granted.contains(self) }
    static var available:Bool { !granted.isEmpty }
    static var pending:String { selected ? "此统计不在当前展示授权范围内" : "未启用此项 Firestone 统计" }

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
