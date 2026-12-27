import Foundation
import SwiftUI
import Combine

struct ArenaTierClassRow: Identifiable, Hashable {
    let id: String
    let heroClass: String
    let winrate: Double
    let games: Int
    struct Matchup: Hashable {
        let name: String
        let winrate: Double
        let games: Int
    }
    var tier: String
    let winsProfile: [Double]
    var counts: [Double] = []
    var matchups: [Matchup] = []
    var howToPlay: String? = nil

    var winrateLabel: String { games > 0 ? String(format: "%.1f%%", winrate) : "–" }
}

@MainActor
final class ArenaTierListBackend: ObservableObject {
    @Published var arenaType = "Underground Arena" { didSet { if subscription != nil { rebuild() } } }
    @Published var patchFilter = "最近补丁" { didSet { if subscription != nil { rebuild() } } }
    @Published var useClassIcons = true
    @Published var isLoading = false
    @Published private(set) var rows: [ArenaTierClassRow] = []
    @Published private(set) var totalGames = 0

    var arenaOptions: [String] { community ? ["All Arena","Underground Arena","Arena"] : ["All Arena", "Underground Arena", "Arena"] }
    var patchOptions: [String] { community ? ["最近补丁","Current season","Past 20 days","Past 7 days","Past 3 days"] : ArenaCommunity.localPeriods }
    let classOrder = ["Death Knight","Demon Hunter","Druid","Hunter","Mage","Paladin","Priest","Rogue","Shaman","Warlock","Warrior"]
    private var subscription: AnyCancellable?

    init(fixtures: Bool = false) {
        if fixtures { rows = MockArenaTierData.rows; totalGames = 553255; return }
        community = FirestoneAccess.arena.enabled
        if !community { patchFilter = "All time" }
        subscription = ArenaStore.shared.$book.sink { [weak self] book in self?.rebuild(book) }
    }

    func rebuild(_ snapshot:DraftBook? = nil) {
        guard !community else { return }
        let book = snapshot ?? ArenaStore.shared.book
        let now = Date()
        let chosen = book.runs.filter { r in
            let modeOK = arenaType == "All Arena" || (arenaType == "Underground Arena" ? r.mode == "Underground" : r.mode == arenaType)
            let age = Int(now.timeIntervalSince(r.created) / 86400)
            let patchOK: Bool
            if patchFilter == "All time" { patchOK = true }
            else if patchFilter == "Current season" { patchOK = !book.season.isEmpty && r.season == book.season }
            else if patchFilter == "Past 7 days" { patchOK = age <= 7 }
            else if patchFilter == "Past 3 days" { patchOK = age <= 3 }
            else { patchOK = r.patch == patchFilter }
            return modeOK && patchOK
        }
        totalGames = chosen.reduce(0) { $0 + $1.games.filter { $0.won != nil }.count }
        var base: [ArenaTierClassRow] = classOrder.map { c in
            let rs = chosen.filter { $0.heroClass == c }
            let gs = rs.flatMap { $0.games }.filter { $0.won != nil }
            let wins = gs.filter { $0.won == true }.count
            var profile = [Double](repeating: 0, count: 13)
            for r in rs where r.wins >= 0 && r.wins <= 12 { profile[r.wins] += 1 }
            return ArenaTierClassRow(id: c, heroClass: c, winrate: gs.isEmpty ? 0 : Double(wins) / Double(gs.count) * 100,
                                     games: gs.count, tier: "Tier C", winsProfile: profile)
        }
        base.removeAll { $0.games == 0 }
        let order = base.enumerated().sorted { ($0.element.winrate, $0.element.heroClass) > ($1.element.winrate, $1.element.heroClass) }
        var map = [String: String]()
        for (i, item) in order.enumerated() {
            let t: String = i < max(1, base.count / 4) ? "Tier A" : (i < max(1, base.count / 2) ? "Tier B" : "Tier C")
            map[item.element.heroClass] = t
        }
        for i in base.indices { base[i] = ArenaTierClassRow(id: base[i].id, heroClass: base[i].heroClass, winrate: base[i].winrate, games: base[i].games, tier: map[base[i].heroClass] ?? "Tier C", winsProfile: base[i].winsProfile) }
        rows = base.sorted { $0.winrate > $1.winrate }
    }

    var tiers: [(name: String, rows: [ArenaTierClassRow])] {
        ["Tier S", "Tier A", "Tier B", "Tier C", "Tier D", "Tier E"].compactMap { tier in
            let filtered = rows.filter { $0.tier == tier }
            return filtered.isEmpty ? nil : (tier, filtered)
        }
    }

    @Published var community = false {
        didSet {
            if arenaType == "Arena Legacy" { arenaType = "All Arena" }
            if !patchOptions.contains(patchFilter) { patchFilter = community ? "最近补丁" : "All time" }
            totalGames = 0
            rows = []
            updated = ""
            status = ""
            if !community { rebuild() }
        }
    }
    @Published var status = ""
    @Published var updated = ""
    private var request = UUID()
    var key: String { community ? ArenaCommunity.path(mode:arenaType,patch:patchFilter) : "local" }
    func loadIfNeeded(refresh:Bool = false) async {
        let ticket = UUID()
        request = ticket
        guard community else { isLoading = false; return }
        guard FirestoneAccess.arena.enabled else { status = FirestoneAccess.pending; return }
        let filter = key
        isLoading = true
        status = ""
        updated = ""
        rows = []
        totalGames = 0
        defer { if request == ticket { isLoading = false } }
        do {
            let (batch,stale) = try await ArenaCommunity.fetch(ArenaCommunity.Classes.self,path:"classes/"+filter,refresh:refresh)
            guard request == ticket, key == filter, !Task.isCancelled else { return }
            rows = batch.ranked()
            totalGames = rows.reduce(0) { $0 + $1.games }
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions.insert(.withFractionalSeconds)
            updated = fmt.date(from:batch.lastUpdated)?.formatted(date:.abbreviated,time:.shortened) ?? String(batch.lastUpdated.prefix(10))
            if stale { status = "更新失败，显示缓存" }
        } catch {
            guard request == ticket, key == filter, !Task.isCancelled else { return }
            community = false
            status = "Firestone 暂不可用，已回退本机"
        }
    }
}

enum MockArenaTierData {
    private static func profile(scale: Double) -> [Double] { [2, 3, 3, 4, 5, 5, 6, 7, 8, 9, 10, 11, 12].map { Double($0) * scale } }
    static let rows: [ArenaTierClassRow] = [
        .init(id: "t1", heroClass: "Warlock", winrate: 59.1, games: 70546, tier: "Tier A", winsProfile: profile(scale: 1.30)),
        .init(id: "t2", heroClass: "Rogue", winrate: 57.8, games: 133489, tier: "Tier A", winsProfile: profile(scale: 1.22)),
        .init(id: "t3", heroClass: "Hunter", winrate: 57.0, games: 26115, tier: "Tier B", winsProfile: profile(scale: 1.17)),
        .init(id: "t4", heroClass: "Shaman", winrate: 56.8, games: 64065, tier: "Tier B", winsProfile: profile(scale: 1.16)),
        .init(id: "t5", heroClass: "Death Knight", winrate: 54.6, games: 34087, tier: "Tier B", winsProfile: profile(scale: 1.10)),
        .init(id: "t6", heroClass: "Warrior", winrate: 54.4, games: 39802, tier: "Tier C", winsProfile: profile(scale: 1.07)),
        .init(id: "t7", heroClass: "Druid", winrate: 53.4, games: 32432, tier: "Tier C", winsProfile: profile(scale: 1.03)),
        .init(id: "t8", heroClass: "Mage", winrate: 53.1, games: 54367, tier: "Tier C", winsProfile: profile(scale: 1.01)),
        .init(id: "t9", heroClass: "Paladin", winrate: 52.4, games: 42310, tier: "Tier C", winsProfile: profile(scale: 0.98)),
        .init(id: "t10", heroClass: "Priest", winrate: 51.9, games: 40218, tier: "Tier C", winsProfile: profile(scale: 0.96)),
        .init(id: "t11", heroClass: "Demon Hunter", winrate: 51.6, games: 30111, tier: "Tier C", winsProfile: profile(scale: 0.95))
    ]
}
