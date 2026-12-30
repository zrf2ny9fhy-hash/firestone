import Combine
import Foundation
import SwiftUI

enum ReplayOutcome: String, Hashable {
    case win, loss, tie
    var color: Color { self == .win ? FS.win : (self == .tie ? FS.textDim : FS.loss) }
    var shortLabel:String {
        switch self {
        case .win: return "胜"
        case .loss: return "负"
        case .tie: return "平"
        }
    }
    var label:String {
        switch self {
        case .win: return "胜利"
        case .loss: return "失败"
        case .tie: return "平局"
        }
    }
    static func result(_ won:Bool?) -> Self { won.map { $0 ? .win : .loss } ?? .tie }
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
    var arenaRunID: String? = nil
    var arenaGameKey: String? = nil
    var bgBefore: Int? = nil
    var bgAfter: Int? = nil
    var bgDelta: Int? = nil
    var bgPlacement: Int? = nil
    var bgGameID: String? = nil
    var bgHero: String? = nil
    var variant: String? = nil
    var opponentAliases: [String] = []
    var playedAt: Date = .distantPast

    var isBattlegrounds: Bool { gameMode == "Battlegrounds" }
}

@MainActor
final class ReplaysBackend: ObservableObject {
    @Published var region = "All regions"
    @Published var gameMode = "All game modes"
    @Published var heroQuery = ""
    @Published var opponentQuery = ""
    @Published var useClassIcons = UserDefaults.standard.bool(forKey:"replays.useClassIcons") {
        didSet { UserDefaults.standard.set(useClassIcons,forKey:"replays.useClassIcons") }
    }
    @Published var selectedReplayID = "r1"
    @Published var showingDetail = false
    @Published var isLoading = false

    let regionOptions = ["All regions", "Local"]
    let gameModeOptions = ["All game modes", "Battlegrounds", "Battlegrounds Solo", "Battlegrounds Private",
        "Battlegrounds Duos", "Ranked", "Standard", "Wild", "Classic", "Twist", "Casual", "Friendly",
        "Arena", "Arena Normal", "Arena Underground", "Brawl"]
    @Published var records = [ReplayRecord]()
    private var subscriptions = Set<AnyCancellable>()

    init() {
        let arena = ArenaStore.shared.$book.map(\.runs).removeDuplicates().map(ReplayRecord.arenaGames)
        Publishers.CombineLatest3(LocalHistory.shared.$games, arena,
                                   BGStore.shared.$games.map { $0.filter(\.hasResult) }.removeDuplicates())
            .sink { [weak self] local,arena,completed in
                self?.rebuild(local:local,arena:arena,completed:completed)
            }.store(in:&subscriptions)
    }

    private func rebuild(local:[LocalGame],arena:[ReplayRecord],completed:[BGGame]) {
        var out = (local + LocalHistory.shared.brawls).map(\.record)
        out += arena
        out += completed.map { g in
            let p = g.placement ?? 0
            let dur = g.duration > 0 ? String(format: "%d:%02d", g.duration / 60, g.duration % 60) : "—"
            let before = g.ratingBefore.map(String.init) ?? "–"
            let after = g.ratingAfter.map(String.init) ?? "–"
            let timeline = [ReplayTimelinePoint(id:0,turn:"0",text:"\(g.hero) · \(g.placementLabel) · \(before) → \(after)"),
                            ReplayTimelinePoint(id:1,turn:String(g.lastTurn ?? g.rounds.count),text:bgDelta(g.change)+" Rating")]
            return ReplayRecord(id: "bg-" + g.id,
                dateGroup: g.start.formatted(.dateTime.month(.abbreviated).day().year().locale(Locale(identifier:"en_US"))),
                outcome: g.change.map { $0 == 0 ? .tie : ($0 > 0 ? .win : .loss) } ?? (p == 0 ? .tie : p <= (g.duos ? 2 : 4) ? .win : .loss), gameMode: "Battlegrounds", region: "Local",
                playerClass: g.hero, opponentClass: "", opponent: "", duration: dur,
                rankText: before+" → "+after, placement: g.placement.map(String.init) ?? "–", timeline: timeline,
                bgBefore: g.ratingBefore, bgAfter: g.ratingAfter, bgDelta: g.change, bgPlacement: g.placement,
                bgGameID: g.id, bgHero: g.hero, variant: g.replayVariant,
                opponentAliases: g.players.filter { $0.id != g.me }.flatMap { [$0.hero,BGTavernCard.bundled[$0.hero]?.name ?? ""] }, playedAt: g.start)
        }
        records = out
    }

    // The sidebar has its own rolling week, even across the Replays page's month boundary.
    func recentConstructed(asOf now: Date = Date()) -> [ReplayRecord] {
        guard let start = Calendar.current.date(byAdding:.day,value:-7,to:now) else { return [] }
        return visibleRecords(since:start) {
            $0.playedAt <= now && !$0.isBattlegrounds && $0.gameMode != "Arena" && $0.gameMode != "Brawl"
        }
    }

    private func visibleRecords(since cutoff: Date?, matching included:(ReplayRecord) -> Bool) -> [ReplayRecord] {
        let prefs = SettingsCenterBackend.shared
        let bots = prefs.flag("replaysHideGamesVsAi",false) ? Set(LocalHistory.shared.games.filter { ["GT_VS_AI","GT_PRACTICE"].contains($0.type) }.map(\.id)) : []
        return records.filter { record in
            (cutoff == nil || record.playedAt >= cutoff!) && !bots.contains(record.id) &&
            included(record)
        }.sorted { $0.playedAt > $1.playedAt }
    }

    var filteredRecords: [ReplayRecord] {
        let heroQuery = self.heroQuery.trimmingCharacters(in:.whitespacesAndNewlines)
        let opponentQuery = self.opponentQuery.trimmingCharacters(in:.whitespacesAndNewlines)
        let period = SettingsCenterBackend.shared.choices["replaysLoadPeriod"] ?? ""
        let days = ["最近7天内":7,"最近30天内":30,"最近100天内":100][period]
        let now = Date()
        let cutoff = period == "本月" ? Calendar.current.dateInterval(of:.month, for:now)?.start :
            days.flatMap { Calendar.current.date(byAdding:.day,value: -$0,to:now) }
        return visibleRecords(since:cutoff) { record in
            (region == "All regions" || record.region == region)
                && (gameMode == "All game modes" || record.gameMode == gameMode || record.variant == gameMode ||
                    (gameMode == "Ranked" && ["Standard","Wild","Classic","Twist"].contains(record.gameMode)))
                && (heroQuery.isEmpty || record.playerClass.localizedCaseInsensitiveContains(heroQuery) || arenaClassZh(record.playerClass).localizedCaseInsensitiveContains(heroQuery) || (record.bgHero.flatMap { BGTavernCard.bundled[$0]?.name }?.localizedCaseInsensitiveContains(heroQuery) == true))
                && (opponentQuery.isEmpty || record.opponent.localizedCaseInsensitiveContains(opponentQuery) || record.opponentClass.localizedCaseInsensitiveContains(opponentQuery)
                    || arenaClassZh(record.opponentClass).localizedCaseInsensitiveContains(opponentQuery)
                    || record.opponentAliases.contains { $0.localizedCaseInsensitiveContains(opponentQuery) })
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

    func openLocal(_ url:URL) -> Bool {
        guard url.scheme == "firestone", let host = url.host, ["replay","bg"].contains(host),
              let id = url.pathComponents.last,
              let record = records.first(where: { $0.id == (host == "bg" ? "bg-"+id : id) }) else { return false }
        watch(record)
        return true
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
    // One row per recorded match. Retain the old run URL for the first
    // game, which is also where the high-wins page opens a run.
    static func arenaGames(_ runs:[DraftRun]) -> [ReplayRecord] {
        var sessions = [String:Date]()
        func start(_ key:String, fallback:Date) -> Date {
            guard let split = key.lastIndex(of:"-") else { return fallback }
            let folder = String(key[..<split])
            let stamp = String(key[key.index(after:split)...])
            guard let session = sessions[folder] ?? LiveFeed.date(URL(fileURLWithPath:folder)),
                  let seconds = LiveDeckLog.seconds(stamp), (0..<86400).contains(seconds) else { return fallback }
            sessions[folder] = session
            let calendar = Calendar.current
            let time = calendar.startOfDay(for:session).addingTimeInterval(seconds)
            return time < session ? calendar.date(byAdding:.day,value:1,to:time) ?? fallback : time
        }
        var rows = [ReplayRecord]()
        for run in runs where !run.games.isEmpty {
            let underground = run.mode == "Underground"
            let mode = underground ? "地下竞技场" : "竞技场"
            let hero = run.replayHeroClass
            let wins = run.wins
            for (i,match) in run.replayMatches.enumerated() {
                let game = run.games[i]
                let date = start(game.key,fallback:run.created)
                let outcome = ReplayOutcome.result(game.won)
                let title = "\(arenaClassZh(match.opponentClass)) · 第\(i+1)场"
                let id = i == 0 ? "arena-"+run.id : "arenaGame-"+run.id+"-"+game.key
                let duration = game.durationSeconds.map { String(format:"%d:%02d",$0/60,$0%60) } ?? "—"
                rows.append(ReplayRecord(id:id,
                    dateGroup:date.formatted(.dateTime.month(.abbreviated).day().year().locale(Locale(identifier:"en_US"))),
                    outcome:outcome,gameMode:"Arena",region:"Local",playerClass:hero,
                    opponentClass:match.opponentClass,opponent:title,duration:duration,
                    rankText:"\(mode) · 赛前 \(match.scoreBefore) · 本轮 \(wins) 胜",placement:nil,
                    timeline:[.init(id:0,turn:"",text:title+" · "+outcome.label)],
                    isFirst:game.wentFirst,arenaWins:wins,arenaRunID:run.id,arenaGameKey:game.key,
                    variant:underground ? "Arena Underground" : "Arena Normal",playedAt:date))
            }
        }
        return rows
    }

    static let empty = ReplayRecord(id:"",dateGroup:"—",outcome:.tie,gameMode:"—",region:"Local",playerClass:"—",
        opponentClass:"—",opponent:"—",duration:"—",rankText:"—",placement:nil,timeline:[.init(id:0,turn:"—",text:"暂无本地对局")])
}

extension LocalGame {
    var record:ReplayRecord {
        let time = duration.map { String(format:"%d:%02d",$0/60,$0%60) } ?? "—"
        let mode = deck.format == "Brawl" ? "Brawl" : type == "GT_RANKED" ? deck.format : type == "GT_CASUAL" ? "Casual" : "Friendly"
        var timeline = [ReplayTimelinePoint(id:0,turn:"0",text:deck.deckName+" · "+deck.format+" · "+progression)]
        for event in events {
            timeline.append(.init(id:timeline.count,turn:String(event.turn),
                text:(event.player == me ? "我方 " : "对方 ")+event.action+" "+event.card))
        }
        timeline.append(.init(id:timeline.count,turn:String(turns),text:result))
        return ReplayRecord(id:id,dateGroup:ended.formatted(.dateTime.month(.abbreviated).day().year().locale(Locale(identifier:"en_US"))),
            outcome:.result(won),gameMode:mode,region:"Local",playerClass:deck.heroClass,
            opponentClass:opponent,opponent:opponentLabel ?? opponent,duration:time,rankText:deck.format+" · "+progression,placement:nil,timeline:timeline,
            rankName: inferredBefore?.rank ?? deck.rank, stars: inferredBefore?.stars ?? deck.stars, isFirst: first, playedAt: started)
    }
}
