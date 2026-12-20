import Foundation

struct TrackerUploadDeckCard: Codable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
    let rarity: String
}

struct TrackerUploadDeck: Codable {
    let id: String
    let name: String
    let heroClass: String
    let format: String
    let rank: String
    let cards: [TrackerUploadDeckCard]
    let cardTypes: Int
    let cardCount: Int
}

struct TrackerUploadStats: Codable {
    let wins: Int
    let losses: Int
    let games: Int
    let winRate: Double
    let lastResult: String?
}

struct TrackerUploadPayload: Codable {
    let schema: Int
    let sentAt: String
    let deck: TrackerUploadDeck
    let stats: TrackerUploadStats
}

/// Sends the recognized deck, its full card list and the local win/loss record to a
/// local HTTP client. Endpoint precedence: --tracker-upload-url → TRACKER_LOCAL_UPLOAD_URL
/// → http://127.0.0.1:47810/tracker/upload. Failures are reported via `uploadStatus`.
@MainActor
enum TrackerLocalUploadClient {
    static let defaultURL = "http://127.0.0.1:47810/tracker/upload"

    static func configuredURL() -> URL? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--tracker-upload-url"), args.indices.contains(i + 1) {
            return URL(string: args[i + 1])
        }
        if let env = ProcessInfo.processInfo.environment["TRACKER_LOCAL_UPLOAD_URL"], !env.isEmpty,
           let u = URL(string: env) { return u }
        return URL(string: defaultURL)
    }

    static func payload(deck: DeckSummary, record: TrackerStatRecord, lastResult: String?) -> TrackerUploadPayload {
        let cards = deck.cards.map { TrackerUploadDeckCard(id: $0.id, name: $0.name, cost: $0.cost,
                                                           count: $0.count, rarity: $0.rarity) }
        let iso = ISO8601DateFormatter().string(from: Date())
        return TrackerUploadPayload(
            schema: 1, sentAt: iso,
            deck: TrackerUploadDeck(id: deck.id, name: deck.deckName, heroClass: deck.heroClass,
                                    format: record.mode, rank: record.rank, cards: cards,
                                    cardTypes: cards.count, cardCount: cards.reduce(0) { $0 + $1.count }),
            stats: TrackerUploadStats(wins: record.wins, losses: record.losses,
                                      games: record.games, winRate: record.winRate, lastResult: lastResult))
    }

    static func upload(deck: DeckSummary, record: TrackerStatRecord, lastResult: String?) async -> String {
        guard let url = configuredURL() else { return "Local upload: invalid URL" }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 2.5
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONEncoder().encode(payload(deck: deck, record: record, lastResult: lastResult))
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return "Local upload: no HTTP response" }
            if (200..<300).contains(http.statusCode) {
                return "Local client upload ✓ \(http.statusCode) · \(record.wins)W-\(record.losses)L · \(record.winRateLabel)"
            }
            return "Local upload failed: HTTP \(http.statusCode)"
        } catch {
            return "Local upload failed: \(error.localizedDescription)"
        }
    }
}
