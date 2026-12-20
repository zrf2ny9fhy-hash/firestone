import Foundation

struct LiveSnapshot {
    var scene = ""
    var decks = LiveDeckLog()
    var match = LiveMatch()
    var session = ""
    var queuedDeck: LiveDeck? {
        let stamp = decks.selectionStamp
        guard !stamp.isEmpty else { return nil }
        // Back at the deck-select screen after a game, Decks.log has no new Finding Game
        // line until the user queues again. The previously selected deck is still the
        // highlighted one in Hearthstone, so keep showing it instead of going nil.
        if scene == "TOURNAMENT" { return decks.selected }
        guard stamp > match.previousStart, stamp <= match.startStamp else { return nil }
        return decks.selected
    }
    var phase: String {
        if scene == "TOURNAMENT" { return "Choose Your Deck" }
        guard scene == "GAMEPLAY", match.constructed else { return "" }
        switch match.phase {
        case .mulligan: return "Starting Hand"
        case .battle: return "Battle"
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
    func poll(root: URL) -> LiveSnapshot? {
        do {
            let dirs = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            guard let dir = dirs.filter({ $0.lastPathComponent.hasPrefix("Hearthstone_") })
                .max(by: { $0.lastPathComponent < $1.lastPathComponent }) else { throw CocoaError(.fileNoSuchFile) }
            var changed = false
            if state.session != dir.path {
                tails.removeAll()
                state = LiveSnapshot(session: dir.path)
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
                    default: state.match.consume(line)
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
