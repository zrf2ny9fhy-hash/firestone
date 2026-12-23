import Foundation

/// Official zhCN HearthstoneJSON collectible card names, shared by overlay/guide name lookups.
/// Loaded once and published so cards missing from the local reference library resolve to names
/// like TIME_020t2 instead of showing raw card ids.
@MainActor
final class OfficialCardCatalog: ObservableObject {
    static let shared = OfficialCardCatalog()
    @Published private(set) var byID: [String: ArenaOfficialCard] = [:]
    private var started = false

    init() {
        var merged = [String: ArenaOfficialCard]()
        for name in ["OfficialAllCardsZhCN.json", "OfficialCardsZhCN.json"] {
            if let url = FSResources.roots.map({ $0.appendingPathComponent(name) }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
               let data = try? Data(contentsOf: url),
               let arr = try? JSONDecoder().decode([ArenaOfficialCard].self, from: data) {
                for c in arr { merged[c.id] = c }
            }
        }
        byID = merged
        Task { await loadIfNeeded() }
    }

    func loadIfNeeded() async {
        if started { return }
        started = true
        guard let collectibleURL = URL(string: "https://api.hearthstonejson.com/v1/latest/zhCN/cards.collectible.json"),
              let allURL = URL(string: "https://api.hearthstonejson.com/v1/latest/zhCN/cards.json"),
              let (collectibleData, _) = try? await URLSession.shared.data(from: collectibleURL),
              let (allData, _) = try? await URLSession.shared.data(from: allURL),
              let collectible = try? JSONDecoder().decode([ArenaOfficialCard].self, from: collectibleData),
              let all = try? JSONDecoder().decode([ArenaOfficialCard].self, from: allData) else {
            started = false
            return
        }
        var merged = [String: ArenaOfficialCard]()
        for c in all { merged[c.id] = c }
        for c in collectible { merged[c.id] = c }
        byID = merged
    }

    func name(_ id: String) -> String? { byID[id]?.name }
    func cost(_ id: String) -> Int? { byID[id]?.cost }
}
