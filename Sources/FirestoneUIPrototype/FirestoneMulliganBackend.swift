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
    var format:String? = nil
    var heroCardClass:String? = nil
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
    private var cache = [URL:(Date,[FirestoneMulliganArchetype])]()
    func reset() {
        generation += 1
        loadedKey = ""
        rates = [:]
        games = 0
        loading = false
        loadError = nil
        cache.removeAll()
    }
    nonisolated static func decode(_ data:Data, format:String, hero:String) throws -> [FirestoneMulliganArchetype] {
        let list = try JSONDecoder().decode([FirestoneMulliganArchetype].self,from:data)
        let valid = list.filter {
            $0.format?.lowercased() == format.lowercased() && $0.heroCardClass?.lowercased() == hero &&
            $0.totalGames > 0 && $0.cardsData?.isEmpty == false
        }
        guard !valid.isEmpty else { throw URLError(.cannotParseResponse) }
        return valid
    }
    func applies(to deck:LiveDeck?) -> Bool {
        guard let deck else { return false }
        return games > 0 && !rates.isEmpty && deck.cards == loadedCards && deck.format == loadedFormat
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
        guard key != loadedKey || (!loading && Date().timeIntervalSince(fetched) >= (loadError == nil ? 1800 : 60)) else { return }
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
            let list:[FirestoneMulliganArchetype]
            if let hit = cache[url], Date().timeIntervalSince(hit.0) < 1800 {
                list = hit.1
                fetched = hit.0
            } else {
                list = try await Task.detached(priority:.utility) {
                    let (data,_) = try await FirestoneFeed.shared.read(url)
                    return try Self.decode(data,format:fmt,hero:classSlug)
                }.value
                guard token == generation, FirestoneAccess.constructed.enabled else { return }
                fetched = Date()
                if cache.count >= 4, let oldest = cache.min(by:{ $0.value.0 < $1.value.0 }) { cache[oldest.key] = nil }
                cache[url] = (fetched,list)
            }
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
            guard out.keys.contains(where:{ deckCards[$0] != nil }) else {
                games = 0
                loadError = "当前牌表没有匹配的起手样本"
                return
            }
            rates = out
        } catch {
            if token == generation { fetched = Date(); loadError = "留牌统计暂不可用" }
        }
    }
}
