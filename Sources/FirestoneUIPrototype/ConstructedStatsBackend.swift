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
    @Published var format = "所有模式"
    @Published var time = "所有时段的数据"
    @Published var rank = "所有分段"
    @Published var deck = "所有套牌"
    private let formatValue = ["标准模式": "Standard", "狂野模式": "Wild", "幻变模式": "Twist"]
    private let rankValue = ["所有分段": "All ranks", "青铜": "Bronze", "白银": "Silver", "黄金": "Gold", "白金": "Platinum", "钻石": "Diamond", "传说": "Legend", "无排名": "Unranked", "未知": "Unknown"]
    @Published var showAsPercent = false
    @Published var goingFirstOnly = false { didSet { if goingFirstOnly { coinOnly = false } } }
    @Published var coinOnly = false { didSet { if coinOnly { goingFirstOnly = false } } }
    @Published var isLoading = false

    @Published var games = [LocalGame]() { didSet { last = nil } }
    private var deckIDs:[String:String] {
        var labels = [String:String]()
        var seen = Set<String>()
        for game in games where seen.insert(game.deck.id).inserted {
            let name = game.deck.deckName
            var label = name, index = 1
            while labels[label] != nil { index += 1; label = name+" (v"+String(index)+")" }
            labels[label] = game.deck.id
        }
        return labels
    }
    var deckOptions:[String] { ["所有套牌"] + deckIDs.keys.sorted() }
    init() {
        LocalHistory.shared.$games.assign(to:&$games)
        if CommandLine.arguments.contains("--stats-matchups") { mode = .matchups }
        if CommandLine.arguments.contains("--stats-percent") { showAsPercent = true }
    }

    private var statDays: Int? { time == "过去7天" ? 7 : (time == "过去30天" ? 30 : nil) }
    private var statDeckID: String? {
        guard deck != "所有套牌" else { return nil }
        return deckIDs[deck] ?? "missing"
    }
    private var matchSummary: TrackerStatDatabase.TrackerMatchSummary? {
        TrackerStatDatabase.shared.filteredMatchSummary(
            mode: format == "所有模式" ? nil : (formatValue[format] ?? format), days: statDays,
            rank: rank == "所有分段" ? nil : (rankValue[rank] ?? rank), deckID: statDeckID)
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

    private var selectedGames:[LocalGame] {
        let id = statDeckID
        let mode = format == "所有模式" ? "All formats" : (formatValue[format] ?? format)
        let period = statDays.map { "Past \($0) days" } ?? time
        let bracket = rankValue[rank] ?? rank
        return games.filter { $0.won != nil && $0.matches(format:mode,time:period,rank:bracket,deckID:id) }
    }

    private func slices(_ key: (LocalGame) -> String) -> [ClassBreakdownSlice] {
        Dictionary(grouping:selectedGames,by:key).map { label, games in
            ClassBreakdownSlice(id:label,label:label,value:Double(games.count),colorHex:colorHex(label))
        }.sorted { $0.value > $1.value }
    }
    var playerBreakdown:[ClassBreakdownSlice] { slices { $0.deck.heroClass } }
    var opponentBreakdown:[ClassBreakdownSlice] { slices { $0.opponent } }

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

    private struct Selection:Equatable {
        let format, time, rank, deck: String
        let first, coin: Bool
    }
    private var last:Selection?
    private var matrix = [String:MatchupRecord]()
    func record(row:Int,column:Int) -> MatchupRecord? {
        let selection = Selection(format:format,time:time,rank:rank,deck:deck,first:goingFirstOnly,coin:coinOnly)
        if selection != last {
            last = selection
            let filtered = selectedGames.filter {
                (!goingFirstOnly || $0.first == true) && (!coinOnly || $0.first == false)
            }
            matrix = Dictionary(grouping:filtered,by:{ $0.deck.heroClass+"|"+$0.opponent }).mapValues {
                let totals = $0.totals
                return MatchupRecord(wins:totals.wins,losses:totals.losses)
            }
        }
        return matrix[classes[row].label+"|"+classes[column].label]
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
