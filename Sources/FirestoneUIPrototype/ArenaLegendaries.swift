import Foundation
import SwiftUI
import Combine

struct ArenaLegendaryRow: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let cardType: String
    let packageCardIds: [String]
    let offered: Int
    let picked: Int
    let offeredHighWins: Int
    let pickedHighWins: Int
    let totalWinsWhenPicked: Int
    let playerClass: String

    var pickRate: Double? { ArenaCommunity.rate(picked,offered) }
    var pickRate6: Double? { ArenaCommunity.rate(pickedHighWins,offeredHighWins) }
    var avgWins: Double? { picked > 0 ? Double(totalWinsWhenPicked) / Double(picked) : nil }
}

@MainActor
final class ArenaLegendariesBackend: ObservableObject {
    @Published private(set) var rows: [ArenaLegendaryRow] = []
    @Published private(set) var dataPoints = 0
    @Published private(set) var legendaryCount = 0
    @Published private(set) var lastUpdate = ""
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?
    @Published private(set) var officialCards: [String: ArenaOfficialCard] = [:]

    private struct Resp: Decodable {
        let lastUpdateDate: String?
        let dataPoints: Int
        let buckets: [Bucket]
    }
    private struct Bucket: Decodable {
        let legendaryCardId: String
        let packageCardIds: [String]
        let playerClass: String
        let offered: Int
        let picked: Int
        let offeredHighWins: Int
        let pickedHighWins: Int
        let totalWinsWhenPicked: Int
    }

    private var cache: [String: (data:Resp,fetched:Date)] = [:]

    private var request = UUID()
    func load(cards: [RefCard], arenaType: String, patch: String, classFilter: String) async {
        guard FirestoneAccess.legendaryBuckets.enabled else { error = FirestoneAccess.pending; return }
        let ticket = UUID()
        request = ticket
        isLoading = true; error = nil
        dataPoints = 0; legendaryCount = 0; lastUpdate = ""
        let path = ArenaCommunity.path(mode:arenaType,patch:patch)
        let urlStr = "https://static.zerotoheroes.com/api/arena/stats/legendary-buckets/\(path).gz.json?v=1"
        defer { if ticket == request { isLoading = false } }
        do {
            let resp: Resp
            if let hit = cache[urlStr], Date().timeIntervalSince(hit.fetched) < 300 { resp = hit.data }
            else {
                guard let url = URL(string: urlStr) else { error = "Bad URL"; return }
                let (data, _) = try await URLSession.shared.data(for: URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData))
                resp = try JSONDecoder().decode(Resp.self, from: data)
                guard ticket == request, !Task.isCancelled else { return }
                cache[urlStr] = (resp,Date())
            }
            guard ticket == request, !Task.isCancelled else { return }
            let code: String
            if classFilter == "All classes" { code = "ALL" }
            else { code = classFilter.uppercased().replacingOccurrences(of: " ", with: "") }
            let byID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
            let bs = resp.buckets.filter { $0.playerClass == code }
            rows = bs.map { b in
                let c = byID[b.legendaryCardId]
                return ArenaLegendaryRow(id: b.legendaryCardId + "|" + b.packageCardIds.joined(separator: ","),
                    name: c?.name ?? b.legendaryCardId, cost: c?.cost ?? 0, cardType: c?.type.capitalized ?? "",
                    packageCardIds: b.packageCardIds, offered: b.offered, picked: b.picked,
                    offeredHighWins: b.offeredHighWins, pickedHighWins: b.pickedHighWins,
                    totalWinsWhenPicked: b.totalWinsWhenPicked, playerClass: b.playerClass)
            }
            dataPoints = bs.reduce(0) { $0 + $1.picked }
            legendaryCount = bs.count
            lastUpdate = resp.lastUpdateDate ?? ""
            if officialCards.isEmpty { await loadOfficialCards() }
            guard ticket == request, !Task.isCancelled else { return }
            if !officialCards.isEmpty {
                rows = rows.map { r in
                    let cid = String(r.id.split(separator: "|").first ?? "")
                    guard let o = officialCards[cid] else { return r }
                    return ArenaLegendaryRow(id: r.id, name: o.name, cost: o.cost ?? 0,
                        cardType: (o.type ?? r.cardType).capitalized, packageCardIds: r.packageCardIds,
                        offered: r.offered, picked: r.picked, offeredHighWins: r.offeredHighWins,
                        pickedHighWins: r.pickedHighWins, totalWinsWhenPicked: r.totalWinsWhenPicked, playerClass: r.playerClass)
                }
            }
        } catch {
            guard ticket == request, !Task.isCancelled else { return }
            self.error = "传说卡牌数据加载失败"
            rows = []
        }
    }

    private func loadOfficialCards() async {
        await OfficialCardCatalog.shared.loadIfNeeded()
        officialCards = OfficialCardCatalog.shared.byID
    }
}
