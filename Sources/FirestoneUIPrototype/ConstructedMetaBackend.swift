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

    func loadIfNeeded() async {
        guard rows.isEmpty, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        guard let url = Self.locateSnapshot() else { loadError = "meta_decks_live.json not found in app resources"; return }
        do {
            let snapshot = try JSONDecoder().decode(MetaDeckSnapshot.self, from: try Data(contentsOf: url))
            rows = snapshot.decks
            sourceLabel = "Firestone official meta · \(snapshot.lastUpdated.prefix(10)) · \(snapshot.dataPoints.formatted()) data points"
            loadError = nil
        } catch { loadError = "Could not decode meta_decks_live.json: \(error.localizedDescription)" }
    }

    private static func locateSnapshot() -> URL? {
        let roots = [Bundle.main.resourceURL, Bundle.module.resourceURL].compactMap { $0 }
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
