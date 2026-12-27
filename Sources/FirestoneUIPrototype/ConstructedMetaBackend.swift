import Foundation
import SwiftUI

struct MetaCardEntry: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
    let isLegendary: Bool
}

struct MetaDeckRow: Identifiable, Hashable, Codable {
    let id: String
    let heroClass: String
    let archetype: String
    let cost: Int
    let winrate: Double
    let games: Int
    let detail: MetaDeckDetail
    var deckCode:String? = nil
    var knownCost:Bool? = nil
    var wins:Int? = nil
    var displayName:String {
        StatFrame.slug(archetype) == StatFrame.slug(heroClass) ? arenaClassZh(heroClass)+"（未细分）" : archetype
    }

    var cardIDs:Set<String> {
        if let deckCode, let deck = LiveDeck.decode(deckCode,name:"") { return Set(deck.cards.keys) }
        func counts(_ cards:[MetaCardEntry]) -> [String:Int] {
            Dictionary(cards.map { ($0.id.components(separatedBy:"-").last ?? $0.id,$0.count) },uniquingKeysWith:+)
        }
        var cards = counts(detail.coreCards)
        for (id,n) in counts(detail.removedCards) { cards[id,default:0] -= n }
        for (id,n) in counts(detail.addedCards) { cards[id,default:0] += n }
        return Set(cards.compactMap { $0.value > 0 ? $0.key : nil })
    }

    // Lower bound of the two-sided 95% Wilson score interval.
    static func conservative(_ percent:Double, games:Int) -> Double {
        guard games > 0 else { return 0 }
        let n = Double(games), p = percent/100, z = 1.96
        return 100 * max(0,(p + z*z/(2*n) - z*sqrt((p*(1-p) + z*z/(4*n))/n))/(1+z*z/n))
    }
    var winrateLabel: String { String(format: "%.1f%%", winrate) }
}

struct MetaDeckDetail: Hashable, Codable {
    let format: String
    let coreCards: [MetaCardEntry]
    let removedCards: [MetaCardEntry]
    let addedCards: [MetaCardEntry]
}

struct MetaDeckSnapshot: Codable {
    let source: String
    let lastUpdated: String
    let dataPoints: Int
    let decks: [MetaDeckRow]
}

@MainActor
final class ConstructedMetaBackend: ObservableObject {
    @Published var rows: [MetaDeckRow] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var sourceLabel = ""
    @Published var format = "标准模式"
    @Published var patch = "最新补丁"
    @Published var rank = "传说"
    @Published var heroClass = "所有职业"
    @Published var archetype = "所有类型"
    @Published var heroClasses: Set<String> = []     // multi-select (empty = all)
    @Published var archetypes: Set<String> = []      // multi-select (empty = all)
    @Published var minGames = "200 场对局"
    @Published var dust = "不限奥术之尘"
    @Published var conservativeWinrate = false

    let formatOptions = ["标准模式", "狂野模式"]
    let minGamesOptions = ["200 场对局", "300 场对局", "400 场对局"]
    let dustOptions = ["不限奥术之尘", "≤ 5000 奥术之尘", "≤ 10000 奥术之尘", "≤ 20000 奥术之尘"]
    let patchOptions = ["最新补丁", "过去 3 天", "过去 7 天", "过去 20 天"]
    let rankOptions = ["传说", "钻石"]
    @Published var selectedCards = Set<String>()
    private(set) var cardOptions = [MetaMultiFilterOption]()
    private var index = [String:Set<String>]()
    private var ticket = UUID()
    private var customURL:String {
        (UserDefaults.standard.string(forKey:Self.apiURLKey) ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
    }
    var custom:Bool {
        !customURL.isEmpty && FirestoneAccess.constructed.preference() == .legacy
    }
    private var fallback = false
    var scope:String {
        let period = ["过去 3 天":"past-3","过去 7 天":"past-7","过去 20 天":"past-20"][patch] ?? "last-patch"
        return [format == "狂野模式" || format == "Wild" ? "wild" : "standard",rank == "钻石" ? "diamond" : "legend", period].joined(separator:"/")
    }
    private var loadedScope:String?
    private var usingFixtures = false
    var personal:Bool { !usingFixtures && !custom && (fallback || !FirestoneAccess.constructed.enabled) }
    func highlights(_ group:[MetaDeckRow]) -> MetaHighlights { MetaHighlights(group) { index[$0.id] ?? $0.cardIDs } }

    func loadPersonal(_ games:[LocalGame]) {
        fallback = true
        var seen = Set<String>()
        let fmt = scope.hasPrefix("wild/") ? "Wild" : "Standard"
        let ranked = games.filter { $0.type == "GT_RANKED" && $0.deck.format == fmt && $0.won != nil && seen.insert($0.id).inserted }
        let decks = Dictionary(grouping:ranked,by:\.deck.id).compactMap { id, matches -> MetaDeckRow? in
            guard let deck = matches.first?.deck else { return nil }
            let wins = matches.filter { $0.won == true }.count
            let cards = deck.cards.map { MetaCardEntry(id:$0.id,name:$0.name,cost:$0.cost,count:$0.count,isLegendary:$0.isLegendary) }
            let code = id.hasPrefix("live-") ? String(id.dropFirst(5)) : nil
            return MetaDeckRow(id:id,heroClass:ArenaCommunity.hero(StatFrame.slug(deck.heroClass)),archetype:deck.deckName,
                cost:0,winrate:Double(wins)*100/Double(matches.count),games:matches.count,
                detail:.init(format:fmt,coreCards:[],removedCards:[],addedCards:cards),deckCode:code,knownCost:false,wins:wins)
        }
        ticket = UUID()
        isLoading = false
        loadedScope = scope
        dust = "不限奥术之尘"
        loadError = nil
        apply(.init(source:"本机",lastUpdated:Date().formatted(date:.numeric,time:.shortened),dataPoints:ranked.count,decks:decks),
              suffix:"来源 · 本机天梯 · 全时段 · 按套牌名称分组")
    }

    nonisolated static func decodeOverview(_ data:Data,key:String) throws -> FirestoneMetaOverview {
        let overview = try JSONDecoder().decode(FirestoneMetaOverview.self,from:data)
        guard [overview.format,overview.rankBracket,overview.timePeriod].joined(separator:"/") == key else {
            throw URLError(.cannotParseResponse)
        }
        return overview
    }
    func displayedRate(_ row:MetaDeckRow) -> Double {
        conservativeWinrate ? MetaDeckRow.conservative(row.winrate,games:row.games) : row.winrate
    }

    var heroClassOptions: [String] { ["所有职业"] + Array(Set(rows.map { $0.heroClass })).sorted() }
    var archetypeOptions: [String] { ["所有类型"] + Array(Set(rows.map { $0.archetype })).sorted() }

    var filteredRows: [MetaDeckRow] {
        let fmt = format == "标准模式" ? "Standard" : (format == "狂野模式" ? "Wild" : format)
        if let loadedScope, !custom, scope != loadedScope { return [] }
        return rows.filter { row in
            (row.detail.format == fmt)
                && (heroClasses.isEmpty ? (heroClass == "所有职业" || row.heroClass == heroClass) : heroClasses.contains(row.heroClass))
                && (archetypes.isEmpty ? (archetype == "所有类型" || row.archetype == archetype) : archetypes.contains(row.archetype))
                && row.games >= (personal ? 1 : Self.minimumGames(for: minGames))
                && (dust == "不限奥术之尘" || (row.knownCost != false && dustMatches(row.cost)))
                && (selectedCards.isEmpty || selectedCards.isSubset(of:index[row.id] ?? []))
        }

    }

    private func dustMatches(_ cost: Int) -> Bool {
        switch dust {
        case "≤ 5000 奥术之尘": return cost <= 5000
        case "≤ 10000 奥术之尘": return cost <= 10000
        case "≤ 20000 奥术之尘": return cost <= 20000
        default: return true
        }
    }

    private static func minimumGames(for label: String) -> Int {
        Int(label.split(separator: " ").first ?? "200") ?? 200
    }

    static let apiURLKey = "constructedMetaAPIURL"
    static var cacheURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("constructed_meta_cache.json") }

    func loadIfNeeded(fixtures:Bool = false) async {
        guard rows.isEmpty, !isLoading else { return }
        guard fixtures else { await loadScope(); return }
        usingFixtures = true
        if let url = Self.locateSnapshot(), let data = try? Data(contentsOf:url),
           let snapshot = try? JSONDecoder().decode(MetaDeckSnapshot.self,from:data) {
            apply(snapshot,suffix:"随包快照")
        }
    }

    func loadScope(force:Bool = false) async {
        if custom {
            if loadedScope != nil {
                rows = []; index = [:]; cardOptions = []; sourceLabel = ""
                loadedScope = nil
            }
            if force || rows.isEmpty { await refreshFromAPI() }
            if autoTimer == nil { startAutoRefreshIfConfigured() }
            return
        }
        if !FirestoneAccess.constructed.enabled { loadPersonal(LocalHistory.shared.games); return }
        let wasLocal = fallback
        fallback = false
        let key = scope
        let token = UUID()
        ticket = token
        if loadedScope != key || wasLocal {
            rows = []; index = [:]; cardOptions = []
            sourceLabel = ""
            loadedScope = key
        }
        loadError = nil
        isLoading = true
        defer { if ticket == token { isLoading = false } }
        guard FirestoneAccess.constructed.enabled else { loadError = FirestoneAccess.pending; return }
        let file = "constructed-v2-" + key.replacingOccurrences(of:"/",with:"-")
        guard let url = URL(string:"https://static.zerotoheroes.com/api/constructed/stats/decks/\(key)/overview-from-hourly.gz.json") else { return }
        do {
            let cards = OfficialCardCatalog.shared.byID
            let (snapshot,stale,lookup) = try await Task.detached(priority:.utility) {
                let (result,old) = try await CommunityCache.read(url:url,key:file,refresh:force) { data in
                    let overview = try Self.decodeOverview(data,key:key)
                    guard overview.dataPoints > 0, !overview.deckStats.isEmpty,
                          FirestoneFeed.recent(overview.lastUpdated) else { throw URLError(.cannotParseResponse) }
                    return overview
                }
                let decks = Self.convert(result,catalog:cards)
                guard !decks.decks.isEmpty else { throw URLError(.cannotParseResponse) }
                let lookup = Dictionary(uniqueKeysWithValues:decks.decks.map { ($0.id,$0.cardIDs) })
                return (decks,old,lookup)
            }.value
            guard !personal, ticket == token, scope == key, !custom, !Task.isCancelled else { return }
            apply(snapshot,suffix:stale ? "Firestone · 刷新失败，显示缓存" : "Firestone",lookup:lookup)
        } catch {
            guard ticket == token, scope == key, !Task.isCancelled else { return }
            loadPersonal(LocalHistory.shared.games)
            sourceLabel = "Firestone 暂不可用 · " + sourceLabel
        }
    }

    private var autoTimer: Timer?
    private func startAutoRefreshIfConfigured() {
        let raw = (UserDefaults.standard.string(forKey: Self.apiURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        guard autoTimer == nil else { return }
        let t = Timer(timeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshFromAPI() }
        }
        RunLoop.main.add(t, forMode: .common)
        autoTimer = t
    }

    private func apply(_ snapshot: MetaDeckSnapshot, suffix: String, lookup:[String:Set<String>]? = nil) {
        let valid = snapshot.decks.filter { $0.games > 0 && (0...100).contains($0.winrate) }
        index = lookup ?? Dictionary(valid.map { ($0.id,$0.cardIDs) },uniquingKeysWith:{ first,_ in first })
        let ids = Set(index.values.flatMap { $0 })
        selectedCards.formIntersection(ids)
        heroClasses.formIntersection(valid.map(\.heroClass))
        archetypes.formIntersection(valid.map(\.archetype))
        cardOptions = ids.map { MetaMultiFilterOption(id:$0,label:OfficialCardCatalog.shared.name($0) ?? $0,icon:nil) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
        rows = valid
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        let stamp = formatter.date(from:snapshot.lastUpdated)?.formatted(date:.abbreviated,time:.shortened) ?? snapshot.lastUpdated
        sourceLabel = "\(suffix) · 最近更新 \(stamp) · 总对局数 \(snapshot.dataPoints.formatted())"
    }

    /// Optional HTTP(S) API: GET a MetaDeckSnapshot-shaped JSON
    /// (source,lastUpdated,dataPoints,decks[]). The URL is set in Settings → 数据.
    func refreshFromAPI() async {
        guard custom else { return }
        let raw = (UserDefaults.standard.string(forKey: Self.apiURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), FirestoneAccess.permits(url), let scheme = url.scheme, ["http","https"].contains(scheme) else {
            loadError = "未配置环境套牌 API URL"; return
        }
        let token = UUID()
        ticket = token
        isLoading = true
        defer { if ticket == token { isLoading = false } }
        do {
            var req = URLRequest(url: url); req.timeoutInterval = 60
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard code == 200 else { throw URLError(.badServerResponse) }
            let snapshot = try JSONDecoder().decode(MetaDeckSnapshot.self, from: data)
            guard custom, ticket == token, customURL == raw else { return }
            loadedScope = nil
            try data.write(to: Self.cacheURL, options: .atomic)
            UserDefaults.standard.set(raw,forKey:"lastConstructedMetaCacheSource")
            apply(snapshot, suffix: "自定义接口")
            loadError = nil
        } catch {
            guard custom, ticket == token, customURL == raw else { return }
            if UserDefaults.standard.string(forKey:"lastConstructedMetaCacheSource") == raw,
               let data = try? Data(contentsOf:Self.cacheURL), let old = try? JSONDecoder().decode(MetaDeckSnapshot.self,from:data), old.source != "Firestone constructed meta decks API (static.zerotoheroes.com)" {
                apply(old,suffix:"自定义接口不可用，显示缓存")
                loadError = nil
            } else { loadError = "未能读取环境套牌接口" }
        }
    }

    private static func locateSnapshot() -> URL? {
        let roots = FSResources.roots
        for root in roots {
            if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                while let url = e.nextObject() as? URL {
                    if url.lastPathComponent == "meta_decks_live.json" { return url }
                }
            }
        }
        return nil
    }
}


struct FirestoneMetaOverview: Decodable {
    let lastUpdated: String
    let dataPoints: Int
    let format,rankBracket,timePeriod:String
    let deckStats: [FirestoneMetaDeckStat]
}

struct FirestoneMetaCardVariations: Decodable {
    let added: [String]?
    let removed: [String]?
}

struct FirestoneMetaDeckStat: Decodable {
    let archetypeId: Int?
    let decklist: String?
    let format: String
    let playerClass: String
    let totalGames: Int
    let totalWins:Int?
    let winrate: Double?
    let archetypeCoreCards: [String]?
    let cardVariations: FirestoneMetaCardVariations?
    let archetypeName: String?
}

extension ConstructedMetaBackend {
    func convert(_ ov:FirestoneMetaOverview) -> MetaDeckSnapshot {
        Self.convert(ov,catalog:OfficialCardCatalog.shared.byID)
    }
    nonisolated static func convert(_ ov:FirestoneMetaOverview,catalog:[String:ArenaOfficialCard]) -> MetaDeckSnapshot {
        var converted: [MetaDeckRow] = []
        var seen = Set<String>()
        for st in ov.deckStats {
            guard st.totalGames > 0, st.format.lowercased() == ov.format,
                  st.totalWins.map({ (0...st.totalGames).contains($0) }) ?? true,
                  let rate = st.totalWins.map({ Double($0)/Double(st.totalGames) }) ?? st.winrate, (0...1).contains(rate),
                  let code = st.decklist, !code.isEmpty, seen.insert(code).inserted else { continue }
            let core = (st.archetypeCoreCards ?? []).reduce(into: [String:Int]()) { $0[$1, default: 0] += 1 }
            let added = (st.cardVariations?.added ?? []).reduce(into: [String:Int]()) { $0[$1, default: 0] += 1 }
            let removed = (st.cardVariations?.removed ?? []).reduce(into: [String:Int]()) { $0[$1, default: 0] += 1 }
            func entries(_ counts: [String:Int]) -> [MetaCardEntry] {
                counts.map { id, n in
                    let c = catalog[id]
                    return MetaCardEntry(id: id, name: c?.name ?? id, cost: c?.cost ?? 0,
                                         count: n, isLegendary: c?.rarity?.uppercased() == "LEGENDARY")
                }.sorted { $0.cost == $1.cost ? $0.name < $1.name : $0.cost < $1.cost }
            }
            let dustMap = ["COMMON":40,"RARE":100,"EPIC":400,"LEGENDARY":1600]
            var dust = 0
            var known = true
            var actual = core.merging(added,uniquingKeysWith:+)
            for (id,n) in removed { actual[id,default:0] -= n }
            let deck = LiveDeck.decode(code,name:"")
            if deck == nil && actual.isEmpty { known = false }
            for (id,n) in (deck?.cards ?? actual) where n > 0 {
                if id.hasPrefix("CORE_") || catalog[id]?.rarity?.uppercased() == "FREE" { continue }
                guard let rarity = catalog[id]?.rarity?.uppercased(), let price = dustMap[rarity] else { known = false; continue }
                dust += price * n
            }
            let slug = st.archetypeName ?? "Archetype \(st.archetypeId ?? 0)"
            let pretty = slug.split(separator: "-").map { part -> String in
                let p = part.lowercased()
                if p == "dk" { return "DK" }
                return p.prefix(1).uppercased() + p.dropFirst()
            }.joined(separator: " ")
            let hero: String
            switch st.playerClass.lowercased() {
            case "deathknight": hero = "Death Knight"
            case "demonhunter": hero = "Demon Hunter"
            default: hero = st.playerClass.prefix(1).uppercased() + st.playerClass.dropFirst().lowercased()
            }
            converted.append(MetaDeckRow(id:code,
                heroClass: hero, archetype: pretty, cost: dust,
                winrate:rate * 100, games: st.totalGames,
                detail: MetaDeckDetail(format: st.format.lowercased() == "wild" ? "Wild" : "Standard",
                                       coreCards: entries(core), removedCards: entries(removed), addedCards: entries(added)),deckCode:code,knownCost:known,wins:st.totalWins))
        }
        return MetaDeckSnapshot(source:"Firestone",lastUpdated:ov.lastUpdated,dataPoints:ov.dataPoints,decks:converted)
    }
}
