import Foundation

enum PartnerSite:String, CaseIterable, Identifiable {
    case guru = "HSGuru", vs = "Vicious Syndicate", decks = "Hearthstone-Decks"
    var id:String { rawValue }
    var contact:URL {
        switch self {
        case .guru: return URL(string:"https://www.hsguru.com/about")!
        case .vs: return URL(string:"https://www.vicioussyndicate.com/contact-us/")!
        case .decks: return URL(string:"https://hearthstone-decks.net/partner-with-us/")!
        }
    }
    var request:String {
        let scope:String
        switch self {
        case .guru:
            scope = "Could you provide approved read access to public deck lists and an opt-in integration for game replays and collection sync? Please specify account linking, private replay defaults and deletion."
        case .vs:
            scope = "May we display links to reports and deck lists in a user-initiated reader and contribute opt-in ranked matches to Data Reaper? Please specify the minimum rank, card, opponent and deduplication fields."
        case .decks:
            scope = "May we display public post titles, links and deck codes on demand, and submit user-confirmed deck codes, legend ranks and results? Please specify eligibility, attribution and proof requirements for each submission."
        }
        return """
        Subject: Independent macOS tracker integration request for \(rawValue)

        Hello \(rawValue) team,

        We develop an independent macOS Hearthstone tracker, separate from the original Firestone service.
        https://github.com/zrf2ny9fhy-hash/firestone

        \(scope)

        Could you share your permitted uses, attribution and caching rules, API documentation, sandbox, app registration process, rate limits, consent and revocation requirements? We will use our own client identity and synthetic test data. No player records are attached.

        Thank you.
        """
    }
}

/// The date range and exact deck ID prevent mixing lifetime history and similar deck variants.
struct PartnerSubmission {
    let deck:DeckSummary
    let code:String
    let wins, losses:Int
    let bestLegend:Int?
    var games:Int { wins + losses }
    var meetsNumbers:Bool { games >= 10 && (bestLegend ?? Int.max) <= 500 }
    var copyText:String? {
        guard meetsNumbers, let rank = bestLegend else { return nil }
        return """
        \(deck.format) \(deck.heroClass) · Legend #\(rank)
        Last 30 days with this deck (ranked, completed wins/losses): \(wins)-\(losses)
        \(code)
        """
    }
    static func build(_ decks:[DeckSummary],history:[LocalGame],now:Date = Date()) -> [Self] {
        struct Stats {
            var wins = 0, losses = 0, best:Int?
        }
        var records = [String:Stats]()
        let start = now.addingTimeInterval(-30*86400)
        for game in history where game.type == "GT_RANKED" && game.ended >= start && game.ended <= now {
            guard let won = game.won, ["Wild","Standard"].contains(game.deck.format) else { continue }
            let key = game.deck.format + "/" + game.deck.id
            var row = records[key] ?? Stats()
            if won { row.wins += 1 } else { row.losses += 1 }
            // Only a post-game reading counts, never an inferred rank or the rank before play.
            if let after = game.after, after.format == game.deck.format,
               let rank = after.rank, rank.hasPrefix("Legend #"),
               let n = Int(rank.dropFirst(8)), n > 0 {
                row.best = min(n,row.best ?? Int.max)
            }
            records[key] = row
        }
        return decks.compactMap { deck -> Self? in
            guard ["Wild","Standard"].contains(deck.format), let code = PartnerDeck.shareCode(deck),
                  let parsed = PartnerDeck(code:code), parsed.format == deck.format else { return nil }
            let row = records[deck.format + "/live-" + code] ?? Stats()
            return Self(deck:deck,code:code,wins:row.wins,losses:row.losses,bestLegend:row.best)
        }.sorted { $0.games > $1.games }
    }
}

/// Offline input from a user-selected text file or saved web page. Read just codes, never load the page.
enum PartnerDocument {
    static let limit = 4 * 1024 * 1024
    static func read(_ url:URL) throws -> [PartnerDeck] {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let values = try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard values.isRegularFile == true, (values.fileSize ?? Int.max) <= limit else { throw CocoaError(.fileReadTooLarge) }
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount:limit+1), data.count <= limit, let text = String(data:data,encoding:.utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        return try parse(text)
    }
    static func parse(_ text:String) throws -> [PartnerDeck] {
        guard text.utf8.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        let regex = try NSRegularExpression(pattern:PartnerDeck.pattern)
        var seen = Set<String>(), decks = [PartnerDeck]()
        regex.enumerateMatches(in:text,range:NSRange(text.startIndex...,in:text)) { result,_,stop in
            guard let result,let range = Range(result.range,in:text) else { return }
            let code = String(text[range])
            if seen.insert(code).inserted, let deck = PartnerDeck(code:code) { decks.append(deck) }
            if decks.count == 60 || seen.count >= 500 { stop.pointee = true }
        }
        return decks
    }
}
