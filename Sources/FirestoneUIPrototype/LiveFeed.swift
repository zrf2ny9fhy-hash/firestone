import Foundation

struct LiveSnapshot {
    var scene = ""
    var battleground: BGFrame?
    var bgCompleted = [BGGame]()
    var arenaMessages = [ArenaMessage]()
    var arenaCount = 0
    var arenaResume:ArenaResume?
    var isArenaRecapPhase: Bool {
        scene == "GAMEPLAY" && battleground == nil && match.isArena &&
            (match.phase == .mulligan || match.phase == .battle)
    }
    var drafting:Bool { ["DRAFT","ARENA","UNDERGROUND_ARENA"].contains(scene) }
    var decks = LiveDeckLog()
    var match = LiveMatch()
    var session = ""
    var queuedDeck: LiveDeck? {
        // In the deck-select lobby Decks.log has no line when the user switches decks;
        // selected is also updated by DeckSelectOCR from the highlighted screen tile.
        if scene == "TOURNAMENT" { return decks.selected }
        return decks.queued(for:match)
    }
    var gameKey: String { URL(fileURLWithPath:session).lastPathComponent + "-" + match.startStamp }
    var completed: [FinishedMatch] = []
    var phase: String {
        if scene == "TOURNAMENT" { return "Choose Your Deck" }
        guard scene == "GAMEPLAY", match.constructed || match.isArena else { return "" }
        switch match.phase {
        case .mulligan: return "Starting Hand"
        case .battle: return "Battle"
        case .ended: return "Result"
        default: return ""
        }
    }
}

struct LogTail {
    var offset: UInt64 = 0
    var pending = Data()
    var inode: UInt64?
    mutating func lines(_ url: URL) throws -> [String] {
        guard let attr = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attr[.size] as? NSNumber)?.uint64Value else {
            if inode != nil { throw CocoaError(.fileReadNoSuchFile) }
            return []
        }
        let key = (attr[.systemFileNumber] as? NSNumber)?.uint64Value
        if size < offset || (inode != nil && inode != key) { throw CocoaError(.fileReadCorruptFile) }
        inode = key
        guard size > offset else { return [] }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try file.seek(toOffset: offset)
        let chunk = try file.readToEnd() ?? Data()
        offset += UInt64(chunk.count)
        pending.append(chunk)
        guard let last = pending.lastIndex(of: 10) else { return [] }
        let complete = String(decoding: pending[...last], as: UTF8.self)
        pending = Data(pending.dropFirst(last+1))
        return complete.components(separatedBy: .newlines).filter { !$0.isEmpty }
    }
}

actor LiveFeed {
    private var state = LiveSnapshot()
    private var bg = BGPower()
    private var concessions = BGConcessionLog()
    private func settleConcession(before next:Date? = nil) {
        if bg.resolveConcession(concessions,until:next), let game = bg.frame?.game {
            state.bgCompleted.append(game)
        }
    }
    private var tails = [String:LogTail]()
    static func date(_ dir: URL) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.dateFormat = "'Hearthstone_'yyyy_MM_dd_HH_mm_ss"
        return f.date(from:dir.lastPathComponent)
    }
    private var shadow = AIShadowObserver()
    private var shadowID: UUID?
    func poll(root: URL, model:AIShadowModel? = nil) -> LiveSnapshot? {
        let continuing = shadowID == model?.id && !state.session.isEmpty
        if !continuing { shadow = AIShadowObserver(); shadowID = model?.id }
        do {
            let dirs = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            guard let dir = dirs.filter({ $0.lastPathComponent.hasPrefix("Hearthstone_") })
                .max(by: { $0.lastPathComponent < $1.lastPathComponent }) else { throw CocoaError(.fileNoSuchFile) }
            state.completed.removeAll()
            state.bgCompleted.removeAll()
            var changed = false
            let observe = continuing && state.session == dir.path ? model : nil
            if state.session != dir.path {
                shadow = AIShadowObserver()
                tails.removeAll()
                state = LiveSnapshot(session: dir.path)
                bg = BGPower()
                concessions = BGConcessionLog()
                state.match.sessionDate = Self.date(dir)
                changed = true
            }
            state.arenaMessages.removeAll()
            // This file is optional. Rotation must not reset the other streams.
            let name = "GameNetLogger"
            if let session = state.match.sessionDate {
                do {
                    let lines = try tails[name,default:LogTail()].lines(dir.appendingPathComponent(name+".log"))
                    for line in lines where line.contains("Player conceded the game") {
                        concessions.consume(line,session:session)
                        changed = true
                    }
                } catch { tails[name] = nil }
            }
            for file in ["LoadingScreen","Decks","Arena","Power"] {
                let lines = try tails[file, default: LogTail()].lines(dir.appendingPathComponent(file+".log"))
                if lines.isEmpty { continue }
                changed = true
                for line in lines {
                    switch file {
                    case "LoadingScreen":
                        if let r = line.range(of: " currMode=") {
                            state.scene = String(line[r.upperBound...].prefix { !$0.isWhitespace })
                        }
                    case "Arena":
                        state.arenaMessages.append(.init(time:String(line.dropFirst(2).prefix(16)),event:.draft(line)))
                    case "Decks": state.decks.consume(line)
                    default:
                        if line.contains("GameState.DebugPrintPower() - CREATE_GAME") || line.contains("GameType=GT_BATTLEGROUNDS") ||
                           state.match.type.hasPrefix("GT_BATTLEGROUNDS") || state.match.type.isEmpty {
                            if line.contains("GameState.DebugPrintPower() - CREATE_GAME"), let session = state.match.sessionDate {
                                settleConcession(before:BGConcessionLog.timestamp(line,session:session))
                            }
                            let ended = bg.finished
                            if let observe, let result = shadow.read(line,bg,observe) {
                                let id = observe.id
                                Task { @MainActor in AIShadowControl.shared.record(result,id:id) }
                            }
                            bg.consume(line,session:dir)
                            if bg.finished && (!ended || line.contains("tag=PLAYER_LEADERBOARD_PLACE ") ||
                                                line.contains("tag=STATE value=COMPLETE")),let done=bg.frame {
                                if state.bgCompleted.last?.id == done.game.id { state.bgCompleted.removeLast() }
                                state.bgCompleted.append(done.game)
                            }
                        }
                        let wasDone = state.match.resolved
                        let previous = state.match.phase
                        let finished = state.match.arenaFinished
                        state.match.consume(line)
                        if state.match.isArena && state.match.me != nil &&
                            ((!finished && state.match.arenaFinished) ||
                             (previous != state.match.phase && state.match.phase == .mulligan) ||
                             (previous != state.match.phase && state.match.phase == .battle)) {
                            state.arenaMessages.append(.init(time:String(line.dropFirst(2).prefix(16)),event:.game(state.match,state.gameKey)))
                        }
                        if !wasDone, state.match.resolved {
                            state.completed.append(.init(key:state.gameKey, match:state.match, deck:state.decks.queued(for:state.match)))
                        }
                    }
                }
            }
            if changed {
                settleConcession()
                state.battleground = bg.frame
            }
            // Match the arena stream to Power.log when replaying a whole session.
            let start = String(dir.lastPathComponent.suffix(8)).replacingOccurrences(of:"_",with:":")
            state.arenaMessages.sort { a,b in
                (a.time < start ? 1 : 0,a.time) < (b.time < start ? 1 : 0,b.time)
            }
            if let first = state.arenaMessages.last(where: {
                if case .draft(let line) = $0.event { return line.contains("OnChoicesAndContents - Draft Deck ID: ") }
                return false
            }), case .draft(let header) = first.event {
                state.arenaResume = ArenaResume.history(for:header,before:dir,directories:dirs)
            }
            state.arenaCount += state.arenaMessages.count
            return changed ? state : nil
        } catch {
            tails.removeAll()
            state = LiveSnapshot()
            return state
        }
    }
}

struct FinishedMatch {
    let key: String
    let match: LiveMatch
    let deck: LiveDeck?
}

extension LiveMatch {
    var resolved: Bool { (constructed || isBrawl) && phase == .ended && me != nil && (outcome != nil || tied) }
}
