import Foundation
import SQLite3
import Combine

struct MatchEvent: Codable, Equatable {
    let turn, player: Int
    let action, card: String
}

struct LobbySample: Codable {
    let reading: LadderReading
    let deckCode: String?
    let afterKey: String
    let observed: Date

    func before(_ match:LiveMatch, session:String) -> LadderReading? {
        guard afterKey == URL(fileURLWithPath:session).lastPathComponent + "-" + match.previousStart,
              let start = match.startDate, (-1...1200).contains(start.timeIntervalSince(observed)),
              match.type == "GT_RANKED", reading.format != "Casual",
              match.format.isEmpty || reading.format == match.format else { return nil }
        return reading
    }
}

/// No account identifiers, raw log lines, screenshots, or concealed opponent cards.
struct LocalGame: Codable, Identifiable {
    let id: String
    let deck: DeckSummary
    let type, opponent: String
    var opponentLabel: String?
    var clientBuild: String?
    let me, turns: Int
    let first, won: Bool?
    let started: Date
    let duration: Int?
    let opening: [Int:String]
    let kept: [String:Bool]
    let events: [MatchEvent]
    let opponentHandEntries: [OpponentHandEntry]?
    let counters: [Int:[String:Int]]
    let elapsed: [Int:Int]
    var after: LadderReading?
    // Local-only inference from the pre-match rank + result when lobby OCR missed the
    // post-match (or next pre-match) reading. Optional so existing stored JSON still decodes.
    var ladderInference: LadderPrediction? = nil
    var inferredBefore: LadderReading? = nil
    var ended: Date { started.addingTimeInterval(Double(duration ?? 0)) }
    var result: String { won.map { $0 ? "Win" : "Loss" } ?? "Tie" }
    var effectiveAfter: LadderReading? { after ?? ladderInference?.reading }
    var isAfterInferred: Bool { after == nil && ladderInference != nil }
    var rank: String { effectiveAfter?.rank ?? deck.rank }
    var currentStars:Int? {
        if let a = effectiveAfter { return a.stars }
        return deck.stars
    }
    var currentLabel:String { LadderReading.label(rank,stars:currentStars) }
    var beforeLabel: String {
        if let b = inferredBefore, let r = b.rank { return LadderReading.label(r, stars: b.stars) }
        return deck.rankLabel
    }
    var progression: String {
        var text = currentLabel == beforeLabel ? currentLabel : beforeLabel + " → " + currentLabel
        if isAfterInferred { text += "（推断）" }
        return text
    }

    init(_ game:FinishedMatch, deck:DeckSummary) {
        let m = game.match
        id = game.key
        self.deck = deck
        me = m.me ?? 0
        type = m.type
        opponent = refClassLabel(m.classes[3-me] ?? "Unknown")
        if let display = m.displayNames[3-me]?.components(separatedBy:"#").first,
           !display.isEmpty && !display.hasPrefix("UNKNOWN") { opponentLabel = display }
        turns = m.turn
        first = m.firstPlayer.map { $0 == m.me }
        won = m.outcome
        started = m.startDate ?? Date()
        if let date = m.startDate { clientBuild = DraftBook.clientBuild(at:date) }
        duration = m.duration
        opening = m.opening
        kept = m.decisions
        events = m.events
        opponentHandEntries = m.opponentHandEntries
        counters = m.counters
        elapsed = m.elapsed
    }
}

extension TrackerStatDatabase {
    private func rows(_ sql:String) -> [String] {
        var st: OpaquePointer?
        guard let db, sqlite3_prepare_v2(db,sql,-1,&st,nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(st) }
        var values = [String]()
        while sqlite3_step(st) == SQLITE_ROW {
            if let value = sqlite3_column_text(st,0) { values.append(String(cString:value)) }
        }
        return values
    }

    private func execute(_ sql:String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db,sql,nil,nil,nil) == SQLITE_OK
    }

    private func payload<T:Encodable>(_ value:T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return sqlString(String(decoding:data,as:UTF8.self))
    }

    func history() -> [LocalGame] {
        var games = rows("SELECT payload FROM constructed_games").compactMap {
            try? JSONDecoder().decode(LocalGame.self,from:Data($0.utf8))
        }.sorted { $0.started > $1.started }
        LadderInferenceEngine.annotate(&games)
        return games
    }

    var lastSample: LobbySample? {
        guard let s = rows("SELECT payload FROM ladder_lobby WHERE slot=1").first else { return nil }
        return try? JSONDecoder().decode(LobbySample.self,from:Data(s.utf8))
    }

    /// Commit the current selection and any matching post-game reading together.
    func saveLobby(_ sample:LobbySample, settling:LocalGame?) -> Bool {
        guard let data = payload(sample), execute("BEGIN IMMEDIATE") else { return false }
        var committed = false
        defer { if !committed { _ = execute("ROLLBACK") } }
        guard execute("INSERT OR REPLACE INTO ladder_lobby VALUES (1,\(data))") else { return false }
        if var game = settling, game.id == sample.afterKey, game.type == "GT_RANKED",
           game.deck.format == sample.reading.format, sample.reading.rank != nil,
           game.after == nil, sample.observed >= game.ended {
            game.after = sample.reading
            guard let json = payload(game), execute("UPDATE constructed_games SET payload=\(json) WHERE game_key=\(sqlString(game.id))") else { return false }
        }
        committed = execute("COMMIT")
        return committed
    }

    func storeGame(_ game:LocalGame,resultID:Int64?) -> Bool {
        guard let json = payload(game) else { return false }
        return execute("INSERT INTO constructed_games VALUES (\(sqlString(game.id)),\(resultID.map(String.init) ?? "NULL"),\(json))")
    }

    func hasGame(_ id:String) -> Bool {
        !rows("SELECT 1 FROM constructed_games WHERE game_key=\(sqlString(id))").isEmpty
    }

    @discardableResult
    func persist(_ game:LocalGame) -> Bool {
        let key = sqlString(game.id)
        if !rows("SELECT 1 FROM constructed_games WHERE game_key=\(key)").isEmpty { return true }
        if game.deck.format == "Brawl" { return storeGame(game,resultID:nil) }
        guard let won = game.won else { return storeGame(game,resultID:nil) }
        if !rows("SELECT 1 FROM live_receipts WHERE game_key=\(key)").isEmpty {
            // v0.2 stored the receipt separately. Link only an unambiguous result.
            let candidates = rows("""
            SELECT id FROM match_results WHERE deck_id=\(sqlString(game.deck.id))
            AND won=\(won ? 1 : 0) AND ABS(played_at-\(game.ended.timeIntervalSince1970))<15
            AND id NOT IN (SELECT result_id FROM constructed_games WHERE result_id IS NOT NULL)
            """)
            return storeGame(game,resultID:candidates.count == 1 ? Int64(candidates[0]) : nil)
        }
        return finishLive(key:game.id,deck:game.deck,won:won,opponent:game.opponent,turns:game.turns,
                          duration:game.duration,first:game.first,decisions:game.kept,game:game) != nil
    }
}

@MainActor
final class LocalHistory: ObservableObject {
    static let shared = LocalHistory()
    @Published private(set) var games = [LocalGame]()
    @Published private(set) var brawls = [LocalGame]()
    @Published private(set) var selection: LobbySample?
    private init() { reload() }
    func reload() {
        let db = TrackerStatDatabase.shared
        let all = db.history()
        brawls = all.filter { $0.deck.format == "Brawl" }
        games = all.filter { $0.deck.format != "Brawl" }
        selection = db.lastSample
        NotificationCenter.default.post(name:.myDecksDidChange,object:nil)
    }
}


extension LocalGame {
    static let ranks = ["All ranks","Bronze","Silver","Gold","Platinum","Diamond","Legend","Unranked","Unknown"]
    func matches(format:String = "All formats", time:String, rank:String, deckID:String? = nil) -> Bool {
        if let deckID, deck.id != deckID { return false }
        if format != "All formats" && deck.format != format { return false }
        if rank != "All ranks" && deck.rank != rank && !deck.rank.hasPrefix(rank+" ") { return false }
        let days = time == "Past 7 days" ? 7 : time == "Past 30 days" ? 30 : nil
        return days.map { ended.timeIntervalSinceNow >= -Double($0)*86400 } ?? true
    }
    var replay: DeckReplay {
        DeckReplay(id:id,opponent:opponent,result:result,turn:turns,date:ended.formatted(date:.numeric,time:.shortened))
    }
}

extension Array where Element == LocalGame {
    var totals: TrackerStatTotals {
        TrackerStatTotals(wins:filter { $0.won == true }.count,losses:filter { $0.won == false }.count)
    }
    func averageTurns(_ win: Bool) -> String {
        let rows = filter { $0.won == win }
        return rows.isEmpty ? "—" : String(format:"%.1f",Double(rows.reduce(0){$0+$1.turns})/Double(rows.count))
    }
}
