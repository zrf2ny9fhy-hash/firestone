import Foundation
import SQLite3

struct TrackerStatTotals: Hashable {
    let wins: Int
    let losses: Int
    var games: Int { wins + losses }
    var winRate: Double { games > 0 ? Double(wins) / Double(games) * 100 : 0 }
    var winRateLabel: String { String(format: "%.1f%%", winRate) }
}

struct TrackerStatRecord: Identifiable, Hashable {
    let deckID: String
    let deckName: String
    let mode: String
    let rank: String
    let wins: Int
    let losses: Int
    let lastRecognized: Date

    var id: String { "\(deckID)|\(mode)|\(rank)" }
    var games: Int { wins + losses }
    var winRate: Double { games > 0 ? Double(wins) / Double(games) * 100 : 0 }
    var winRateLabel: String { String(format: "%.1f%%", winRate) }
}

/// Local persistence for the recognized deck ↔ mode ↔ rank mapping and its win/loss record.
/// SQLite file: ~/Library/Application Support/FirestoneUIPrototype/tracker_stats.sqlite
@MainActor
final class TrackerStatDatabase {
    static let shared = TrackerStatDatabase()

    fileprivate(set) var db: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    let path: String

    init(path: String? = nil) {
        self.path = path ?? ReferenceLibraryCache.directoryURL.appendingPathComponent("tracker_stats.sqlite").path
        if sqlite3_open_v2(self.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) != SQLITE_OK {
            _ = String(cString: sqlite3_errmsg(db))
            db = nil
        }
        exec("""
        CREATE TABLE IF NOT EXISTS deck_mode_stats (
            deck_id TEXT NOT NULL,
            deck_name TEXT NOT NULL,
            hero_class TEXT NOT NULL,
            mode TEXT NOT NULL,
            rank TEXT NOT NULL,
            wins INTEGER NOT NULL DEFAULT 0,
            losses INTEGER NOT NULL DEFAULT 0,
            last_recognized_at REAL NOT NULL,
            PRIMARY KEY (deck_id, mode, rank)
        );
        CREATE TABLE IF NOT EXISTS match_results (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            deck_id TEXT NOT NULL,
            mode TEXT NOT NULL,
            rank TEXT NOT NULL,
            won INTEGER NOT NULL,
            played_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS recognized_deck_lists (
            deck_id TEXT PRIMARY KEY,
            deck_name TEXT NOT NULL,
            hero_class TEXT NOT NULL,
            mode TEXT NOT NULL,
            rank TEXT NOT NULL,
            card_types INTEGER NOT NULL,
            card_count INTEGER NOT NULL,
            cards_json TEXT NOT NULL,
            recognized_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS recognition_log (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            deck_id TEXT NOT NULL,
            deck_name TEXT NOT NULL,
            mode TEXT NOT NULL,
            rank TEXT NOT NULL,
            recognized_at REAL NOT NULL
        );
        """)
        sqlite3_busy_timeout(db, 1500)
        exec("""
        CREATE TABLE IF NOT EXISTS constructed_games(game_key TEXT PRIMARY KEY, result_id INTEGER UNIQUE, payload TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS ladder_lobby(slot INTEGER PRIMARY KEY, payload TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS live_receipts(game_key TEXT PRIMARY KEY);
        """)
        ensureMatchResultColumns()
        migrateLegacyAggregatesToMatchResultsIfNeeded()
    }

    private func ensureMatchResultColumns() {
        guard let db else { return }
        let columns: [(String, String)] = [("opponent_class", "TEXT"), ("turns", "INTEGER"), ("duration_seconds", "INTEGER"), ("went_first", "INTEGER")]
        for (name, type) in columns {
            var has = false
            var st: OpaquePointer?
            if sqlite3_prepare_v2(db, "PRAGMA table_info(match_results)", -1, &st, nil) == SQLITE_OK {
                while sqlite3_step(st) == SQLITE_ROW {
                    if let c = sqlite3_column_text(st, 1), String(cString: c) == name { has = true; break }
                }
            }
            sqlite3_finalize(st)
            if !has { exec("ALTER TABLE match_results ADD COLUMN \(name) \(type)") }
        }
    }

    struct TrackerMatchSummary {
        let games: Int; let wins: Int
        let totalSeconds: Int
        let turnsToWin: Double; let turnsToLose: Double
        let firstWins: Int; let firstGames: Int
        let coinWins: Int; let coinGames: Int
        var winrate: Double { games > 0 ? Double(wins) / Double(games) * 100 : 0 }
        var winrateFirst: Double { firstGames > 0 ? Double(firstWins) / Double(firstGames) * 100 : 0 }
        var winrateCoin: Double { coinGames > 0 ? Double(coinWins) / Double(coinGames) * 100 : 0 }
    }

    /// One aggregate query for the Constructed Stats Overview, with the same dimension filters.
    func filteredMatchSummary(mode: String?, days: Int?, rank: String?, deckID: String?) -> TrackerMatchSummary? {
        guard let db else { return nil }
        var w = ["deck_id NOT GLOB 'd[0-9][0-9]'"]
        if let mode, !mode.isEmpty { w.append("mode=\(sqlString(mode))") }
        if let rank, !rank.isEmpty { w.append("(rank=\(sqlString(rank)) OR instr(rank,\(sqlString(rank + " ")))=1)") }
        if let deckID, !deckID.isEmpty { w.append("deck_id=\(sqlString(deckID))") }
        if let days { w.append("played_at >= \(Date().timeIntervalSince1970 - Double(days) * 86400)") }
        let sql = """
        SELECT COUNT(*), COALESCE(SUM(won),0), COALESCE(SUM(duration_seconds),0),
               COALESCE(SUM(CASE WHEN won=1 AND turns IS NOT NULL THEN turns ELSE 0 END),0),
               COALESCE(SUM(CASE WHEN won=1 AND turns IS NOT NULL THEN 1 ELSE 0 END),0),
               COALESCE(SUM(CASE WHEN won=0 AND turns IS NOT NULL THEN turns ELSE 0 END),0),
               COALESCE(SUM(CASE WHEN won=0 AND turns IS NOT NULL THEN 1 ELSE 0 END),0),
               COALESCE(SUM(CASE WHEN went_first=1 THEN 1 ELSE 0 END),0),
               COALESCE(SUM(CASE WHEN went_first=1 AND won=1 THEN 1 ELSE 0 END),0),
               COALESCE(SUM(CASE WHEN went_first=0 THEN 1 ELSE 0 END),0),
               COALESCE(SUM(CASE WHEN went_first=0 AND won=1 THEN 1 ELSE 0 END),0)
        FROM match_results WHERE \(w.joined(separator: " AND "))
        """
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(st) }
        guard sqlite3_step(st) == SQLITE_ROW else { return nil }
        let games = Int(sqlite3_column_int64(st, 0)); guard games > 0 else { return nil }
        let wins = Int(sqlite3_column_int64(st, 1)); let secs = Int(sqlite3_column_int64(st, 2))
        let tws = Int(sqlite3_column_int64(st, 3)); let twn = Int(sqlite3_column_int64(st, 4))
        let tls = Int(sqlite3_column_int64(st, 5)); let tln = Int(sqlite3_column_int64(st, 6))
        return TrackerMatchSummary(games: games, wins: wins, totalSeconds: secs,
                                   turnsToWin: twn > 0 ? Double(tws) / Double(twn) : 0,
                                   turnsToLose: tln > 0 ? Double(tls) / Double(tln) : 0,
                                   firstWins: Int(sqlite3_column_int64(st, 8)), firstGames: Int(sqlite3_column_int64(st, 7)),
                                   coinWins: Int(sqlite3_column_int64(st, 10)), coinGames: Int(sqlite3_column_int64(st, 9)))
    }

    func filteredDeckGameCounts(mode: String?, days: Int?, rank: String?) -> [String: Int] {
        guard let db else { return [:] }
        var w = ["deck_id NOT GLOB 'd[0-9][0-9]'"]
        if let mode, !mode.isEmpty { w.append("mode=\(sqlString(mode))") }
        if let rank, !rank.isEmpty { w.append("(rank=\(sqlString(rank)) OR instr(rank,\(sqlString(rank + " ")))=1)") }
        if let days { w.append("played_at >= \(Date().timeIntervalSince1970 - Double(days) * 86400)") }
        let sql = "SELECT deck_id, COUNT(*) FROM match_results WHERE " + w.joined(separator: " AND ") + " GROUP BY deck_id"
        var st: OpaquePointer?; guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [:] }
        var m: [String: Int] = [:]; while sqlite3_step(st) == SQLITE_ROW { m[String(cString: sqlite3_column_text(st, 0))] = Int(sqlite3_column_int64(st, 1)) }
        sqlite3_finalize(st); return m
    }

    func filteredOpponentClassCounts(mode: String?, days: Int?, rank: String?, deckID: String?) -> [String: Int] {
        guard let db else { return [:] }
        var w = ["deck_id NOT GLOB 'd[0-9][0-9]'"]
        if let mode, !mode.isEmpty { w.append("mode=\(sqlString(mode))") }
        if let rank, !rank.isEmpty { w.append("(rank=\(sqlString(rank)) OR instr(rank,\(sqlString(rank + " ")))=1)") }
        if let deckID, !deckID.isEmpty { w.append("deck_id=\(sqlString(deckID))") }
        if let days { w.append("played_at >= \(Date().timeIntervalSince1970 - Double(days) * 86400)") }
        let sql = "SELECT COALESCE(NULLIF(opponent_class,''),'Unknown'), COUNT(*) FROM match_results WHERE " + w.joined(separator: " AND ") + " GROUP BY 1"
        var st: OpaquePointer?; guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [:] }
        var m: [String: Int] = [:]; while sqlite3_step(st) == SQLITE_ROW { m[String(cString: sqlite3_column_text(st, 0))] = Int(sqlite3_column_int64(st, 1)) }
        sqlite3_finalize(st); return m
    }

    /// The old deck_mode_stats table only had aggregate counts and a last recognition time.
    /// On first run after match_results exists, expand those aggregates to match rows (using
    /// last_recognized_at) so existing wins/losses still appear; new results are timestamped exactly.
    private func migrateLegacyAggregatesToMatchResultsIfNeeded() {
        guard let db else { return }
        var c: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM match_results", -1, &c, nil) == SQLITE_OK else { return }
        let hasRows = sqlite3_step(c) == SQLITE_ROW ? sqlite3_column_int64(c, 0) : 0
        sqlite3_finalize(c)
        if hasRows > 0 { return }
        var s: OpaquePointer?
        let sql = "SELECT deck_id, mode, rank, wins, losses, last_recognized_at FROM deck_mode_stats"
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { return }
        var rows: [(String, String, String, Int, Int, Double)] = []
        while sqlite3_step(s) == SQLITE_ROW {
            rows.append((String(cString: sqlite3_column_text(s, 0)), String(cString: sqlite3_column_text(s, 1)),
                         String(cString: sqlite3_column_text(s, 2)), Int(sqlite3_column_int64(s, 3)),
                         Int(sqlite3_column_int64(s, 4)), sqlite3_column_double(s, 5)))
        }
        sqlite3_finalize(s)
        for (id, mode, rank, wins, losses, at) in rows {
            for i in 0..<wins { insertMatch(id, mode, rank, 1, at + Double(i) * 0.01) }
            for i in 0..<losses { insertMatch(id, mode, rank, 0, at + 100 + Double(i) * 0.01) }
        }
    }

    private func insertMatch(_ deckID: String, _ mode: String, _ rank: String, _ won: Int, _ at: Double) {
        guard let db else { return }
        let sql = "INSERT INTO match_results (deck_id, mode, rank, won, played_at) VALUES (\(sqlString(deckID)), \(sqlString(mode)), \(sqlString(rank)), \(won), \(at))"
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK { print("match_results insert error: \(String(cString: sqlite3_errmsg(db)))") }
    }

    deinit { if let db { sqlite3_close(db) } }

    private func exec(_ sql: String) {
        guard let db else { return }
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK {
            let message = String(cString: sqlite3_errmsg(db))
            print("tracker stats sqlite error: \(message)")
        }
    }

    private func readRecord(_ stmt: OpaquePointer) -> TrackerStatRecord {
        let deckID = String(cString: sqlite3_column_text(stmt, 0))
        let deckName = String(cString: sqlite3_column_text(stmt, 1))
        let mode = String(cString: sqlite3_column_text(stmt, 2))
        let rank = String(cString: sqlite3_column_text(stmt, 3))
        let wins = Int(sqlite3_column_int64(stmt, 4))
        let losses = Int(sqlite3_column_int64(stmt, 5))
        let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
        return TrackerStatRecord(deckID: deckID, deckName: deckName, mode: mode, rank: rank,
                                 wins: wins, losses: losses, lastRecognized: date)
    }

    func record(deckID: String, mode: String, rank: String) -> TrackerStatRecord? {
        guard let db else { return nil }
        let sql = "SELECT deck_id, deck_name, mode, rank, wins, losses, last_recognized_at FROM deck_mode_stats WHERE deck_id=? AND mode=? AND rank=? LIMIT 1"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, deckID, -1, transient)
        sqlite3_bind_text(stmt, 2, mode, -1, transient)
        sqlite3_bind_text(stmt, 3, rank, -1, transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readRecord(stmt!)
    }

    /// Call when a deck is recognized at the deck-select / mulligan boundary, before the match.
    /// First recognition seeds the row from MyDecks' cumulative win/loss; later recognitions just update time.
    @discardableResult
    func recognize(_ deck: DeckSummary) -> TrackerStatRecord? {
        storeDeckListSnapshot(deck)
        if let existing = record(deckID: deck.id, mode: deck.format, rank: deck.rank) {
            exec("UPDATE deck_mode_stats SET last_recognized_at=\(Date().timeIntervalSince1970), deck_name=\(sqlString(deck.deckName)), hero_class=\(sqlString(deck.heroClass)) WHERE deck_id=\(sqlString(deck.id)) AND mode=\(sqlString(deck.format)) AND rank=\(sqlString(deck.rank))")
            exec("INSERT INTO recognition_log (deck_id, deck_name, mode, rank, recognized_at) VALUES (\(sqlString(deck.id)), \(sqlString(deck.deckName)), \(sqlString(deck.format)), \(sqlString(deck.rank)), \(Date().timeIntervalSince1970))")
            return record(deckID: deck.id, mode: deck.format, rank: deck.rank) ?? existing
        }
        // New recognition buckets start empty: only actually recorded results count.
        // (Existing rows may retain their legacy seed until new results accumulate.)
        let wins = 0
        let losses = 0
        exec("INSERT INTO deck_mode_stats (deck_id, deck_name, hero_class, mode, rank, wins, losses, last_recognized_at) VALUES (\(sqlString(deck.id)), \(sqlString(deck.deckName)), \(sqlString(deck.heroClass)), \(sqlString(deck.format)), \(sqlString(deck.rank)), \(wins), \(losses), \(Date().timeIntervalSince1970))")
        exec("INSERT INTO recognition_log (deck_id, deck_name, mode, rank, recognized_at) VALUES (\(sqlString(deck.id)), \(sqlString(deck.deckName)), \(sqlString(deck.format)), \(sqlString(deck.rank)), \(Date().timeIntervalSince1970))")
        return record(deckID: deck.id, mode: deck.format, rank: deck.rank)
    }

    /// Persist the retrieved MyDecks decklist next to the recognition row. The deck list is
    /// the card-level proof that the tracker loaded this deck before the battle.
    private func storeDeckListSnapshot(_ deck: DeckSummary) {
        guard let db else { return }
        let cards: [[String: Any]] = deck.cards.map { [
            "id": $0.id, "name": $0.name, "cost": $0.cost, "count": $0.count, "rarity": $0.rarity
        ] }
        let data = (try? JSONSerialization.data(withJSONObject: cards)) ?? Data("[]".utf8)
        let json = String(data: data, encoding: .utf8) ?? "[]"
        let types = deck.cards.count
        let total = deck.cards.reduce(0) { $0 + $1.count }
        let sql = "INSERT OR REPLACE INTO recognized_deck_lists (deck_id, deck_name, hero_class, mode, rank, card_types, card_count, cards_json, recognized_at) VALUES (\(sqlString(deck.id)), \(sqlString(deck.deckName)), \(sqlString(deck.heroClass)), \(sqlString(deck.format)), \(sqlString(deck.rank)), \(types), \(total), \(sqlString(json)), \(Date().timeIntervalSince1970))"
        if sqlite3_exec(db, sql, nil, nil, nil) != SQLITE_OK {
            print("tracker decklist snapshot sqlite error: \(String(cString: sqlite3_errmsg(db)))")
        }
    }

    /// Records one completed match result for the recognized deck/mode/rank bucket.
    @discardableResult
    func recordResult(_ deck: DeckSummary, won: Bool, opponentClass: String? = nil, turns: Int? = nil,
                      durationSeconds: Int? = nil, wentFirst: Bool? = nil, playedAt: Date = Date()) -> TrackerStatRecord? {
        if record(deckID: deck.id, mode: deck.format, rank: deck.rank) == nil { _ = recognize(deck) }
        guard let db else { return nil }
        let sql = "UPDATE deck_mode_stats SET wins=wins+?, losses=losses+?, last_recognized_at=? WHERE deck_id=? AND mode=? AND rank=?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, won ? 1 : 0)
        sqlite3_bind_int(stmt, 2, won ? 0 : 1)
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        sqlite3_bind_text(stmt, 4, deck.id, -1, transient)
        sqlite3_bind_text(stmt, 5, deck.format, -1, transient)
        sqlite3_bind_text(stmt, 6, deck.rank, -1, transient)
        sqlite3_step(stmt)
        var mi: OpaquePointer?
        let msql = "INSERT INTO match_results (deck_id, mode, rank, won, played_at, opponent_class, turns, duration_seconds, went_first) VALUES (?,?,?,?,?,?,?,?,?)"
        if sqlite3_prepare_v2(db, msql, -1, &mi, nil) == SQLITE_OK {
            sqlite3_bind_text(mi, 1, deck.id, -1, transient); sqlite3_bind_text(mi, 2, deck.format, -1, transient)
            sqlite3_bind_text(mi, 3, deck.rank, -1, transient); sqlite3_bind_int(mi, 4, won ? 1 : 0)
            sqlite3_bind_double(mi, 5, playedAt.timeIntervalSince1970)
            if let opponentClass { sqlite3_bind_text(mi, 6, opponentClass, -1, transient) } else { sqlite3_bind_null(mi, 6) }
            if let turns { sqlite3_bind_int(mi, 7, Int32(turns)) } else { sqlite3_bind_null(mi, 7) }
            if let durationSeconds { sqlite3_bind_int(mi, 8, Int32(durationSeconds)) } else { sqlite3_bind_null(mi, 8) }
            if let wentFirst { sqlite3_bind_int(mi, 9, wentFirst ? 1 : 0) } else { sqlite3_bind_null(mi, 9) }
            sqlite3_step(mi); sqlite3_finalize(mi)
        }
        return record(deckID: deck.id, mode: deck.format, rank: deck.rank)
    }

    /// Dimension-filtered statistics from actual match history.
    /// `mode` is "Standard"/"Wild" or nil (all); `days` nil = all time; `rank` nil = all ranks.
    struct OpeningRate {
        let games: Int
        let kept: Double
        let impact: Double?
    }

    func liveMatchup(deckID:String,opponent:String,mode:String) -> TrackerStatTotals? {
        guard let db else { return nil }
        var stmt:OpaquePointer?
        let sql = """
        SELECT COALESCE(SUM(won),0), COUNT(*) FROM match_results
        WHERE deck_id=? AND mode=? AND REPLACE(UPPER(opponent_class),' ','')=REPLACE(UPPER(?),' ','')
        """
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt,1,deckID,-1,transient)
        sqlite3_bind_text(stmt,2,mode,-1,transient)
        sqlite3_bind_text(stmt,3,opponent,-1,transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let wins = Int(sqlite3_column_int(stmt,0)), all = Int(sqlite3_column_int(stmt,1))
        return TrackerStatTotals(wins:wins,losses:all-wins)
    }

    func openingRates(deckID:String) -> [String:OpeningRate] {
        guard let db else { return [:] }
        var stmt:OpaquePointer?
        let sql = "SELECT card, COUNT(*), AVG(kept), AVG(CASE WHEN kept=1 THEN won END)-AVG(CASE WHEN kept=0 THEN won END) FROM live_openings WHERE deck=? GROUP BY card"
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt,1,deckID,-1,transient)
        var rates = [String:OpeningRate]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = String(cString:sqlite3_column_text(stmt,0))
            rates[id] = OpeningRate(games:Int(sqlite3_column_int(stmt,1)),kept:100*sqlite3_column_double(stmt,2),
                impact:sqlite3_column_type(stmt,3) == SQLITE_NULL ? nil : 100*sqlite3_column_double(stmt,3))
        }
        return rates
    }

    func finishLive(key:String,deck:DeckSummary,won:Bool,opponent:String?,turns:Int,duration:Int?,first:Bool?,decisions:[String:Bool] = [:], game:LocalGame? = nil) -> TrackerStatRecord? {
        guard let db,sqlite3_exec(db,"BEGIN IMMEDIATE",nil,nil,nil) == SQLITE_OK else { return nil }
        var committed = false
        defer { if !committed { exec("ROLLBACK") } }
        exec("CREATE TABLE IF NOT EXISTS live_receipts (game_key TEXT PRIMARY KEY)")
        guard sqlite3_exec(db,"INSERT OR IGNORE INTO live_receipts VALUES ("+sqlString(key)+")",nil,nil,nil) == SQLITE_OK,
              sqlite3_changes(db) == 1 else { return record(deckID:deck.id,mode:deck.format,rank:deck.rank) }
        exec("CREATE TABLE IF NOT EXISTS live_openings (game_key TEXT, deck TEXT, card TEXT, kept INTEGER, won INTEGER, PRIMARY KEY(game_key,card))")
        for (card,kept) in decisions {
            let insert = "INSERT INTO live_openings VALUES (\(sqlString(key)),\(sqlString(deck.id)),\(sqlString(card)),\(kept ? 1 : 0),\(won ? 1 : 0))"
            guard sqlite3_exec(db,insert,nil,nil,nil) == SQLITE_OK else { return nil }
        }
        let before = record(deckID:deck.id,mode:deck.format,rank:deck.rank)
        let previous = filteredMatchSummary(mode:nil,days:nil,rank:nil,deckID:deck.id)?.games ?? 0
        guard let updated = recordResult(deck,won:won,opponentClass:opponent,turns:turns,durationSeconds:duration,wentFirst:first,playedAt:game?.ended ?? Date()),
              updated.wins+updated.losses == (before?.wins ?? 0)+(before?.losses ?? 0)+1,
              filteredMatchSummary(mode:nil,days:nil,rank:nil,deckID:deck.id)?.games == previous+1,
              game.map({ storeGame($0,resultID:sqlite3_last_insert_rowid(db)) }) ?? true,
              sqlite3_exec(db,"COMMIT",nil,nil,nil) == SQLITE_OK else { return nil }
        committed = true
        return updated
    }

    func filteredTotals(deckID: String, mode: String?, days: Int?, rank: String?) -> TrackerStatTotals? {
        guard let db else { return nil }
        var whereParts = ["deck_id=\(sqlString(deckID))"]
        if let mode, !mode.isEmpty { whereParts.append("mode=\(sqlString(mode))") }
        if let rank, !rank.isEmpty { whereParts.append("(rank=\(sqlString(rank)) OR instr(rank,\(sqlString(rank + " ")))=1)") }
        if let days { whereParts.append("played_at >= \(Date().timeIntervalSince1970 - Double(days) * 86400)") }
        let sql = "SELECT COALESCE(SUM(won),0), COUNT(*) FROM match_results WHERE " + whereParts.joined(separator: " AND ")
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let wins = Int(sqlite3_column_int64(stmt, 0)); let games = Int(sqlite3_column_int64(stmt, 1))
        guard games > 0 else { return nil }
        return TrackerStatTotals(wins: wins, losses: games - wins)
    }

    /// Like filteredTotals but across all decks (optional deck filter).
    func filteredOverallTotals(mode: String?, days: Int?, rank: String?, deckID: String?) -> TrackerStatTotals? {
        guard let db else { return nil }
        var w = ["deck_id NOT GLOB 'd[0-9][0-9]'"]
        if let mode, !mode.isEmpty { w.append("mode=\(sqlString(mode))") }
        if let rank, !rank.isEmpty { w.append("(rank=\(sqlString(rank)) OR instr(rank,\(sqlString(rank + " ")))=1)") }
        if let deckID, !deckID.isEmpty { w.append("deck_id=\(sqlString(deckID))") }
        if let days { w.append("played_at >= \(Date().timeIntervalSince1970 - Double(days) * 86400)") }
        let sql = "SELECT COALESCE(SUM(won),0), COUNT(*) FROM match_results WHERE " + w.joined(separator: " AND ")
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(st) }
        guard sqlite3_step(st) == SQLITE_ROW else { return nil }
        let wins = Int(sqlite3_column_int64(st, 0)); let games = Int(sqlite3_column_int64(st, 1))
        guard games > 0 else { return nil }
        return TrackerStatTotals(wins: wins, losses: games - wins)
    }

    /// Sum of recorded results for one deck + mode across all recognized ranks.
    func modeTotals(deckID: String, mode: String) -> TrackerStatTotals? {
        guard let db else { return nil }
        let sql = "SELECT COALESCE(SUM(wins),0), COALESCE(SUM(losses),0), COUNT(*) FROM deck_mode_stats WHERE deck_id=? AND mode=?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, deckID, -1, transient)
        sqlite3_bind_text(stmt, 2, mode, -1, transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let rows = Int(sqlite3_column_int64(stmt, 2))
        let wins = Int(sqlite3_column_int64(stmt, 0)); let losses = Int(sqlite3_column_int64(stmt, 1))
        guard rows > 0, wins + losses > 0 else { return nil }
        return TrackerStatTotals(wins: wins, losses: losses)
    }

    /// Aggregates one deck's wins/losses for a whole mode (all recognized ranks).
    func modeRecord(deckID: String, mode: String, deckName: String = "", rank: String = "All ranks") -> TrackerStatRecord? {
        guard let db else { return nil }
        let sql = "SELECT COALESCE(SUM(wins),0), COALESCE(SUM(losses),0), COALESCE(MAX(last_recognized_at),0) FROM deck_mode_stats WHERE deck_id=? AND mode=?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, deckID, -1, transient)
        sqlite3_bind_text(stmt, 2, mode, -1, transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let wins = Int(sqlite3_column_int64(stmt, 0))
        let losses = Int(sqlite3_column_int64(stmt, 1))
        let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
        guard wins + losses > 0 else { return nil }
        return TrackerStatRecord(deckID: deckID, deckName: deckName, mode: mode, rank: rank,
                                 wins: wins, losses: losses, lastRecognized: date)
    }

    func records(for deck: DeckSummary) -> [TrackerStatRecord] {
        guard let db else { return [] }
        let sql = "SELECT deck_id, deck_name, mode, rank, wins, losses, last_recognized_at FROM deck_mode_stats WHERE deck_id=? ORDER BY mode, rank"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, deck.id, -1, transient)
        var result: [TrackerStatRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW { result.append(readRecord(stmt!)) }
        return result
    }

    func recognitionCount() -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM recognition_log", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    func sqlString(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "''") + "'"
    }
}
