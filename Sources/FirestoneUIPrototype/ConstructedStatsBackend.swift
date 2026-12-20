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
    private var statTotals: TrackerStatTotals? {
        TrackerStatDatabase.shared.filteredOverallTotals(
            mode: format == "All formats" ? nil : format,
            days: statDays,
            rank: rank == "All ranks" ? nil : rank,
            deckID: statDeckID)
    }
    /// Filtered against actual match_results using the visible Format/Time/Rank/Deck selectors.
    var totalGames: Int { statTotals?.games ?? 0 }
    var winrate: Double { statTotals?.winRate ?? 0 }
    // No duration / turn / first-player fields have been recorded yet, so don't show fake numbers.
    var totalTime: String { "—" }
    var turnsToWin: Double { 0 }
    var turnsToLose: Double { 0 }
    var winrateFirst: Double { 0 }
    var winrateCoin: Double { 0 }

    let playerBreakdown: [ClassBreakdownSlice] = [
        .init(id: "p-dk", label: "Death Knight", value: 20, colorHex: 0x6ec5c1),
        .init(id: "p-druid", label: "Druid", value: 10, colorHex: 0x6b4428),
        .init(id: "p-paladin", label: "Paladin", value: 40, colorHex: 0xd08c22),
        .init(id: "p-shaman", label: "Shaman", value: 5, colorHex: 0x244679),
        .init(id: "p-mage", label: "Mage", value: 25, colorHex: 0x2487c7)
    ]

    let opponentBreakdown: [ClassBreakdownSlice] = [
        .init(id: "o-dk", label: "Death Knight", value: 8, colorHex: 0x6ec5c1),
        .init(id: "o-rogue", label: "Rogue", value: 92, colorHex: 0x403d42),
        .init(id: "o-druid", label: "Druid", value: 36, colorHex: 0x543420),
        .init(id: "o-hunter", label: "Hunter", value: 107, colorHex: 0x487a25),
        .init(id: "o-paladin", label: "Paladin", value: 58, colorHex: 0xd08c22),
        .init(id: "o-warrior", label: "Warrior", value: 46, colorHex: 0xc84127),
        .init(id: "o-warlock", label: "Warlock", value: 54, colorHex: 0x7e2e83),
        .init(id: "o-shaman", label: "Shaman", value: 36, colorHex: 0x264073),
        .init(id: "o-mage", label: "Mage", value: 82, colorHex: 0x1c85c0),
        .init(id: "o-priest", label: "Priest", value: 30, colorHex: 0x9fb0c7)
    ]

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
