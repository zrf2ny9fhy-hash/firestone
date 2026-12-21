import Foundation

struct LiveSnapshot {
    var scene = ""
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
        guard scene == "GAMEPLAY", match.constructed else { return "" }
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
    private var tails = [String:LogTail]()
    static func date(_ dir: URL) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.dateFormat = "'Hearthstone_'yyyy_MM_dd_HH_mm_ss"
        return f.date(from:dir.lastPathComponent)
    }
    func poll(root: URL) -> LiveSnapshot? {
        do {
            let dirs = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            guard let dir = dirs.filter({ $0.lastPathComponent.hasPrefix("Hearthstone_") })
                .max(by: { $0.lastPathComponent < $1.lastPathComponent }) else { throw CocoaError(.fileNoSuchFile) }
            state.completed.removeAll()
            var changed = false
            if state.session != dir.path {
                tails.removeAll()
                state = LiveSnapshot(session: dir.path)
                state.match.sessionDate = Self.date(dir)
                changed = true
            }
            for file in ["LoadingScreen","Decks","Power"] {
                let lines = try tails[file, default: LogTail()].lines(dir.appendingPathComponent(file+".log"))
                if lines.isEmpty { continue }
                changed = true
                for line in lines {
                    switch file {
                    case "LoadingScreen":
                        if let r = line.range(of: " currMode=") {
                            state.scene = String(line[r.upperBound...].prefix { !$0.isWhitespace })
                        }
                    case "Decks": state.decks.consume(line)
                    default:
                        let wasDone = state.match.resolved
                        state.match.consume(line)
                        if !wasDone, state.match.resolved {
                            state.completed.append(.init(key:state.gameKey, match:state.match, deck:state.decks.queued(for:state.match)))
                        }
                    }
                }
            }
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
    var resolved: Bool { constructed && phase == .ended && me != nil && (outcome != nil || tied) }
}
