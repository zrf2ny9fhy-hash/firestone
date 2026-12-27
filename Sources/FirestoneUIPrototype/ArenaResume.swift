import Foundation

// On re-entry Arena.log can enumerate each card ID only once. Normal drafts
// only grow. A redraft, a changed card set, or an explicit multi-copy list
// must never inherit copies from an earlier deck.
struct ArenaResume {
    let id:String
    let hero:String
    let cards:[String]

    static func preservingCopies(_ previous:[String], in snapshot:[String]) -> [String] {
        let known = Set(previous)
        let listed = Set(snapshot)
        guard previous.count > known.count, previous.count <= 30,
              listed.count == snapshot.count, known.isSubset(of:listed) else { return snapshot }
        let merged = previous + snapshot.filter { !known.contains($0) }
        return merged.count <= 30 ? merged : snapshot
    }

    // Recover upgrades where an older client already saved the distinct-only
    // list. Called from the log actor on entry, never on the UI polling path.
    static func history(for header:String, before directory:URL, directories:[URL]) -> ArenaResume? {
        guard let start = header.range(of:"OnChoicesAndContents - Draft Deck ID: ") else { return nil }
        let key = String(header[start.lowerBound...])
        let id = String(header[start.upperBound...].prefix(while: { $0.isNumber }))
        guard !id.isEmpty, let hero = key.components(separatedBy:"Hero Card = ").last,
              hero.hasPrefix("HERO_") else { return nil }
        let older = directories.filter { $0.lastPathComponent.hasPrefix("Hearthstone_") &&
            $0.lastPathComponent < directory.lastPathComponent }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        var cards = [String]()
        for dir in older.prefix(8).reversed() {
            let url = dir.appendingPathComponent("Arena.log")
            guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,
                  size <= 256 * 1024, let text = try? String(contentsOf:url,encoding:.utf8) else { continue }
            var list:[String]?
            var drafting = false
            for line in text.split(whereSeparator: \.isNewline) {
                if line.contains("OnChoicesAndContents - Draft Deck ID:") {
                    list = line.hasSuffix(key) ? [] : nil
                    drafting = false
                } else if list != nil, let range = line.range(of:"Draft deck contains card ") {
                    list?.append(String(line[range.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" }))
                } else if line.contains("SetDraftMode - ") {
                    drafting = line.hasSuffix("SetDraftMode - DRAFTING") && (4..<30).contains(list?.count ?? 0)
                    if drafting, let list { cards = preservingCopies(cards,in:list) }
                    list = nil
                } else if line.contains("Got new ") {
                    drafting = false
                    list = nil
                } else if drafting, line.contains("Client chooses: ") {
                    guard let open = line.lastIndex(of:"("), line.hasSuffix(")"), cards.count < 30 else { return nil }
                    let card = String(line[line.index(after:open)...].dropLast())
                    guard !card.isEmpty, !card.hasPrefix("HERO_") else { return nil }
                    cards.append(card)
                }
            }
        }
        guard Set(cards).count < cards.count else { return nil }
        return ArenaResume(id:id,hero:hero,cards:cards)
    }
}
