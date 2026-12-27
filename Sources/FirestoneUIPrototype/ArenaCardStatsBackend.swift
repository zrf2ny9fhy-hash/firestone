import Foundation
import SwiftUI
import Combine

struct ArenaCardStatRow: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let totalDrawn: Int
    let drawnWR: Double?
    let pickDelta: Double
    let totalOffered: Int
    let pickRate: Double?
    let pickRate6Plus: Double?
    let playerClass: String
    let cardClass: String
    let cardType: String
    var deckWR: Double? = nil
    var mulliganWR: Double? = nil
    var keptPct: Double? = nil
    var totalGames: Int? = nil
    var rarity: String? = nil
    var highOffers:Int? = nil
}

enum ArenaCardSort: String {
    case name, cost, totalDrawn, drawnWR, pickDelta, totalOffered, pickRate, pickRate6Plus, deckWR, totalGames, mulliganWR, keptPct
}

@MainActor
final class ArenaCardStatsBackend: ObservableObject {
    @Published var arenaType = "Underground Arena" { didSet { if subscription != nil { rebuild() } } }
    @Published var patchFilter = "最近补丁" { didSet { if subscription != nil { rebuild() } } }
    @Published var classFilter = "All classes" { didSet { if subscription != nil { rebuild() } } }
    @Published var cardClassFilter = "All card classes"
    @Published var cardTypeFilter = "All card types"
    @Published var advancedStats = true {
        didSet {
            if !advancedStats && [.mulliganWR,.keptPct,.pickRate6Plus,.totalOffered,.totalDrawn,.pickDelta].contains(sort) {
                sort = .deckWR
                sortAscending = false
            }
        }
    }
    @Published var useClassIcons = true
    @Published var query = ""
    @Published var sort: ArenaCardSort = .drawnWR
    @Published var sortAscending = false
    @Published var isLoading = false
    @Published private(set) var rows: [ArenaCardStatRow] = []
    @Published private(set) var firestoneRows: [ArenaCardStatRow]? = nil
    @Published private(set) var localGames = 0
    @Published private(set) var cardUpdated = ""
    var sourceSummary:String {
        if pending { return "读取公开数据…" }
        guard let firestoneRows else {
            return "公开数据暂不可用 · 本机对局 \(localGames.formatted()) · 选牌 \(totalCardsDrafted.formatted())"
        }
        let offers = firestoneRows.reduce(0) { $0 + $1.totalOffered }
        return "Firestone · 提供 \(offers.formatted()) 次 · 选取 \(totalCardsDrafted.formatted()) 次" +
            (cardUpdated.isEmpty ? " · 缺少对局统计" : "")
    }
    @Published private(set) var totalCardsDrafted = 0

    let arenaOptions = ["All Arena", "Underground Arena", "Arena"]
    let patchOptions = ["最近补丁", "Past 20 days", "Current season", "Past 7 days", "Past 3 days"]
    let classOptions = ["All classes", "Death Knight", "Demon Hunter", "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]
    let cardClassOptions = ["All card classes", "Only neutral", "Exclude neutral"]
    let cardTypeOptions = ["All card types", "Minion", "Spell", "Weapon"]

    private var cardsByID: [String: RefCard] = [:]
    private var subscription: AnyCancellable?

    private let overlayOnly:Bool
    private let readFeed:(URLRequest) async throws -> (Data,URLResponse)
    init(fixtures: Bool = false,overlayOnly:Bool = false,readFeed:@escaping (URLRequest) async throws -> (Data,URLResponse) = { request in
        guard FirestoneAccess.arena.enabled else { throw URLError(.noPermissionsToReadFile) }
        guard let url = request.url else { throw URLError(.badURL) }
        return try await FirestoneFeed.shared.read(url)
    }) {
        self.readFeed = readFeed
        self.overlayOnly = overlayOnly
        if overlayOnly { return }
        if fixtures { rows = MockArenaCardData.rows; localGames = 553255; totalCardsDrafted = 940833; return }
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
            return (classFilter == "All classes" || r.heroClass == classFilter) && modeOK && patchOK(r, book: book, now: now)
        }
        var offered = [String: Int](), picked = [String: Int]()
        var offered6 = [String: Int](), picked6 = [String: Int]()
        var gamesN = [String: Int](), gamesW = [String: Int]()
        var drawnN = [String: Int](), drawnW = [String: Int]()

        for run in chosen {
            for pick in run.picks ?? [] {
                for id in pick.offered { offered[id, default: 0] += 1 }
                picked[pick.selected, default: 0] += 1
                if run.wins >= 6 {
                    for id in pick.offered { offered6[id, default: 0] += 1 }
                    picked6[pick.selected, default: 0] += 1
                }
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
        localGames = chosen.reduce(0) { $0 + $1.games.filter { $0.won != nil }.count }
        totalCardsDrafted = chosen.reduce(0) { $0 + ($1.picks?.count ?? 0) }
        rows = offered.keys.map { id in
            let c = OfficialCardCatalog.shared.reference(id,fallback:cardsByID[id])
            let gN = gamesN[id] ?? 0, gW = gamesW[id] ?? 0
            let dN = drawnN[id] ?? 0, dW = drawnW[id] ?? 0
            let off = offered[id] ?? 0, pk = picked[id] ?? 0
            let o6 = offered6[id] ?? 0, p6 = picked6[id] ?? 0
            return ArenaCardStatRow(id: id, name: OfficialCardCatalog.shared.name(id) ?? c?.name ?? id, cost: c?.cost ?? 0,
                totalDrawn: dN, drawnWR: ArenaCommunity.rate(dW,dN), pickDelta: (ArenaCommunity.rate(p6,o6) ?? 0) - (ArenaCommunity.rate(pk,off) ?? 0),
                totalOffered: off, pickRate: off > 0 ? Double(pk) / Double(off) * 100 : 0,
                pickRate6Plus: ArenaCommunity.rate(p6,o6),
                playerClass: classFilter, cardClass: c?.classes?.first ?? (c == nil ? "" : "Neutral"),
                cardType: c?.type.capitalized ?? "", deckWR: gN > 0 ? Double(gW) / Double(gN) * 100 : nil,
                mulliganWR: nil, keptPct: nil, totalGames: gN, rarity: c?.rarity)
        }
    }

    var filteredRows: [ArenaCardStatRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = (firestoneRows ?? rows).filter { row in
            (needle.isEmpty || row.name.localizedCaseInsensitiveContains(needle) || row.id.localizedCaseInsensitiveContains(needle))
                && (classFilter == "All classes" || row.playerClass == classFilter)
                && (cardClassFilter == "All card classes" || (cardClassFilter == "Only neutral" ? row.cardClass.uppercased() == "NEUTRAL" : !row.cardClass.isEmpty && row.cardClass.uppercased() != "NEUTRAL"))
                && (cardTypeFilter == "All card types" || row.cardType.lowercased() == cardTypeFilter.lowercased())
        }
        func numeric(_ row:ArenaCardStatRow) -> Double? {
            switch sort {
            case .name: return nil
            case .cost: return Double(row.cost)
            case .totalDrawn: return Double(row.totalDrawn)
            case .totalOffered: return Double(row.totalOffered)
            case .totalGames: return row.totalGames.map(Double.init)
            case .drawnWR: return row.drawnWR
            case .pickRate: return row.pickRate
            case .pickRate6Plus: return row.pickRate6Plus
            case .pickDelta: return row.pickRate6Plus.flatMap { high in row.pickRate.map { high - $0 } }
            case .deckWR: return row.deckWR
            case .mulliganWR: return row.mulliganWR
            case .keptPct: return row.keptPct
            }
        }
        return filtered.sorted { a,b in
            let x = numeric(a), y = numeric(b)
            if x == y {
                let order = a.name.localizedCaseInsensitiveCompare(b.name)
                if order == .orderedSame { return a.id < b.id }
                return sort == .name && !sortAscending ? order == .orderedDescending : order == .orderedAscending
            }
            guard let x else { return false }
            guard let y else { return true }
            return sortAscending ? x < y : x > y
        }
    }

    func sortBy(_ column: ArenaCardSort) {
        if sort == column { sortAscending.toggle() }
        else { sort = column; sortAscending = false }
    }

    private var request = UUID()
    @Published private(set) var played = [String:Int]()
    @Published var updated = ""
    @Published var pending = false
    private var firestoneCache: [String: (rows:[ArenaCardStatRow], picked:Int, cardsDate:String, date:String, played:[String:Int], fetched:Date)] = [:]
    private var firestoneContext: String {
        if classFilter == "All classes" { return "global" }
        return classFilter.lowercased().replacingOccurrences(of: " ", with: "")
    }

    nonisolated private static func draft(_ data:Data,context:String) async -> FirestoneArenaDraftResponse? {
        guard let feed = try? JSONDecoder().decode(FirestoneArenaDraftResponse.self,from:data),
              matches(feed.context,context:context), FirestoneFeed.recent(feed.lastUpdateDate),
              feed.stats.contains(where:{ ($0.statsByWins["0"]?.offered ?? 0) > 0 }),
              Set(feed.stats.map(\.cardId)).count == feed.stats.count else { return nil }
        return feed
    }
    nonisolated private static func matchesFeed(_ data:Data,context:String) async -> FirestoneArenaCardResponse? {
        guard let feed = try? JSONDecoder().decode(FirestoneArenaCardResponse.self,from:data),
              matches(feed.context,context:context), FirestoneFeed.recent(feed.lastUpdated),
              feed.stats?.isEmpty == false else { return nil }
        return feed
    }

    nonisolated static func matches(_ returned:String,context:String) -> Bool {
        let key = returned.lowercased()
        return key == context || (context != "global" && key.hasPrefix(context+"-hero_"))
    }

    func loadFirestoneStatsIfNeeded(force:Bool = false) async {
        let token = [arenaType, patchFilter, classFilter].joined(separator: "|")
        let ticket = UUID()
        request = ticket
        updated = ""
        cardUpdated = ""
        firestoneRows = nil
        played = [:]
        pending = true
        defer { if request == ticket { pending = false } }
        if !force, let cached = firestoneCache[token], Date().timeIntervalSince(cached.fetched) < 300 {
            firestoneRows = cached.rows
            totalCardsDrafted = cached.picked
            cardUpdated = cached.cardsDate
            updated = cached.date
            played = cached.played
            return
        }
        if !overlayOnly { rebuild() }
        let path = ArenaCommunity.path(mode:arenaType,patch:patchFilter)
        let context = firestoneContext
        guard let url = URL(string: "https://static.zerotoheroes.com/api/arena/stats/draft/\(path)/\(context).gz.json?v=6") else { return }
        guard let (data, res) = try? await readFeed(URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData)),
              (res as? HTTPURLResponse)?.statusCode == 200,
              let response = await Self.draft(data,context:context) else {
            return
        }
        guard request == ticket, !Task.isCancelled else { return }
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions.insert(.withFractionalSeconds)
        func dateLabel(_ raw:String) -> String {
            (fmt.date(from:raw) ?? ISO8601DateFormatter().date(from:raw))?.formatted(date:.abbreviated,time:.shortened) ?? raw
        }
        var cardStamp = ""
        var cardStats: [String: FirestoneArenaCardNumbers] = [:]
        if let cu = URL(string: "https://static.zerotoheroes.com/api/arena/stats/cards/\(path)/\(context).gz.json?v=6"),
           let (cd, http) = try? await readFeed(URLRequest(url:cu,cachePolicy:.reloadIgnoringLocalCacheData)),
           (http as? HTTPURLResponse)?.statusCode == 200,
           let cResp = await Self.matchesFeed(cd,context:context) {
            cardStamp = dateLabel(cResp.lastUpdated)
            for row in cResp.stats ?? [] { if let n = row.stats { cardStats[row.cardId] = n } }
        }
        guard request == ticket, !Task.isCancelled else { return }
        guard request == ticket, !Task.isCancelled else { return }
        played = cardStats.compactMapValues(\.played)
        var pickedSum = 0
        let mapped: [ArenaCardStatRow] = response.stats.map { st in
            let b0 = st.statsByWins["0"]
            let b6 = st.statsByWins["6"]
            let offered = b0?.offered ?? 0, picked = b0?.picked ?? 0
            pickedSum += picked
            let rate = ArenaCommunity.rate(picked,offered)
            let high = ArenaCommunity.rate(b6?.picked,b6?.offered)
            let c = overlayOnly ? nil : OfficialCardCatalog.shared.reference(st.cardId,fallback:cardsByID[st.cardId])
            let n = cardStats[st.cardId]
            return ArenaCardStatRow(id: st.cardId,
                name: overlayOnly ? st.cardId : OfficialCardCatalog.shared.name(st.cardId) ?? c?.name ?? st.cardId,
                cost: c?.cost ?? 0, totalDrawn: n?.drawn ?? 0,
                drawnWR: ArenaCommunity.rate(n?.drawnThenWin,n?.drawn),
                pickDelta: (high ?? 0) - (rate ?? 0), totalOffered: offered, pickRate: rate, pickRate6Plus: high,
                playerClass: classFilter == "All classes" ? "" : classFilter,
                cardClass: c?.classes?.first ?? (c == nil ? "" : "Neutral"),
                cardType: c?.type.capitalized ?? "",
                deckWR: ArenaCommunity.rate(n?.decksWithCardThenWin,n?.decksWithCard),
                mulliganWR: ArenaCommunity.rate(n?.inHandAfterMulliganThenWin,n?.inHandAfterMulligan),
                keptPct: ArenaCommunity.rate(n?.keptInMulligan,n?.drawnBeforeMulligan),
                totalGames: n?.decksWithCard, rarity: c?.rarity, highOffers:b6?.offered)
        }
        firestoneRows = mapped
        updated = dateLabel(response.lastUpdateDate)
        if !cardStats.isEmpty {
            cardUpdated = cardStamp
            firestoneCache[token] = (mapped,pickedSum,cardStamp,updated,played,Date())
        }
        totalCardsDrafted = pickedSum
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
    let context:String
    let stats: [FirestoneArenaDraftStat]
}


private struct FirestoneArenaCardNumbers: Decodable {
    let played: Int?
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
    let context,lastUpdated:String
    let stats: [FirestoneArenaCardRow]?
}
