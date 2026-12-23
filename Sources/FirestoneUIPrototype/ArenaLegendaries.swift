import Foundation
import SwiftUI
import Combine

struct ArenaOfficialCard: Decodable {
    let id: String
    let name: String
    let cost: Int?
    let rarity: String?
    let type: String?
}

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

    var pickRate: Double { offered > 0 ? Double(picked) / Double(offered) * 100 : 0 }
    var pickRate6: Double { offeredHighWins > 0 ? Double(pickedHighWins) / Double(offeredHighWins) * 100 : 0 }
    var avgWins: Double { picked > 0 ? Double(totalWinsWhenPicked) / Double(picked) : 0 }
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

    private var cache: [String: Resp] = [:]

    private func period(_ patch: String) -> String {
        switch patch {
        case "All time": return "past-20"
        case "Past 7 days": return "past-7"
        case "Past 3 days": return "past-3"
        case "Current season": return "current-season"
        default: return "last-patch"
        }
    }

    func load(cards: [RefCard], arenaType: String, patch: String, classFilter: String) async {
        isLoading = true; error = nil
        let mode = arenaType == "Arena" ? "arena" : "arena-underground"
        let urlStr = "https://static.zerotoheroes.com/api/arena/stats/legendary-buckets/\(mode)/\(period(patch)).gz.json?v=1"
        defer { isLoading = false }
        do {
            let resp: Resp
            if let hit = cache[urlStr] { resp = hit }
            else {
                guard let url = URL(string: urlStr) else { error = "Bad URL"; return }
                let (data, _) = try await URLSession.shared.data(from: url)
                resp = try JSONDecoder().decode(Resp.self, from: data)
                cache[urlStr] = resp
            }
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
            dataPoints = resp.dataPoints
            legendaryCount = bs.count
            lastUpdate = resp.lastUpdateDate ?? ""
            let missing = Set(rows.flatMap { r in [String(r.id.split(separator: "|").first ?? "")] + r.packageCardIds }).filter { byID[$0] == nil && !$0.isEmpty }
            if !missing.isEmpty, officialCards.isEmpty {
                await loadOfficialCards()
            }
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
            self.error = "Legendaries 数据加载失败"
            rows = []
        }
    }

    private func loadOfficialCards() async {
        guard let url = URL(string: "https://api.hearthstonejson.com/v1/latest/zhCN/cards.collectible.json"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let arr = try? JSONDecoder().decode([ArenaOfficialCard].self, from: data) else { return }
        officialCards = Dictionary(uniqueKeysWithValues: arr.map { ($0.id, $0) })
    }
}
