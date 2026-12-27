import Foundation
import SwiftUI

struct FirestoneMulliganCardStat: Decodable {
    let cardId: String
    let drawnBeforeMulligan: Int
    let keptInMulligan: Int
    let inHandAfterMulligan: Int
    let inHandAfterMulliganThenWin: Int

    func rate(baseline:Double?) -> TrackerStatDatabase.OpeningRate? {
        guard drawnBeforeMulligan > 0, (0...drawnBeforeMulligan).contains(keptInMulligan) else { return nil }
        let keep = Double(keptInMulligan) / Double(drawnBeforeMulligan) * 100
        let impact:Double? = baseline.flatMap { rate in
            guard (0...1).contains(rate), inHandAfterMulligan > 0,
                  (0...inHandAfterMulligan).contains(inHandAfterMulliganThenWin) else { return nil }
            return (Double(inHandAfterMulliganThenWin) / Double(inHandAfterMulligan) - rate) * 100
        }
        return .init(games:drawnBeforeMulligan,kept:keep,impact:impact)
    }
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
    @Published private(set) var winrateLabel:String?
    @Published private(set) var loading = false
    @Published private(set) var loadError: String?
    private var loadedKey = ""
    private var fetched = Date.distantPast
    static func match(_ list:[FirestoneMulliganArchetype],deck:[String:Int]) -> FirestoneMulliganArchetype? {
        // A single neutral staple must not select an unrelated archetype.
        let ids = Set(deck.keys)
        let scored = list.compactMap { item -> (FirestoneMulliganArchetype,Double)? in
            let core = Set(item.coreCards ?? [])
            let matches = core.intersection(ids).count
            guard item.totalGames > 0, matches >= 3, matches*2 >= core.count else { return nil }
            return (item,Double(matches)/Double(core.union(ids).count))
        }
        return scored.max { ($0.1,$0.0.totalGames) < ($1.1,$1.0.totalGames) }?.0
    }

    func load(format: String, classSlug: String, deckCards: [String: Int]) async {
        guard FirestoneAccess.constructed.enabled, StatFrame.classes.contains(classSlug), ["Standard","Wild"].contains(format) else { return }
        let key = format + "|" + classSlug + "|" + deckCards.keys.sorted().map { "\($0):\(deckCards[$0] ?? 0)" }.joined(separator:",")
        guard key != loadedKey || (!loading && (loadError != nil || Date().timeIntervalSince(fetched) >= 1800)) else { return }
        generation += 1
        let token = generation
        loadedCards = deckCards
        loadedFormat = format
        loading = false
        loadedKey = key
        rates = [:]
        archetype = ""
        games = 0
        winrateLabel = nil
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
            fetched = Date()
            guard let selected = Self.match(list,deck:deckCards) else {
                loadError = "没有匹配的套牌类型"
                return
            }
            archetype = selected.name
            games = selected.totalGames
            let baseline = selected.winrate
            if let baseline, (0...1).contains(baseline) { winrateLabel = String(format:"%.1f%%",100*baseline) }
            var out = [String: TrackerStatDatabase.OpeningRate]()
            for c in selected.cardsData ?? [] {
                out[c.cardId] = c.rate(baseline:baseline)
            }
            rates = out
        } catch {
            if token == generation { loadError = error.localizedDescription }
        }
    }
}
