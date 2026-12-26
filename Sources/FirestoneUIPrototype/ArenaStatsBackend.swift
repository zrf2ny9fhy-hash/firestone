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

    var firstSamples = 0
    var coinSamples = 0
    var measuredSeconds: Int?

    var timeLabel: String {
        let h = timePlayedMinutes / 60, m = timePlayedMinutes % 60
        return String(format: "%d hours %02d min", h, m)
    }
    var winsPerRunLabel: String { String(format: "%.2f", winsPerRun) }
    var winrateLabel: String { gamesPlayed > 0 ? String(format: "%.2f%%", winrate) : "–" }
    var firstLabel: String { firstSamples > 0 || winrateFirst > 0 ? String(format: "%.2f%%", winrateFirst) : "–" }
    var coinLabel: String { coinSamples > 0 || winrateCoin > 0 ? String(format: "%.2f%%", winrateCoin) : "–" }
    var timeText: String {
        if let seconds = measuredSeconds { return String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60) }
        return timePlayedMinutes > 0 ? timeLabel : "–"
    }
}

enum ArenaStatsSort: String {
    case heroClass, runs, winsPerRun, gamesPlayed, winrate, winrateFirst, winrateCoin, timePlayed
}

@MainActor
final class ArenaStatsBackend: ObservableObject {
    @Published var arenaType = "Underground Arena" { didSet { if subscription != nil { rebuild() } } }
    @Published var patchFilter = "All time" { didSet { if subscription != nil { rebuild() } } }
    @Published var useClassIcons = true
    @Published var showAsPercent = false
    @Published var sort: ArenaStatsSort = .heroClass
    @Published var sortAscending = true
    @Published var isLoading = false

    @Published private(set) var rows: [ArenaClassStats] = []
    @Published private(set) var total = ArenaClassStats(id: "total", heroClass: "Total", runs: 0, winsPerRun: 0, gamesPlayed: 0, winrate: 0, winrateFirst: 0, winrateCoin: 0, timePlayedMinutes: 0)
    var leaderboardAverage: Double? = nil

    let arenaOptions = ["All Arena", "Underground Arena", "Arena"]
    var patchOptions:[String] { ArenaCommunity.localPeriods }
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
        func summarize(_ runs:[DraftRun],_ name:String) -> ArenaClassStats {
            let all = runs.flatMap(\.games)
            let games = all.filter { $0.won != nil }
            let first = games.filter { $0.wentFirst == true }
            let coin = games.filter { $0.wentFirst == false }
            let seconds = all.compactMap(\.durationSeconds)
            let wins = games.filter { $0.won == true }.count
            func rate(_ sample:[ArenaOutcome]) -> Double {
                ArenaCommunity.rate(sample.filter { $0.won == true }.count,sample.count) ?? 0
            }
            let duration = seconds.reduce(0,+)
            return ArenaClassStats(id:name,heroClass:name,runs:runs.count,
                winsPerRun:runs.isEmpty ? 0 : Double(wins)/Double(runs.count),
                gamesPlayed:games.count,winrate:rate(games),winrateFirst:rate(first),winrateCoin:rate(coin),
                timePlayedMinutes:duration/60,firstSamples:first.count,coinSamples:coin.count,
                measuredSeconds:seconds.isEmpty ? nil : duration)
        }
        rows = classOrder.map { name in summarize(chosen.filter { $0.heroClass == name },name) }
        total = summarize(chosen,"Total")
    }

    var sortedRows: [ArenaClassStats] {
        let sort = self.sort
        return rows.sorted { a, b in
            func measured(_ row:ArenaClassStats) -> Double? {
                switch sort {
                case .winrateFirst: return row.firstLabel == "–" ? nil : row.winrateFirst
                case .winrateCoin: return row.coinLabel == "–" ? nil : row.winrateCoin
                case .timePlayed: return row.timeText == "–" ? nil : Double(row.measuredSeconds ?? row.timePlayedMinutes * 60)
                case .winrate: return row.gamesPlayed > 0 ? row.winrate : nil
                case .winsPerRun: return row.runs > 0 ? row.winsPerRun : nil
                default: return nil
                }
            }
            if [.winrateFirst,.winrateCoin,.timePlayed,.winrate,.winsPerRun].contains(sort) {
                let left = measured(a), right = measured(b)
                if left == right { return a.heroClass < b.heroClass }
                guard let left else { return false }
                guard let right else { return true }
                return sortAscending ? left < right : left > right
            }
            switch sort {
            case .runs where a.runs != b.runs: return sortAscending ? a.runs < b.runs : a.runs > b.runs
            case .gamesPlayed where a.gamesPlayed != b.gamesPlayed: return sortAscending ? a.gamesPlayed < b.gamesPlayed : a.gamesPlayed > b.gamesPlayed
            case .heroClass where !sortAscending: return a.heroClass > b.heroClass
            default: return a.heroClass < b.heroClass
            }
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
