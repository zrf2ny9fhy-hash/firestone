import Foundation

// Populate only the scopes covered by written permission for this build.
// Choosing a source, contributing data, and an upstream grant are independent.
enum FirestoneAccess:Hashable {
    case constructed, arena, battlegrounds, brawl
    private static let granted:Set<Self> = []
    var enabled:Bool { Self.granted.contains(self) }
    static var available:Bool { !granted.isEmpty }
    static let pending = "Firestone 统计待授权"
    static func permits(_ url:URL) -> Bool {
        guard ["static.zerotoheroes.com","static.firestoneapp.com"].contains(url.host?.lowercased() ?? "") else { return true }
        let path = url.standardized.path.lowercased()+"/"
        if path.hasPrefix("/api/constructed/stats/") { return constructed.enabled }
        if path.hasPrefix("/api/arena/stats/") { return arena.enabled }
        if path.hasPrefix("/api/bgs/") { return battlegrounds.enabled }
        if path.hasPrefix("/api/tavern-brawl/") { return brawl.enabled }
        return true
    }
}
