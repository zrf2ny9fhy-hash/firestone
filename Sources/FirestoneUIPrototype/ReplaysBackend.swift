import Foundation
import SwiftUI

enum ReplayOutcome: String, Hashable {
    case win, loss
    var color: Color { self == .win ? FS.win : FS.loss }
}

struct ReplayTimelinePoint: Identifiable, Hashable {
    let id: Int
    let turn: String
    let text: String
}

struct ReplayRecord: Identifiable, Hashable {
    let id: String
    let dateGroup: String
    let outcome: ReplayOutcome
    let gameMode: String
    let region: String
    let playerClass: String
    let opponentClass: String
    let opponent: String
    let duration: String
    let rankText: String
    let placement: String?
    let timeline: [ReplayTimelinePoint]

    var isBattlegrounds: Bool { gameMode == "Battlegrounds" }
}

@MainActor
final class ReplaysBackend: ObservableObject {
    @Published var region = "All regions"
    @Published var gameMode = "All game modes"
    @Published var useClassIcons = true
    @Published var selectedReplayID = "r1"
    @Published var isLoading = false

    let regionOptions = ["All regions", "Europe", "Americas", "Asia", "China"]
    let gameModeOptions = ["All game modes", "Ranked", "Arena", "Battlegrounds"]
    let records: [ReplayRecord] = MockReplaysData.records

    var filteredRecords: [ReplayRecord] {
        records.filter { record in
            (region == "All regions" || record.region == region)
                && (gameMode == "All game modes" || record.gameMode == gameMode)
        }
    }

    var dateGroups: [(date: String, records: [ReplayRecord])] {
        var result: [(String, [ReplayRecord])] = []
        for record in filteredRecords {
            if let index = result.firstIndex(where: { $0.0 == record.dateGroup }) {
                result[index].1.append(record)
            } else {
                result.append((record.dateGroup, [record]))
            }
        }
        return result.map { (date: $0.0, records: $0.1) }
    }

    var selectedReplay: ReplayRecord {
        records.first { $0.id == selectedReplayID } ?? records[0]
    }

    func watch(_ record: ReplayRecord) { selectedReplayID = record.id }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--replay-id"), args.indices.contains(i + 1),
           records.contains(where: { $0.id == args[i + 1] }) {
            selectedReplayID = args[i + 1]
        }
        try? await Task.sleep(nanoseconds: 80_000_000)
        isLoading = false
    }
}

enum MockReplaysData {
    private static func timeline(_ opponentClass: String, _ opponent: String, wins: Bool) -> [ReplayTimelinePoint] {
        [
            .init(id: 0, turn: "Mulligan", text: "Both players finish the mulligan."),
            .init(id: 1, turn: "Turn 1", text: "You draw a card and take the first turn."),
            .init(id: 2, turn: "Turn 2", text: "\(opponent) plays a \(opponentClass) card."),
            .init(id: 3, turn: "Turn 3", text: "You answer with a minion and pass."),
            .init(id: 4, turn: "Turn 4", text: "\(opponent) trades into your board."),
            .init(id: 5, turn: "Turn 6", text: wins ? "You clear the board and take the lead." : "You fall behind on board."),
            .init(id: 6, turn: "Final", text: wins ? "Victory — the opponent concedes." : "Defeat — the opponent finishes the game.")
        ]
    }

    static let records: [ReplayRecord] = [
        .init(id: "r1", dateGroup: "Nov 10, 2023", outcome: .win, gameMode: "Ranked", region: "Europe", playerClass: "Death Knight", opponentClass: "Mage", opponent: "Sinah", duration: "9:04 min", rankText: "9", placement: nil, timeline: timeline("Mage", "Sinah", wins: true)),
        .init(id: "r2", dateGroup: "Nov 10, 2023", outcome: .win, gameMode: "Ranked", region: "Europe", playerClass: "Demon Hunter", opponentClass: "Shaman", opponent: "Zochi", duration: "11:57 min", rankText: "9", placement: nil, timeline: timeline("Shaman", "Zochi", wins: true)),
        .init(id: "r3", dateGroup: "Nov 10, 2023", outcome: .loss, gameMode: "Ranked", region: "Americas", playerClass: "Druid", opponentClass: "Warrior", opponent: "RenieHouR", duration: "6:03 min", rankText: "10", placement: nil, timeline: timeline("Warrior", "RenieHouR", wins: false)),
        .init(id: "r4", dateGroup: "Nov 10, 2023", outcome: .loss, gameMode: "Ranked", region: "Europe", playerClass: "Death Knight", opponentClass: "Priest", opponent: "Sinah", duration: "11:36 min", rankText: "10", placement: nil, timeline: timeline("Priest", "Sinah", wins: false)),
        .init(id: "r5", dateGroup: "Nov 10, 2023", outcome: .win, gameMode: "Ranked", region: "Asia", playerClass: "Warlock", opponentClass: "Mage", opponent: "Sinah", duration: "14:29 min", rankText: "10", placement: nil, timeline: timeline("Mage", "Sinah", wins: true)),
        .init(id: "r6", dateGroup: "Nov 10, 2023", outcome: .loss, gameMode: "Ranked", region: "Europe", playerClass: "Death Knight", opponentClass: "Rogue", opponent: "NaivePatron", duration: "8:24 min", rankText: "10", placement: nil, timeline: timeline("Rogue", "NaivePatron", wins: false)),
        .init(id: "r7", dateGroup: "Nov 09, 2023", outcome: .win, gameMode: "Arena", region: "Europe", playerClass: "Mage", opponentClass: "Mage", opponent: "MurlocRawr", duration: "0:08 min", rankText: "0-0", placement: nil, timeline: timeline("Mage", "MurlocRawr", wins: true)),
        .init(id: "r8", dateGroup: "Nov 09, 2023", outcome: .loss, gameMode: "Arena", region: "Europe", playerClass: "Mage", opponentClass: "Death Knight", opponent: "ObuszeK", duration: "13:14 min", rankText: "2-1", placement: nil, timeline: timeline("Death Knight", "ObuszeK", wins: false)),
        .init(id: "r9", dateGroup: "Nov 09, 2023", outcome: .loss, gameMode: "Arena", region: "Americas", playerClass: "Mage", opponentClass: "Shaman", opponent: "LuckyMole", duration: "13:25 min", rankText: "2-0", placement: nil, timeline: timeline("Shaman", "LuckyMole", wins: false)),
        .init(id: "r10", dateGroup: "Nov 09, 2023", outcome: .win, gameMode: "Arena", region: "Europe", playerClass: "Mage", opponentClass: "Rogue", opponent: "katkarapu", duration: "11:44 min", rankText: "1-0", placement: nil, timeline: timeline("Rogue", "katkarapu", wins: true)),
        .init(id: "r11", dateGroup: "Nov 09, 2023", outcome: .win, gameMode: "Arena", region: "Europe", playerClass: "Mage", opponentClass: "Priest", opponent: "Aron", duration: "9:28 min", rankText: "0-0", placement: nil, timeline: timeline("Priest", "Aron", wins: true)),
        .init(id: "r12", dateGroup: "Nov 09, 2023", outcome: .win, gameMode: "Battlegrounds", region: "Europe", playerClass: "Shaman", opponentClass: "Lobby", opponent: "Lobby", duration: "22:51 min", rankText: "2842", placement: "3rd", timeline: timeline("Lobby", "the lobby", wins: true))
    ]
}
