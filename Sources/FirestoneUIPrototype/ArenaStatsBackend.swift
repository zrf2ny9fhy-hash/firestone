import Foundation
import SwiftUI
import Combine

struct ArenaClassStats: Identifiable, Hashable {
    let id: String
    let heroClass: String
    let runs: Int
    let winsPerRun: Double
    let gamesPlayed: Int
    let winrate: Double
    let winrateFirst: Double
    let winrateCoin: Double
    let timePlayedMinutes: Int

    var timeLabel: String {
        let h = timePlayedMinutes / 60, m = timePlayedMinutes % 60
        return String(format: "%d hours %02d min", h, m)
    }
    var winsPerRunLabel: String { String(format: "%.2f", winsPerRun) }
    var winrateLabel: String { gamesPlayed > 0 ? String(format: "%.2f%%", winrate) : "–" }
    var firstLabel: String { winrateFirst > 0 ? String(format: "%.2f%%", winrateFirst) : "–" }
    var coinLabel: String { winrateCoin > 0 ? String(format: "%.2f%%", winrateCoin) : "–" }
    var timeText: String { timePlayedMinutes > 0 ? timeLabel : "–" }
}

enum ArenaStatsSort: String {
    case heroClass, runs, winsPerRun, gamesPlayed, winrate, winrateFirst, winrateCoin, timePlayed
}

@MainActor
final class ArenaStatsBackend: ObservableObject {
    @Published var arenaType = "Underground Arena" { didSet { if subscription != nil { rebuild() } } }
    @Published var patchFilter = "Patch 37.2.2" { didSet { if subscription != nil { rebuild() } } }
    @Published var useClassIcons = true
    @Published var showAsPercent = false
    @Published var sort: ArenaStatsSort = .heroClass
    @Published var sortAscending = true
    @Published var isLoading = false

    @Published private(set) var rows: [ArenaClassStats] = []
    @Published private(set) var total = ArenaClassStats(id: "total", heroClass: "Total", runs: 0, winsPerRun: 0, gamesPlayed: 0, winrate: 0, winrateFirst: 0, winrateCoin: 0, timePlayedMinutes: 0)
    var leaderboardAverage: Double? = nil

    let arenaOptions = ["All Arena", "Underground Arena", "Arena", "Arena Legacy"]
    let patchOptions = ["All time", "Patch 37.2.2", "Current season", "Past 7 days", "Past 3 days"]
    let classOrder = ["Death Knight","Demon Hunter","Druid","Hunter","Mage","Paladin","Priest","Rogue","Shaman","Warlock","Warrior"]
    private var subscription: AnyCancellable?

    init(fixtures: Bool = false) {
        if fixtures {
            rows = MockArenaStatsData.rows; total = MockArenaStatsData.total; leaderboardAverage = 6.924
            return
        }
        rebuild()
        subscription = ArenaStore.shared.$book.sink { [weak self] book in self?.rebuild(book) }
    }

    func rebuild(_ snapshot:DraftBook? = nil) {
        let book = snapshot ?? ArenaStore.shared.book
        let now = Date()
        let iso = ISO8601DateFormatter()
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
        _ = iso
        rows = classOrder.map { c in
            let rs = chosen.filter { $0.heroClass == c }
            let games = rs.flatMap { $0.games }.filter { $0.won != nil }
            let wins = games.filter { $0.won == true }.count
            let n = games.count
            return ArenaClassStats(id: c, heroClass: c, runs: rs.count,
                winsPerRun: rs.isEmpty ? 0 : Double(wins) / Double(rs.count), gamesPlayed: n,
                winrate: n > 0 ? Double(wins) / Double(n) * 100 : 0, winrateFirst: 0, winrateCoin: 0, timePlayedMinutes: 0)
        }
        let chosenGames = chosen.flatMap { $0.games }.filter { $0.won != nil }
        let wins = chosenGames.filter { $0.won == true }.count
        total = ArenaClassStats(id: "total", heroClass: "Total", runs: chosen.count,
            winsPerRun: chosen.isEmpty ? 0 : Double(wins) / Double(chosen.count), gamesPlayed: chosenGames.count,
            winrate: chosenGames.isEmpty ? 0 : Double(wins) / Double(chosenGames.count) * 100,
            winrateFirst: 0, winrateCoin: 0, timePlayedMinutes: 0)
    }

    var sortedRows: [ArenaClassStats] {
        rows.sorted { a, b in
            let ascending: Bool
            let equal: Bool
            switch sort {
            case .heroClass:
                return sortAscending
                    ? a.heroClass.localizedCaseInsensitiveCompare(b.heroClass) == .orderedAscending
                    : a.heroClass.localizedCaseInsensitiveCompare(b.heroClass) == .orderedDescending
            case .runs: equal = a.runs == b.runs; ascending = a.runs < b.runs
            case .winsPerRun: equal = a.winsPerRun == b.winsPerRun; ascending = a.winsPerRun < b.winsPerRun
            case .gamesPlayed: equal = a.gamesPlayed == b.gamesPlayed; ascending = a.gamesPlayed < b.gamesPlayed
            case .winrate: equal = a.winrate == b.winrate; ascending = a.winrate < b.winrate
            case .winrateFirst: equal = a.winrateFirst == b.winrateFirst; ascending = a.winrateFirst < b.winrateFirst
            case .winrateCoin: equal = a.winrateCoin == b.winrateCoin; ascending = a.winrateCoin < b.winrateCoin
            case .timePlayed: equal = a.timePlayedMinutes == b.timePlayedMinutes; ascending = a.timePlayedMinutes < b.timePlayedMinutes
            }
            if equal { return a.heroClass.localizedCaseInsensitiveCompare(b.heroClass) == .orderedAscending }
            return sortAscending ? ascending : !ascending
        }
    }
    func sortBy(_ column: ArenaStatsSort) {
        if sort == column { sortAscending.toggle() }
        else { sort = column; sortAscending = column == .heroClass }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 90_000_000)
        isLoading = false
    }
}

enum MockArenaStatsData {
    static let rows: [ArenaClassStats] = [
        .init(id: "s1", heroClass: "Death Knight", runs: 26, winsPerRun: 8.58, gamesPlayed: 287, winrate: 77.70, winrateFirst: 83.56, winrateCoin: 72.14, timePlayedMinutes: 49 * 60 + 42),
        .init(id: "s2", heroClass: "Demon Hunter", runs: 11, winsPerRun: 7.09, gamesPlayed: 109, winrate: 71.56, winrateFirst: 80.36, winrateCoin: 62.26, timePlayedMinutes: 17 * 60 + 52),
        .init(id: "s3", heroClass: "Druid", runs: 25, winsPerRun: 5.68, gamesPlayed: 217, winrate: 65.44, winrateFirst: 70.59, winrateCoin: 61.40, timePlayedMinutes: 34 * 60 + 14),
        .init(id: "s4", heroClass: "Hunter", runs: 21, winsPerRun: 7.76, gamesPlayed: 225, winrate: 72.44, winrateFirst: 75.93, winrateCoin: 68.97, timePlayedMinutes: 33 * 60 + 26),
        .init(id: "s5", heroClass: "Mage", runs: 41, winsPerRun: 7.34, gamesPlayed: 414, winrate: 72.71, winrateFirst: 76.86, winrateCoin: 67.57, timePlayedMinutes: 80 * 60 + 54),
        .init(id: "s6", heroClass: "Paladin", runs: 16, winsPerRun: 8.38, gamesPlayed: 173, winrate: 77.46, winrateFirst: 84.27, winrateCoin: 70.24, timePlayedMinutes: 26 * 60 + 24),
        .init(id: "s7", heroClass: "Priest", runs: 35, winsPerRun: 6.60, gamesPlayed: 326, winrate: 70.86, winrateFirst: 76.05, winrateCoin: 65.41, timePlayedMinutes: 67 * 60 + 15),
        .init(id: "s8", heroClass: "Rogue", runs: 39, winsPerRun: 7.31, gamesPlayed: 390, winrate: 73.08, winrateFirst: 79.10, winrateCoin: 66.67, timePlayedMinutes: 70 * 60 + 7),
        .init(id: "s9", heroClass: "Shaman", runs: 22, winsPerRun: 8.23, gamesPlayed: 237, winrate: 76.37, winrateFirst: 75.00, winrateCoin: 76.98, timePlayedMinutes: 45 * 60 + 2),
        .init(id: "s10", heroClass: "Warlock", runs: 23, winsPerRun: 7.13, gamesPlayed: 225, winrate: 72.89, winrateFirst: 81.82, winrateCoin: 62.50, timePlayedMinutes: 37 * 60 + 29),
        .init(id: "s11", heroClass: "Warrior", runs: 23, winsPerRun: 6.74, gamesPlayed: 216, winrate: 71.76, winrateFirst: 83.04, winrateCoin: 59.62, timePlayedMinutes: 40 * 60 + 27)
    ]
    static let total = ArenaClassStats(id: "total", heroClass: "Total", runs: 282, winsPerRun: 7.29, gamesPlayed: 2819, winrate: 72.97, winrateFirst: 78.59, winrateCoin: 67.10, timePlayedMinutes: 502 * 60 + 57)
}
