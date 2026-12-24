import Foundation
import SwiftUI
import Combine

struct ArenaCardStatRow: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let totalDrawn: Int
    let drawnWR: Double
    let pickDelta: Double
    let totalOffered: Int
    let pickRate: Double
    let pickRate6Plus: Double
    let playerClass: String
    let cardClass: String
    let cardType: String
    var deckWR: Double? = nil
    var mulliganWR: Double? = nil
    var keptPct: Double? = nil
    var totalGames: Int = 0
    var rarity: String? = nil
}

enum ArenaCardSort: String {
    case name, cost, totalDrawn, drawnWR, pickDelta, totalOffered, pickRate, pickRate6Plus, deckWR, totalGames, mulliganWR, keptPct
}

@MainActor
final class ArenaCardStatsBackend: ObservableObject {
    @Published var arenaType = "Underground Arena" { didSet { if subscription != nil { rebuild() } } }
    @Published var patchFilter = "最近补丁" { didSet { if subscription != nil { rebuild() } } }
    @Published var classFilter = "All classes"
    @Published var cardClassFilter = "All card classes"
    @Published var cardTypeFilter = "All card types"
    @Published var advancedStats = false
    @Published var useClassIcons = true
    @Published var query = ""
    @Published var sort: ArenaCardSort = .drawnWR
    @Published var sortAscending = false
    @Published var isLoading = false
    @Published private(set) var rows: [ArenaCardStatRow] = []
    @Published private(set) var firestoneRows: [ArenaCardStatRow]? = nil
    @Published private(set) var totalGames = 0
    @Published private(set) var totalCardsDrafted = 0

    let arenaOptions = ["All Arena", "Underground Arena", "Arena"]
    let patchOptions = ["最近补丁", "Past 20 days", "Current season", "Past 7 days", "Past 3 days"]
    let classOptions = ["All classes", "Death Knight", "Demon Hunter", "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]
    let cardClassOptions = ["All card classes", "Only neutral", "Exclude neutral"]
    let cardTypeOptions = ["All card types", "Minion", "Spell", "Weapon"]

    private var cardsByID: [String: RefCard] = [:]
    private var subscription: AnyCancellable?

    init(fixtures: Bool = false) {
        if fixtures { rows = MockArenaCardData.rows; totalGames = 553255; totalCardsDrafted = 940833; return }
        rebuild()
        subscription = ArenaStore.shared.$book.sink { [weak self] book in self?.rebuild(book) }
    }

    func attachCards(_ cards: [RefCard]) {
        cardsByID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
        rebuild()
    }

    private func patchOK(_ r: DraftRun, book: DraftBook, now: Date) -> Bool {
        let age = Int(now.timeIntervalSince(r.created) / 86400)
        if patchFilter == "All time" { return true }
        if patchFilter == "Current season" { return !book.season.isEmpty && r.season == book.season }
        if patchFilter == "Past 7 days" { return age <= 7 }
        if patchFilter == "Past 3 days" { return age <= 3 }
        if patchFilter == "Past 20 days" { return age <= 20 }
        if patchFilter == "最近补丁" { return r.patch?.isEmpty == false && r.patch == book.runs.max(by: { $0.created < $1.created })?.patch }
        return r.patch == patchFilter
    }

    func rebuild(_ snapshot:DraftBook? = nil) {
        guard firestoneRows == nil else { return }
        let book = snapshot ?? ArenaStore.shared.book
        let now = Date()
        let chosen = book.runs.filter { r in
            let modeOK = arenaType == "All Arena" || (arenaType == "Underground Arena" ? r.mode == "Underground" : r.mode == arenaType)
            return modeOK && patchOK(r, book: book, now: now)
        }
        var offered = [String: Int](), picked = [String: Int]()
        var offered6 = [String: Int](), picked6 = [String: Int]()
        var gamesN = [String: Int](), gamesW = [String: Int]()
        var drawnN = [String: Int](), drawnW = [String: Int]()
        var byClass = [String: String](), costs = [String: Int]()
        for run in chosen {
            for pick in run.picks ?? [] {
                for id in pick.offered { offered[id, default: 0] += 1 }
                picked[pick.selected, default: 0] += 1
                if run.wins >= 6 {
                    for id in pick.offered { offered6[id, default: 0] += 1 }
                    picked6[pick.selected, default: 0] += 1
                }
                byClass[pick.selected] = run.heroClass
            }
            for g in run.games where g.won != nil {
                let won = g.won == true
                for id in Set(g.deck ?? []) {
                    gamesN[id, default: 0] += 1
                    if won { gamesW[id, default: 0] += 1 }
                }
                for id in Set(g.draws ?? []) {
                    drawnN[id, default: 0] += 1
                    if won { drawnW[id, default: 0] += 1 }
                }
            }
        }
        totalGames = chosen.reduce(0) { $0 + $1.games.filter { $0.won != nil }.count }
        totalCardsDrafted = chosen.reduce(0) { $0 + ($1.picks?.count ?? 0) }
        rows = offered.keys.map { id in
            let c = cardsByID[id]
            costs[id] = c?.cost ?? 0
            let gN = gamesN[id] ?? 0, gW = gamesW[id] ?? 0
            let dN = drawnN[id] ?? 0, dW = drawnW[id] ?? 0
            let off = offered[id] ?? 0, pk = picked[id] ?? 0
            let o6 = offered6[id] ?? 0, p6 = picked6[id] ?? 0
            return ArenaCardStatRow(id: id, name: OfficialCardCatalog.shared.name(id) ?? c?.name ?? id, cost: c?.cost ?? 0,
                totalDrawn: dN, drawnWR: dN > 0 ? Double(dW) / Double(dN) * 100 : 0, pickDelta: 0,
                totalOffered: off, pickRate: off > 0 ? Double(pk) / Double(off) * 100 : 0,
                pickRate6Plus: o6 > 0 ? Double(p6) / Double(o6) * 100 : 0,
                playerClass: byClass[id] ?? "", cardClass: c?.classes?.first ?? (c == nil ? "" : "Neutral"),
                cardType: c?.type.capitalized ?? "", deckWR: gN > 0 ? Double(gW) / Double(gN) * 100 : nil,
                mulliganWR: nil, keptPct: nil, totalGames: gN, rarity: c?.rarity)
        }
    }

    var filteredRows: [ArenaCardStatRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = (firestoneRows ?? rows).filter { row in
            (needle.isEmpty || row.name.localizedCaseInsensitiveContains(needle) || row.id.localizedCaseInsensitiveContains(needle))
                && (classFilter == "All classes" || row.playerClass == classFilter)
                && (cardClassFilter == "All card classes" || (cardClassFilter == "Only neutral" ? row.cardClass.uppercased() == "NEUTRAL" : row.cardClass.uppercased() != "NEUTRAL"))
                && (cardTypeFilter == "All card types" || row.cardType.lowercased() == cardTypeFilter.lowercased())
        }
        return filtered.sorted { a, b in
            let ascending: Bool
            let equal: Bool
            switch sort {
            case .name: return sortAscending ? a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedDescending
            case .cost: equal = a.cost == b.cost; ascending = a.cost < b.cost
            case .totalDrawn: equal = a.totalDrawn == b.totalDrawn; ascending = a.totalDrawn < b.totalDrawn
            case .drawnWR: equal = a.drawnWR == b.drawnWR; ascending = a.drawnWR < b.drawnWR
            case .pickDelta: equal = a.pickDelta == b.pickDelta; ascending = a.pickDelta < b.pickDelta
            case .totalOffered: equal = a.totalOffered == b.totalOffered; ascending = a.totalOffered < b.totalOffered
            case .pickRate: equal = a.pickRate == b.pickRate; ascending = a.pickRate < b.pickRate
            case .pickRate6Plus: equal = a.pickRate6Plus == b.pickRate6Plus; ascending = a.pickRate6Plus < b.pickRate6Plus
            case .deckWR: equal = (a.deckWR ?? -1) == (b.deckWR ?? -1); ascending = (a.deckWR ?? -1) < (b.deckWR ?? -1)
            case .totalGames: equal = a.totalGames == b.totalGames; ascending = a.totalGames < b.totalGames
            case .mulliganWR: equal = (a.mulliganWR ?? -1) == (b.mulliganWR ?? -1); ascending = (a.mulliganWR ?? -1) < (b.mulliganWR ?? -1)
            case .keptPct: equal = (a.keptPct ?? -1) == (b.keptPct ?? -1); ascending = (a.keptPct ?? -1) < (b.keptPct ?? -1)
            }
            if equal { return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending }
            return sortAscending ? ascending : !ascending
        }
    }

    func sortBy(_ column: ArenaCardSort) {
        if sort == column { sortAscending.toggle() }
        else { sort = column; sortAscending = false }
    }

    private var firestoneToken = ""
    @Published private(set) var played = [String:Int]()
    @Published var updated = ""
    @Published var pending = false
    private var firestoneCache: [String: (rows:[ArenaCardStatRow], picked:Int, games:Int, date:String, played:[String:Int])] = [:]
    private var firestoneContext: String {
        if classFilter == "All classes" { return "global" }
        return classFilter.lowercased().replacingOccurrences(of: " ", with: "")
    }

    func loadFirestoneStatsIfNeeded() async {
        let token = [arenaType, patchFilter, classFilter].joined(separator: "|")
        if token == firestoneToken && firestoneRows != nil && !played.isEmpty { return }
        firestoneToken = token
        firestoneRows = nil
        played = [:]
        pending = true
        defer { if firestoneToken == token { pending = false } }
        if let cached = firestoneCache[token] {
            firestoneRows = cached.rows
            totalCardsDrafted = cached.picked
            totalGames = cached.games
            updated = cached.date
            played = cached.played
            return
        }
        rebuild()
        let path = ArenaCommunity.path(mode:arenaType,patch:patchFilter)
        let context = firestoneContext
        guard let url = URL(string: "https://static.zerotoheroes.com/api/arena/stats/draft/\(path)/\(context).gz.json?v=6") else { return }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(FirestoneArenaDraftResponse.self, from: data) else {
            return
        }
        guard firestoneToken == token, !Task.isCancelled else { return }
        var cardStats: [String: FirestoneArenaCardNumbers] = [:]
        if let cu = URL(string: "https://static.zerotoheroes.com/api/arena/stats/cards/\(path)/\(context).gz.json?v=6"),
           let (cd, _) = try? await URLSession.shared.data(from: cu),
           let cResp = try? JSONDecoder().decode(FirestoneArenaCardResponse.self, from: cd) {
            for row in cResp.stats ?? [] { if let n = row.stats { cardStats[row.cardId] = n } }
        }
        guard firestoneToken == token, !Task.isCancelled else { return }
        played = cardStats.compactMapValues(\.played)
        var pickedSum = 0
        let mapped: [ArenaCardStatRow] = response.stats.map { st in
            let b0 = st.statsByWins["0"]
            let b6 = st.statsByWins["6"] ?? st.statsByWins["3"]
            let offered = b0?.offered ?? 0, picked = b0?.picked ?? 0
            pickedSum += picked
            let rate = offered > 0 ? Double(picked) / Double(offered) * 100 : 0
            let high = (b6?.offered ?? 0) > 0 ? Double(b6!.picked) / Double(b6!.offered) * 100 : 0
            let c = OfficialCardCatalog.shared.reference(st.cardId,fallback:cardsByID[st.cardId])
            let n = cardStats[st.cardId]
            let drawnN = n?.drawn ?? 0, drawnW = n?.drawnThenWin ?? 0
            let deckN = n?.decksWithCard ?? 0, deckW = n?.decksWithCardThenWin ?? 0
            let handN = n?.inHandAfterMulligan ?? 0, handW = n?.inHandAfterMulliganThenWin ?? 0
            let beforeN = n?.drawnBeforeMulligan ?? 0, kept = n?.keptInMulligan ?? 0
            return ArenaCardStatRow(id: st.cardId,
                name: OfficialCardCatalog.shared.name(st.cardId) ?? c?.name ?? st.cardId,
                cost: c?.cost ?? 0, totalDrawn: drawnN,
                drawnWR: drawnN > 0 ? Double(drawnW) / Double(drawnN) * 100 : 0,
                pickDelta: high - rate, totalOffered: offered, pickRate: rate, pickRate6Plus: high,
                playerClass: classFilter == "All classes" ? "" : classFilter,
                cardClass: c?.classes?.first ?? (c == nil ? "" : "Neutral"),
                cardType: c?.type.capitalized ?? "",
                deckWR: deckN > 0 ? Double(deckW) / Double(deckN) * 100 : nil,
                mulliganWR: handN > 0 ? Double(handW) / Double(handN) * 100 : nil,
                keptPct: beforeN > 0 ? Double(kept) / Double(beforeN) * 100 : nil,
                totalGames: n?.inStartingDeck ?? 0, rarity: c?.rarity)
        }
        firestoneRows = mapped
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions.insert(.withFractionalSeconds)
        updated = fmt.date(from:response.lastUpdateDate)?.formatted(date:.abbreviated,time:.shortened) ?? String(response.lastUpdateDate.prefix(10))
        if !cardStats.isEmpty { firestoneCache[token] = (mapped,pickedSum,response.dataPoints ?? 0,updated,played) }
        totalCardsDrafted = pickedSum
        totalGames = response.dataPoints ?? 0
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 80_000_000)
        isLoading = false
    }
}

enum MockArenaCardData {
    static let rows: [ArenaCardStatRow] = [
        .init(id: "c1", name: "Drilly the Kid", cost: 4, totalDrawn: 12738, drawnWR: 68.2, pickDelta: -0.7, totalOffered: 873, pickRate: 46.3, pickRate6Plus: 45.5, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Minion"),
        .init(id: "c2", name: "Rheastrasza", cost: 8, totalDrawn: 7949, drawnWR: 65.6, pickDelta: -0.9, totalOffered: 475, pickRate: 49.5, pickRate6Plus: 48.6, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c3", name: "Trial by Fire", cost: 6, totalDrawn: 4535, drawnWR: 65.2, pickDelta: 3.2, totalOffered: 163, pickRate: 54.0, pickRate6Plus: 57.1, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c4", name: "Forge of Wills", cost: 3, totalDrawn: 5814, drawnWR: 64.6, pickDelta: 3.4, totalOffered: 268, pickRate: 47.0, pickRate6Plus: 50.4, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c5", name: "Velarok Windblade", cost: 3, totalDrawn: 7387, drawnWR: 64.5, pickDelta: 0.3, totalOffered: 752, pickRate: 39.0, pickRate6Plus: 39.3, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c6", name: "Prison of Yogg-Saron", cost: 7, totalDrawn: 8353, drawnWR: 63.6, pickDelta: 1.8, totalOffered: 869, pickRate: 39.2, pickRate6Plus: 41.0, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Spell"),
        .init(id: "c7", name: "Crusty the Crustacean", cost: 5, totalDrawn: 18264, drawnWR: 63.2, pickDelta: 5.0, totalOffered: 858, pickRate: 82.8, pickRate6Plus: 87.7, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c8", name: "Doctor Holli'dae", cost: 5, totalDrawn: 5464, drawnWR: 63.1, pickDelta: 1.4, totalOffered: 404, pickRate: 42.8, pickRate6Plus: 44.2, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c9", name: "Pop'gar the Putrid", cost: 4, totalDrawn: 5240, drawnWR: 63.1, pickDelta: -1.3, totalOffered: 402, pickRate: 46.5, pickRate6Plus: 45.2, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c10", name: "Chaos Creation", cost: 6, totalDrawn: 6844, drawnWR: 62.6, pickDelta: 0.4, totalOffered: 640, pickRate: 25.5, pickRate6Plus: 25.9, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c11", name: "Reska, the Pit Boss", cost: 20, totalDrawn: 1364, drawnWR: 62.5, pickDelta: 6.1, totalOffered: 164, pickRate: 45.1, pickRate6Plus: 51.2, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Minion"),
        .init(id: "c12", name: "Cerathine Fleetrunner", cost: 5, totalDrawn: 9708, drawnWR: 62.3, pickDelta: -0.8, totalOffered: 925, pickRate: 41.2, pickRate6Plus: 40.4, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c13", name: "Blast Charge", cost: 2, totalDrawn: 13664, drawnWR: 62.0, pickDelta: 2.1, totalOffered: 515, pickRate: 56.5, pickRate6Plus: 58.6, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c14", name: "Frostwyrm's Fury", cost: 7, totalDrawn: 977, drawnWR: 61.7, pickDelta: 14.3, totalOffered: 35, pickRate: 45.7, pickRate6Plus: 60.0, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell"),
        .init(id: "c15", name: "Sludge on Wheels", cost: 3, totalDrawn: 33108, drawnWR: 61.7, pickDelta: 2.5, totalOffered: 1364, pickRate: 59.0, pickRate6Plus: 61.5, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c16", name: "Waste Remover", cost: 4, totalDrawn: 19684, drawnWR: 61.6, pickDelta: 5.5, totalOffered: 1193, pickRate: 37.0, pickRate6Plus: 42.5, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c17", name: "Raid Boss Onyxia", cost: 10, totalDrawn: 9506, drawnWR: 61.5, pickDelta: 0.3, totalOffered: 862, pickRate: 39.6, pickRate6Plus: 39.8, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c18", name: "Odyn, Prime Designate", cost: 8, totalDrawn: 3251, drawnWR: 61.2, pickDelta: 0.7, totalOffered: 234, pickRate: 44.4, pickRate6Plus: 45.1, playerClass: "Death Knight", cardClass: "Neutral", cardType: "Minion"),
        .init(id: "c19", name: "Burrow Buster", cost: 5, totalDrawn: 48964, drawnWR: 61.1, pickDelta: 3.4, totalOffered: 2085, pickRate: 49.8, pickRate6Plus: 53.2, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Minion"),
        .init(id: "c20", name: "Contraband Stash", cost: 5, totalDrawn: 27789, drawnWR: 61.1, pickDelta: 5.9, totalOffered: 1524, pickRate: 45.5, pickRate6Plus: 51.4, playerClass: "Death Knight", cardClass: "Death Knight", cardType: "Spell")
    ]
}


private struct FirestoneArenaDraftBucket: Decodable {
    let offered: Int
    let picked: Int
}
private struct FirestoneArenaDraftStat: Decodable {
    let cardId: String
    let statsByWins: [String: FirestoneArenaDraftBucket]
}
private struct FirestoneArenaDraftResponse: Decodable {
    let lastUpdateDate: String
    let dataPoints: Int?
    let stats: [FirestoneArenaDraftStat]
}


private struct FirestoneArenaCardNumbers: Decodable {
    let played: Int?
    let inStartingDeck: Int?
    let decksWithCard: Int?
    let decksWithCardThenWin: Int?
    let drawnBeforeMulligan: Int?
    let keptInMulligan: Int?
    let inHandAfterMulligan: Int?
    let inHandAfterMulliganThenWin: Int?
    let drawn: Int?
    let drawnThenWin: Int?
}
private struct FirestoneArenaCardRow: Decodable {
    let cardId: String
    let stats: FirestoneArenaCardNumbers?
}
private struct FirestoneArenaCardResponse: Decodable {
    let stats: [FirestoneArenaCardRow]?
}
