import Foundation
import SwiftUI

struct MetaCardEntry: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
    let isLegendary: Bool
}

struct MetaDeckRow: Identifiable, Hashable, Codable {
    let id: String
    let heroClass: String
    let archetype: String
    let cost: Int
    let winrate: Double
    let games: Int
    let detail: MetaDeckDetail

    var winrateLabel: String { String(format: "%.1f%%", winrate) }
}

struct MetaDeckDetail: Hashable, Codable {
    let format: String
    let coreCards: [MetaCardEntry]
    let removedCards: [MetaCardEntry]
    let addedCards: [MetaCardEntry]
}

struct MetaDeckSnapshot: Decodable {
    let source: String
    let lastUpdated: String
    let dataPoints: Int
    let decks: [MetaDeckRow]
}

@MainActor
final class ConstructedMetaBackend: ObservableObject {
    @Published var rows: [MetaDeckRow] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var sourceLabel = ""
    @Published var format = "Standard"
    @Published var patch = "Last patch"
    @Published var rank = "Top 2000 legend"
    @Published var heroClass = "All classes"
    @Published var archetype = "All archetypes"
    @Published var minGames = "200 games"
    @Published var dust = "All dusts"
    @Published var conservativeWinrate = false

    let formatOptions = ["Standard", "Wild"]
    let minGamesOptions = ["200 games", "300 games", "400 games"]
    let dustOptions = ["All dusts", "≤ 5000 dust", "≤ 10000 dust", "≤ 20000 dust"]
    let patchOptions = ["Last patch", "Past 7 days", "Past 30 days"]
    let rankOptions = ["Top 2000 legend", "Top 500 legend", "Legend", "Diamond"]

    var heroClassOptions: [String] { ["All classes"] + Array(Set(rows.map { $0.heroClass })).sorted() }
    var archetypeOptions: [String] { ["All archetypes"] + Array(Set(rows.map { $0.archetype })).sorted() }

    var filteredRows: [MetaDeckRow] {
        rows.filter { row in
            (format == "All formats" || row.detail.format == format)
                && (heroClass == "All classes" || row.heroClass == heroClass)
                && (archetype == "All archetypes" || row.archetype == archetype)
                && row.games >= Self.minimumGames(for: minGames)
                && dustMatches(row.cost)
        }
        .sorted { conservativeWinrate ? $0.winrate < $1.winrate : $0.winrate > $1.winrate }
    }

    private func dustMatches(_ cost: Int) -> Bool {
        switch dust {
        case "≤ 5000 dust": return cost <= 5000
        case "≤ 10000 dust": return cost <= 10000
        case "≤ 20000 dust": return cost <= 20000
        default: return true
        }
    }

    private static func minimumGames(for label: String) -> Int {
        Int(label.split(separator: " ").first ?? "200") ?? 200
    }

    static let apiURLKey = "constructedMetaAPIURL"
    static var cacheURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("constructed_meta_cache.json") }

    func loadIfNeeded() async {
        guard rows.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            // Cached API snapshot first, then bundled snapshot.
            if let data = try? Data(contentsOf: Self.cacheURL),
               let snapshot = try? JSONDecoder().decode(MetaDeckSnapshot.self, from: data) {
                apply(snapshot, suffix: "cached")
                return
            }
            guard let url = Self.locateSnapshot() else { loadError = "meta_decks_live.json not found in app resources"; return }
            let snapshot = try JSONDecoder().decode(MetaDeckSnapshot.self, from: try Data(contentsOf: url))
            apply(snapshot, suffix: "")
            loadError = nil
        } catch { loadError = "Could not decode meta_decks_live.json: \(error.localizedDescription)" }
        startAutoRefreshIfConfigured()
    }

    private var autoTimer: Timer?
    private func startAutoRefreshIfConfigured() {
        let raw = (UserDefaults.standard.string(forKey: Self.apiURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        Task { await self.refreshFromAPI() }
        guard autoTimer == nil else { return }
        let t = Timer(timeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshFromAPI() }
        }
        RunLoop.main.add(t, forMode: .common)
        autoTimer = t
    }

    private func apply(_ snapshot: MetaDeckSnapshot, suffix: String) {
        rows = snapshot.decks
        sourceLabel = "Firestone official meta · \(snapshot.lastUpdated.prefix(10)) · \(snapshot.dataPoints.formatted()) data points" + (suffix.isEmpty ? "" : " · cached")
    }

    /// Optional HTTP(S) API: GET a MetaDeckSnapshot-shaped JSON
    /// (source,lastUpdated,dataPoints,decks[]). The URL is set in Settings → 数据.
    func refreshFromAPI() async {
        let raw = (UserDefaults.standard.string(forKey: Self.apiURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), let scheme = url.scheme, ["http","https"].contains(scheme) else {
            loadError = "未配置环境套牌 API URL"; return
        }
        do {
            var req = URLRequest(url: url); req.timeoutInterval = 60
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard code == 200 else { throw URLError(.badServerResponse) }
            let snapshot = try JSONDecoder().decode(MetaDeckSnapshot.self, from: data)
            try data.write(to: Self.cacheURL, options: .atomic)
            apply(snapshot, suffix: "api")
            loadError = nil
        } catch { loadError = "环境套牌 API: \(error.localizedDescription)" }
    }

    private static func locateSnapshot() -> URL? {
        let roots = FSResources.roots
        for root in roots {
            if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                while let url = e.nextObject() as? URL {
                    if url.lastPathComponent == "meta_decks_live.json" { return url }
                }
            }
        }
        return nil
    }
}
