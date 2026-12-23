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
    @Published private(set) var rates: [String: TrackerStatDatabase.OpeningRate] = [:]
    @Published private(set) var archetype = ""
    @Published private(set) var games = 0
    @Published private(set) var loading = false
    @Published private(set) var loadError: String?
    private var loadedKey = ""

    func load(format: String, classSlug: String, deckCards: [String: Int]) async {
        let key = format + "|" + classSlug + "|" + deckCards.keys.sorted().joined(separator: ",")
        guard key != loadedKey else { return }
        loadedKey = key
        rates = [:]
        archetype = ""
        games = 0
        loadError = nil
        guard !classSlug.isEmpty else { return }
        let fmt = format.lowercased().contains("wild") ? "wild" : "standard"
        guard let url = URL(string: "https://static.zerotoheroes.com/api/constructed/stats/archetypes/\(fmt)/legend/last-patch/mulligan-\(classSlug).gz.json") else { return }
        loading = true
        defer { loading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let list = try JSONDecoder().decode([FirestoneMulliganArchetype].self, from: data)
            guard !list.isEmpty else { loadError = "Firestone 无数据"; return }
            let selected = list.max { a, b in
                let ax = (a.coreCards ?? []).filter { deckCards[$0] != nil }.count
                let bx = (b.coreCards ?? []).filter { deckCards[$0] != nil }.count
                if ax == bx { return a.totalGames < b.totalGames }
                return ax < bx
            }!
            archetype = selected.name
            games = selected.totalGames
            let baseline = selected.winrate ?? 0
            var out = [String: TrackerStatDatabase.OpeningRate]()
            for c in selected.cardsData ?? [] {
                let keep = c.drawnBeforeMulligan > 0 ? Double(c.keptInMulligan) / Double(c.drawnBeforeMulligan) * 100 : 0
                let impact: Double? = c.inHandAfterMulligan > 0
                    ? (Double(c.inHandAfterMulliganThenWin) / Double(c.inHandAfterMulligan) - baseline) * 100 : nil
                out[c.cardId] = .init(games: c.drawnBeforeMulligan, kept: keep, impact: impact)
            }
            rates = out
        } catch {
            loadError = error.localizedDescription
        }
    }
}
