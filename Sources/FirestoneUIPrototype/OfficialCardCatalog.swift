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
        if let url = FSResources.roots.map({ $0.appendingPathComponent("OfficialCardsZhCN.json") }).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
           let data = try? Data(contentsOf: url),
           let arr = try? JSONDecoder().decode([ArenaOfficialCard].self, from: data) {
            byID = Dictionary(uniqueKeysWithValues: arr.map { ($0.id, $0) })
        }
        Task { await loadIfNeeded() }
    }

    func loadIfNeeded() async {
        if started { return }
        started = true
        guard let url = URL(string: "https://api.hearthstonejson.com/v1/latest/zhCN/cards.collectible.json"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let arr = try? JSONDecoder().decode([ArenaOfficialCard].self, from: data) else {
            started = false
            return
        }
        byID = Dictionary(uniqueKeysWithValues: arr.map { ($0.id, $0) })
    }

    func name(_ id: String) -> String? { byID[id]?.name }
    func cost(_ id: String) -> Int? { byID[id]?.cost }
}
