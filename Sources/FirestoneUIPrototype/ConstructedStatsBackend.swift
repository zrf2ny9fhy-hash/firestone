import Foundation
import SwiftUI

struct ClassBreakdownSlice: Identifiable, Hashable {
    let id: String
    let label: String
    let value: Double
    let colorHex: UInt32
}

enum ConstructedStatsMode: String, CaseIterable {
    case overview = "Overview"
    case matchups = "Matchups"
}

struct MatchupRecord: Hashable {
    let wins: Int
    let losses: Int
    var games: Int { wins + losses }
    var winrate: Double { games > 0 ? Double(wins) / Double(games) * 100 : 0 }
}

@MainActor
final class ConstructedStatsBackend: ObservableObject {
    @Published var mode: ConstructedStatsMode = .overview
    @Published var format = "All formats"
    @Published var time = "Past 30 days"
    @Published var rank = "All ranks"
    @Published var deck = "All decks"
    @Published var showAsPercent = false
    @Published var goingFirstOnly = false
    @Published var coinOnly = false
    @Published var isLoading = false

    init() {
        if CommandLine.arguments.contains("--stats-matchups") { mode = .matchups }
        if CommandLine.arguments.contains("--stats-percent") { showAsPercent = true }
    }

    private var statDays: Int? { time == "Past 7 days" ? 7 : (time == "Past 30 days" ? 30 : nil) }
    private var statDeckID: String? {
        guard deck != "All decks" else { return nil }
        return MyDecksStore.shared.loadOrSeed().first(where: { $0.deckName == deck })?.id
    }
    private var matchSummary: TrackerStatDatabase.TrackerMatchSummary? {
        TrackerStatDatabase.shared.filteredMatchSummary(
            mode: format == "All formats" ? nil : format, days: statDays,
            rank: rank == "All ranks" ? nil : rank, deckID: statDeckID)
    }
    var totalGames: Int { matchSummary?.games ?? 0 }
    var winrate: Double { matchSummary?.winrate ?? 0 }
    var totalTime: String {
        let sec = matchSummary?.totalSeconds ?? 0
        guard sec > 0 else { return "—" }
        return "\(sec / 3600) hours \((sec % 3600) / 60) min"
    }
    var turnsToWin: Double { matchSummary?.turnsToWin ?? 0 }
    var turnsToLose: Double { matchSummary?.turnsToLose ?? 0 }
    var winrateFirst: Double { matchSummary?.winrateFirst ?? 0 }
    var winrateCoin: Double { matchSummary?.winrateCoin ?? 0 }

    private static let classColorMap: [String: UInt32] = [
        "Death Knight": 0x6ec5c1, "Druid": 0x6b4428, "Hunter": 0x487a25, "Mage": 0x1c85c0,
        "Paladin": 0xd08c22, "Priest": 0x9fb0c7, "Rogue": 0x403d42, "Shaman": 0x264073,
        "Warlock": 0x7e2e83, "Warrior": 0xc84127, "Demon Hunter": 0x5c4c77, "Unknown": 0x777777
    ]
    private func colorHex(_ label: String) -> UInt32 { Self.classColorMap[label] ?? 0x888888 }

    var playerBreakdown: [ClassBreakdownSlice] {
        let counts = TrackerStatDatabase.shared.filteredDeckGameCounts(mode: format == "All formats" ? nil : format, days: statDays, rank: rank == "All ranks" ? nil : rank)
        let decks = MyDecksStore.shared.loadOrSeed()
        var byClass: [String: Int] = [:]
        for (id, n) in counts { let cls = decks.first(where: { $0.id == id })?.heroClass ?? "Unknown"; byClass[cls, default: 0] += n }
        return byClass.sorted { $0.value > $1.value }.map { .init(id: "p-" + $0.key, label: $0.key, value: Double($0.value), colorHex: colorHex($0.key)) }
    }

    var opponentBreakdown: [ClassBreakdownSlice] {
        let counts = TrackerStatDatabase.shared.filteredOpponentClassCounts(mode: format == "All formats" ? nil : format, days: statDays, rank: rank == "All ranks" ? nil : rank, deckID: statDeckID)
        return counts.sorted { $0.value > $1.value }.map { .init(id: "o-" + $0.key, label: $0.key, value: Double($0.value), colorHex: colorHex($0.key)) }
    }

    let classes: [ClassBreakdownSlice] = [
        .init(id: "c1", label: "Death Knight", value: 0, colorHex: 0x6ec5c1),
        .init(id: "c2", label: "Druid", value: 0, colorHex: 0x6b4428),
        .init(id: "c3", label: "Hunter", value: 0, colorHex: 0x487a25),
        .init(id: "c4", label: "Mage", value: 0, colorHex: 0x1c85c0),
        .init(id: "c5", label: "Paladin", value: 0, colorHex: 0xd08c22),
        .init(id: "c6", label: "Priest", value: 0, colorHex: 0x9fb0c7),
        .init(id: "c7", label: "Rogue", value: 0, colorHex: 0x403d42),
        .init(id: "c8", label: "Shaman", value: 0, colorHex: 0x264073),
        .init(id: "c9", label: "Warlock", value: 0, colorHex: 0x7e2e83),
        .init(id: "c10", label: "Warrior", value: 0, colorHex: 0xc84127),
        .init(id: "c11", label: "Demon Hunter", value: 0, colorHex: 0x5c4c77)
    ]

    private lazy var rawMatrix: [String: MatchupRecord] = {
        var result: [String: MatchupRecord] = [:]
        for i in classes.indices {
            for j in classes.indices {
                let total = (i * 7 + j * 3 + 2) % 5
                guard total > 0 else { continue }
                let wins = (i * 2 + j * 3 + 1) % (total + 1)
                result["\(i):\(j)"] = MatchupRecord(wins: wins, losses: total - wins)
            }
        }
        return result
    }()

    func record(row: Int, column: Int) -> MatchupRecord? {
        guard let base = rawMatrix["\(row):\(column)"] else { return nil }
        var wins = Double(base.wins), losses = Double(base.losses)
        if goingFirstOnly { wins *= 0.62; losses *= 0.39 }
        if coinOnly { wins *= 0.38; losses *= 0.61 }
        return MatchupRecord(wins: Int(wins.rounded()), losses: Int(losses.rounded()))
    }

    func cellLabel(_ record: MatchupRecord?) -> String {
        guard let record, record.games > 0 else { return "–" }
        if showAsPercent { return String(format: "%.0f%%", record.winrate) }
        return "\(record.wins) - \(record.losses)"
    }

    func rowTotal(_ row: Int) -> MatchupRecord {
        var wins = 0, losses = 0
        for column in classes.indices {
            if let record = record(row: row, column: column) { wins += record.wins; losses += record.losses }
        }
        return MatchupRecord(wins: wins, losses: losses)
    }

    func columnTotal(_ column: Int) -> MatchupRecord {
        var wins = 0, losses = 0
        for row in classes.indices {
            if let record = record(row: row, column: column) { wins += record.wins; losses += record.losses }
        }
        return MatchupRecord(wins: wins, losses: losses)
    }

    var grandTotal: MatchupRecord {
        (0..<classes.count).reduce(MatchupRecord(wins: 0, losses: 0)) { partial, row in
            let total = rowTotal(row)
            return MatchupRecord(wins: partial.wins + total.wins, losses: partial.losses + total.losses)
        }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 150_000_000)
        isLoading = false
    }
}
