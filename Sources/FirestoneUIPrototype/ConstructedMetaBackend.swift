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
    var deckCode:String? = nil

    var winrateLabel: String { String(format: "%.1f%%", winrate) }
}

struct MetaDeckDetail: Hashable, Codable {
    let format: String
    let coreCards: [MetaCardEntry]
    let removedCards: [MetaCardEntry]
    let addedCards: [MetaCardEntry]
}

struct MetaDeckSnapshot: Codable {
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
    @Published var format = "标准模式"
    @Published var patch = "最新补丁"
    @Published var rank = "传说前2000"
    @Published var heroClass = "所有职业"
    @Published var archetype = "所有类型"
    @Published var heroClasses: Set<String> = []     // multi-select (empty = all)
    @Published var archetypes: Set<String> = []      // multi-select (empty = all)
    @Published var minGames = "200 场对局"
    @Published var dust = "不限奥术之尘"
    @Published var conservativeWinrate = false

    let formatOptions = ["标准模式", "狂野模式"]
    let minGamesOptions = ["200 场对局", "300 场对局", "400 场对局"]
    let dustOptions = ["不限奥术之尘", "≤ 5000 奥术之尘", "≤ 10000 奥术之尘", "≤ 20000 奥术之尘"]
    let patchOptions = ["最新补丁", "过去 7 天", "过去 30 天"]
    let rankOptions = ["传说前2000", "传说前500", "传说", "钻石"]

    var heroClassOptions: [String] { ["所有职业"] + Array(Set(rows.map { $0.heroClass })).sorted() }
    var archetypeOptions: [String] { ["所有类型"] + Array(Set(rows.map { $0.archetype })).sorted() }

    var filteredRows: [MetaDeckRow] {
        let fmt = format == "标准模式" ? "Standard" : (format == "狂野模式" ? "Wild" : format)
        return rows.filter { row in
            (row.detail.format == fmt)
                && (heroClasses.isEmpty ? (heroClass == "所有职业" || row.heroClass == heroClass) : heroClasses.contains(row.heroClass))
                && (archetypes.isEmpty ? (archetype == "所有类型" || row.archetype == archetype) : archetypes.contains(row.archetype))
                && row.games >= Self.minimumGames(for: minGames)
                && dustMatches(row.cost)
        }
        .sorted { conservativeWinrate ? $0.winrate < $1.winrate : $0.winrate > $1.winrate }
    }

    private func dustMatches(_ cost: Int) -> Bool {
        switch dust {
        case "≤ 5000 奥术之尘": return cost <= 5000
        case "≤ 10000 奥术之尘": return cost <= 10000
        case "≤ 20000 奥术之尘": return cost <= 20000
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
        Task { await self.refreshFromFirestoneIfStale() }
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
        sourceLabel = "最近更新 \(snapshot.lastUpdated.prefix(10)) - 总对局数 \(snapshot.dataPoints.formatted())" + (suffix.isEmpty ? "" : " · cached")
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


private struct FirestoneMetaOverview: Decodable {
    let lastUpdated: String
    let dataPoints: Int
    let deckStats: [FirestoneMetaDeckStat]
}

private struct FirestoneMetaCardVariations: Decodable {
    let added: [String]?
    let removed: [String]?
}

private struct FirestoneMetaDeckStat: Decodable {
    let archetypeId: Int?
    let decklist: String?
    let format: String
    let playerClass: String
    let totalGames: Int
    let winrate: Double?
    let archetypeCoreCards: [String]?
    let cardVariations: FirestoneMetaCardVariations?
    let archetypeName: String?
}

extension ConstructedMetaBackend {
    @MainActor
    func refreshFromFirestoneIfStale() async {
        let key = "firestoneMetaRefreshDate"
        if let d = UserDefaults.standard.object(forKey: key) as? Date, Date().timeIntervalSince(d) < 6 * 3600 { return }
        await refreshFromFirestone()
    }

    @MainActor
    func refreshFromFirestone() async {
        var overviews: [FirestoneMetaOverview] = []
        for fmt in ["standard", "wild"] {
            guard let url = URL(string: "https://static.zerotoheroes.com/api/constructed/stats/decks/\(fmt)/legend/last-patch/overview-from-hourly.gz.json") else { continue }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let overview = try? JSONDecoder().decode(FirestoneMetaOverview.self, from: data) else { continue }
            overviews.append(overview)
        }
        guard !overviews.isEmpty else { return }
        var converted: [MetaDeckRow] = []
        for ov in overviews {
            let fmt = ov.deckStats.first?.format.lowercased() ?? ""
            var best: [Int: FirestoneMetaDeckStat] = [:]
            for st in ov.deckStats {
                let id = st.archetypeId ?? 0
                if let old = best[id], old.totalGames >= st.totalGames { continue }
                best[id] = st
            }
            let list = best.values.sorted { $0.totalGames > $1.totalGames }.prefix(20)
            for st in list {
                let core = (st.archetypeCoreCards ?? []).reduce(into: [String:Int]()) { $0[$1, default: 0] += 1 }
                let added = (st.cardVariations?.added ?? []).reduce(into: [String:Int]()) { $0[$1, default: 0] += 1 }
                let removed = (st.cardVariations?.removed ?? []).reduce(into: [String:Int]()) { $0[$1, default: 0] += 1 }
                func entries(_ counts: [String:Int]) -> [MetaCardEntry] {
                    counts.map { id, n in
                        let c = OfficialCardCatalog.shared.byID[id]
                        return MetaCardEntry(id: id, name: c?.name ?? id, cost: c?.cost ?? 0,
                                             count: n, isLegendary: c?.rarity?.uppercased() == "LEGENDARY")
                    }.sorted { $0.cost == $1.cost ? $0.name < $1.name : $0.cost < $1.cost }
                }
                let dustMap = ["COMMON":40,"RARE":100,"EPIC":400,"LEGENDARY":1600]
                var dust = 0
                for (id,n) in core.merging(added, uniquingKeysWith: +) {
                    let rarity = OfficialCardCatalog.shared.byID[id]?.rarity?.uppercased() ?? "COMMON"
                    dust += (dustMap[rarity] ?? 40) * n
                }
                let slug = st.archetypeName ?? "Archetype \(st.archetypeId ?? 0)"
                let pretty = slug.split(separator: "-").map { part -> String in
                    let p = part.lowercased()
                    if p == "dk" { return "DK" }
                    return p.prefix(1).uppercased() + p.dropFirst()
                }.joined(separator: " ")
                let hero: String
                switch st.playerClass.lowercased() {
                case "deathknight": hero = "Death Knight"
                case "demonhunter": hero = "Demon Hunter"
                default: hero = st.playerClass.prefix(1).uppercased() + st.playerClass.dropFirst().lowercased()
                }
                converted.append(MetaDeckRow(id: "fs-\(fmt)-\(st.archetypeId ?? 0)-\(st.decklist?.suffix(8) ?? "")",
                    heroClass: hero, archetype: pretty, cost: dust,
                    winrate: (st.winrate ?? 0) * 100, games: st.totalGames,
                    detail: MetaDeckDetail(format: st.format.lowercased() == "wild" ? "Wild" : "Standard",
                                           coreCards: entries(core), removedCards: entries(removed), addedCards: entries(added)),deckCode:st.decklist))
            }
        }
        guard !converted.isEmpty else { return }
        let snapshot = MetaDeckSnapshot(source: "Firestone constructed meta decks API (static.zerotoheroes.com)",
                                        lastUpdated: overviews.map(\.lastUpdated).max() ?? "",
                                        dataPoints: overviews.reduce(0) { $0 + $1.dataPoints }, decks: converted)
        apply(snapshot, suffix: "firestone-live")
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: Self.cacheURL, options: .atomic) }
        UserDefaults.standard.set(Date(), forKey: "firestoneMetaRefreshDate")
    }
}
