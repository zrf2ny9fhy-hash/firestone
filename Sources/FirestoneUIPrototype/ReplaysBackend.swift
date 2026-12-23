import Combine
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
    var rankName: String? = nil
    var stars: Int? = nil
    var isFirst: Bool? = nil
    var arenaWins: Int? = nil
    var bgAfter: Int? = nil
    var bgDelta: Int? = nil
    var bgPlacement: Int? = nil
    var bgBoard: [String] = []
    var bgHero: String? = nil
    var playedAt: Date = .distantPast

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
    let gameModeOptions = ["All game modes", "Standard", "Wild", "Arena", "Battlegrounds", "Brawl"]
    @Published var records = [ReplayRecord]()
    private var subscriptions = Set<AnyCancellable>()

    init() {
        rebuild()
        LocalHistory.shared.$games.sink { [weak self] _ in self?.rebuild() }.store(in: &subscriptions)
        ArenaStore.shared.$book.sink { [weak self] _ in self?.rebuild() }.store(in: &subscriptions)
        BGStore.shared.$games.sink { [weak self] _ in self?.rebuild() }.store(in: &subscriptions)
    }

    private func rebuild() {
        var out = LocalHistory.shared.games.map(\.record)
        out += ArenaStore.shared.book.runs.filter { !$0.games.isEmpty }.map { run in
            var timeline = [ReplayTimelinePoint(id: 0, turn: "0", text: "Arena · \(run.heroClass) · \(run.wins)-\(run.losses)")]
            for (i, g) in run.games.enumerated() {
                timeline.append(.init(id: i + 1, turn: "", text: "\(g.opponent) · \(g.won == true ? "Win" : (g.won == false ? "Loss" : "Tie"))"))
            }
            let outcome: ReplayOutcome = run.finished ? (run.wins > run.losses ? .win : .loss) : .tie
            return ReplayRecord(id: "arena-" + run.id,
                dateGroup: run.created.formatted(.dateTime.month(.abbreviated).day().year()),
                outcome: outcome, gameMode: "Arena", region: "Local", playerClass: run.heroClass,
                opponentClass: "", opponent: "Arena", duration: "—", rankText: "\(run.wins) wins", placement: nil,
                timeline: timeline, arenaWins: run.wins, playedAt: run.created)
        }
        out += BGStore.shared.complete.map { g in
            let p = g.placement ?? 0
            let dur = g.duration > 0 ? String(format: "%d:%02d", g.duration / 60, g.duration % 60) : "—"
            let timeline = [ReplayTimelinePoint(id: 0, turn: "0", text: "\(g.hero) · placement \(p) · \(g.after ?? 0)"),
                            ReplayTimelinePoint(id: 1, turn: "\(g.rounds.count)", text: "\(g.placement ?? 0)th · Δ\(g.change ?? 0)")]
            return ReplayRecord(id: "bg-" + g.id,
                dateGroup: g.start.formatted(.dateTime.month(.abbreviated).day().year()),
                outcome: p == 1 ? .win : .loss, gameMode: "Battlegrounds", region: "Local",
                playerClass: g.hero, opponentClass: "", opponent: "", duration: dur,
                rankText: g.after.map(String.init) ?? "—", placement: "\(p)", timeline: timeline,
                bgAfter: g.after, bgDelta: g.change, bgPlacement: g.placement,
                bgBoard: g.last.map(\.card), bgHero: g.hero, playedAt: g.start)
        }
        records = out
    }

    var filteredRecords: [ReplayRecord] {
        records.filter { record in
            (region == "All regions" || record.region == region)
                && (gameMode == "All game modes" || record.gameMode == gameMode)
                && (heroQuery.isEmpty || record.playerClass.localizedCaseInsensitiveContains(heroQuery))
                && (opponentQuery.isEmpty || record.opponent.localizedCaseInsensitiveContains(opponentQuery) || record.opponentClass.localizedCaseInsensitiveContains(opponentQuery))
        }.sorted { $0.playedAt > $1.playedAt }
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
        let mode = type == "GT_RANKED" ? deck.format : type == "GT_CASUAL" ? "Casual" : "Friendly"
        var timeline = [ReplayTimelinePoint(id:0,turn:"0",text:deck.deckName+" · "+deck.format+" · "+progression)]
        for event in events {
            timeline.append(.init(id:timeline.count,turn:String(event.turn),
                text:(event.player == me ? "我方 " : "对方 ")+event.action+" "+event.card))
        }
        timeline.append(.init(id:timeline.count,turn:String(turns),text:result))
        return ReplayRecord(id:id,dateGroup:ended.formatted(.dateTime.month(.abbreviated).day().year()),
            outcome:won.map { $0 ? .win : .loss } ?? .tie,gameMode:mode,region:"Local",playerClass:deck.heroClass,
            opponentClass:opponent,opponent:opponent,duration:time,rankText:deck.format+" · "+progression,placement:nil,timeline:timeline,
            rankName: effectiveAfter?.rank ?? deck.rank, stars: currentStars, isFirst: first, playedAt: started)
    }
}
