import Foundation
import SwiftUI

enum ReplayOutcome: String, Hashable {
    case win, loss, tie
    var color: Color { self == .win ? FS.win : (self == .tie ? FS.textDim : FS.loss) }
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
    @Published var heroQuery = ""
    @Published var opponentQuery = ""
    @Published var useClassIcons = true
    @Published var selectedReplayID = "r1"
    @Published var showingDetail = false
    @Published var isLoading = false

    let regionOptions = ["All regions", "Local"]
    let gameModeOptions = ["All game modes", "Ranked", "Casual", "Friendly", "Arena", "Battlegrounds", "Duels"]
    @Published var records = [ReplayRecord]()
    init() {
        LocalHistory.shared.$games.map { $0.map(\.record) }.assign(to:&$records)
    }

    var filteredRecords: [ReplayRecord] {
        records.filter { record in
            (region == "All regions" || record.region == region)
                && (gameMode == "All game modes" || record.gameMode == gameMode)
                && (heroQuery.isEmpty || record.playerClass.localizedCaseInsensitiveContains(heroQuery))
                && (opponentQuery.isEmpty || record.opponent.localizedCaseInsensitiveContains(opponentQuery) || record.opponentClass.localizedCaseInsensitiveContains(opponentQuery))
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
        records.first { $0.id == selectedReplayID } ?? records.first ?? ReplayRecord.empty
    }

    func watch(_ record: ReplayRecord) { selectedReplayID = record.id; showingDetail = true }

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

extension ReplayRecord {
    static let empty = ReplayRecord(id:"",dateGroup:"—",outcome:.tie,gameMode:"—",region:"Local",playerClass:"—",
        opponentClass:"—",opponent:"—",duration:"—",rankText:"—",placement:nil,timeline:[.init(id:0,turn:"—",text:"暂无本地对局")])
}

extension LocalGame {
    var record:ReplayRecord {
        let time = duration.map { String(format:"%d:%02d",$0/60,$0%60) } ?? "—"
        let mode = type == "GT_RANKED" ? "Ranked" : type == "GT_CASUAL" ? "Casual" : "Friendly"
        var timeline = [ReplayTimelinePoint(id:0,turn:"0",text:deck.deckName+" · "+deck.format+" · "+progression)]
        for event in events {
            timeline.append(.init(id:timeline.count,turn:String(event.turn),
                text:(event.player == me ? "我方 " : "对方 ")+event.action+" "+event.card))
        }
        timeline.append(.init(id:timeline.count,turn:String(turns),text:result))
        return ReplayRecord(id:id,dateGroup:ended.formatted(date:.numeric,time:.omitted),
            outcome:won.map { $0 ? .win : .loss } ?? .tie,gameMode:mode,region:"Local",playerClass:deck.heroClass,
            opponentClass:opponent,opponent:opponent,duration:time,rankText:deck.format+" · "+progression,placement:nil,timeline:timeline)
    }
}
