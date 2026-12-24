import Foundation
import SwiftUI

struct FirestoneMulliganCardStat: Decodable {
    let cardId: String
    let drawnBeforeMulligan: Int
    let keptInMulligan: Int
    let inHandAfterMulligan: Int
    let inHandAfterMulliganThenWin: Int
}

struct FirestoneMulliganArchetype: Decodable {
    let id: Int
    let name: String
    let totalGames: Int
    let winrate: Double?
    let coreCards: [String]?
    let cardsData: [FirestoneMulliganCardStat]?
}

@MainActor
final class FirestoneMulliganBackend: ObservableObject {
    static let shared = FirestoneMulliganBackend()
    private var loadedCards = [String:Int]()
    private var loadedFormat = ""
    private var generation = 0
    func applies(to deck:LiveDeck?) -> Bool {
        guard let deck else { return false }
        return games > 0 && deck.cards == loadedCards && deck.format == loadedFormat
    }
    @Published private(set) var rates: [String: TrackerStatDatabase.OpeningRate] = [:]
    @Published private(set) var archetype = ""
    @Published private(set) var games = 0
    @Published private(set) var loading = false
    @Published private(set) var loadError: String?
    private var loadedKey = ""

    func load(format: String, classSlug: String, deckCards: [String: Int]) async {
        let key = format + "|" + classSlug + "|" + deckCards.keys.sorted().map { "\($0):\(deckCards[$0] ?? 0)" }.joined(separator:",")
        guard key != loadedKey || loading || loadError != nil else { return }
        generation += 1
        let token = generation
        loadedCards = deckCards
        loadedFormat = format
        loading = false
        loadedKey = key
        rates = [:]
        archetype = ""
        games = 0
        loadError = nil
        guard !classSlug.isEmpty else { return }
        let fmt = format.lowercased().contains("wild") ? "wild" : "standard"
        guard let url = URL(string: "https://static.zerotoheroes.com/api/constructed/stats/archetypes/\(fmt)/legend/last-patch/mulligan-\(classSlug).gz.json") else { return }
        loading = true
        defer { if token == generation { loading = false } }
        do {
            let (data, response) = try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:16))
            guard token == generation else { return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let list = try JSONDecoder().decode([FirestoneMulliganArchetype].self, from: data)
            guard !list.isEmpty else { loadError = "Firestone 无数据"; return }
            guard let selected = list.max(by: { a, b in
                let ax = (a.coreCards ?? []).filter { deckCards[$0] != nil }.count
                let bx = (b.coreCards ?? []).filter { deckCards[$0] != nil }.count
                if ax == bx { return a.totalGames < b.totalGames }
                return ax < bx
            }), selected.coreCards?.contains(where:{ deckCards[$0] != nil }) == true else {
                loadError = "没有匹配的套牌类型"
                return
            }
            archetype = selected.name
            games = selected.totalGames
            let baseline = selected.winrate
            var out = [String: TrackerStatDatabase.OpeningRate]()
            for c in selected.cardsData ?? [] {
                guard c.drawnBeforeMulligan > 0, (0...c.drawnBeforeMulligan).contains(c.keptInMulligan) else { continue }
                let keep = Double(c.keptInMulligan) / Double(c.drawnBeforeMulligan) * 100
                let impact: Double? = baseline.flatMap { rate in
                    guard (0...1).contains(rate), c.inHandAfterMulligan > 0,
                          (0...c.inHandAfterMulligan).contains(c.inHandAfterMulliganThenWin) else { return nil }
                    return (Double(c.inHandAfterMulliganThenWin) / Double(c.inHandAfterMulligan) - rate) * 100
                }
                out[c.cardId] = .init(games: c.drawnBeforeMulligan, kept: keep, impact: impact)
            }
            rates = out
        } catch {
            if token == generation { loadError = error.localizedDescription }
        }
    }
}
