import Foundation

extension Notification.Name {
    static let myDecksDidChange = Notification.Name("firestone.myDecksDidChange")
}

/// Local persistence channel for My Decks. File: Application Support/FirestoneUIPrototype/my_decks.json
/// All deck-list edits go through this store; ConstructedBackend reloads from it and the
/// My Decks page renders that stored list.
@MainActor
final class MyDecksStore {
    static let shared = MyDecksStore()
    let fileURL: URL

    init(fileURL: URL = ReferenceLibraryCache.directoryURL.appendingPathComponent("my_decks.json")) {
        self.fileURL = fileURL
    }

    func load() -> [DeckSummary]? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode([DeckSummary].self, from: data)
    }

    @discardableResult
    func save(_ decks: [DeckSummary]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(decks).write(to: fileURL, options: .atomic)
            NotificationCenter.default.post(name: .myDecksDidChange, object: nil)
            return true
        } catch { print("my_decks store save error: \(error)"); return false }
    }

    private func seededDecks() -> [DeckSummary] {
        MockDeckData.decks.map { d in
            guard d.cards.isEmpty, let cards = MockDeckData.lookupCards[d.id] else { return d }
            return DeckSummary(id: d.id, deckName: d.deckName, archetype: d.archetype, heroClass: d.heroClass,
                               format: d.format, rank: d.rank, totalGames: d.totalGames, totalWins: d.totalWins,
                               daysAgo: d.daysAgo, usedLabel: d.usedLabel, cards: cards, replays: d.replays)
        }
    }

    /// First run seeds the store from the existing MyDecks catalogue (one-time migration);
    /// after that My Decks reads only the persisted store.
    func loadOrSeed() -> [DeckSummary] {
        if let loaded = load(), !loaded.isEmpty { return loaded }
        let seeded = seededDecks(); save(seeded); return seeded
    }

    @discardableResult
    func upsert(_ deck: DeckSummary) -> [DeckSummary] {
        var all = loadOrSeed()
        if let i = all.firstIndex(where: { $0.id == deck.id }) { all[i] = deck } else { all.insert(deck, at: 0) }
        save(all); return all
    }

    @discardableResult
    func delete(deckID: String) -> [DeckSummary] {
        let all = loadOrSeed().filter { $0.id != deckID }; save(all); return all
    }
}
