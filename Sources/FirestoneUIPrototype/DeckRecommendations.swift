import Foundation

/// A local snapshot, independent of the public feed. Handles both account-progress
/// JSON (count) and the minimal collection export (normal). Never writes to either.
struct RecommendationCollection {
    private struct Row:Decodable {
        let id:String
        let count,normal,golden:Int?
    }
    let copies:[String:Int]
    let ignored:Int
    static var localFile:URL {
        ReferenceLibraryCache.directoryURL.appendingPathComponent("progress-cards.json")
    }
    static func read(_ url:URL) throws -> Self {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        guard values.isRegularFile == true, (values.fileSize ?? Int.max) <= 8_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        return try decode(file.read(upToCount:8_000_001) ?? Data())
    }
    static func decode(_ data:Data) throws -> Self {
        guard data.count <= 8_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let rows = try JSONDecoder().decode([Row].self,from:data)
        guard rows.count <= 40000 else { throw CocoaError(.fileReadTooLarge) }
        let index = ZhCardIndex.shared
        var result = [String:Int]()
        for row in rows {
            guard !row.id.isEmpty, (row.count == nil) != (row.normal == nil),
                  let count = row.count ?? row.normal, (0...1000000).contains(count),
                  (0...1000000).contains(row.golden ?? 0) else { throw CocoaError(.fileReadCorruptFile) }
            let id = index.ids[row.id] ?? row.id
            guard index.cards[id] != nil else { continue }
            guard result[id] == nil else { throw CocoaError(.fileReadCorruptFile) }
            result[id] = count + (row.golden ?? 0)
        }
        guard !result.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return .init(copies:result,ignored:rows.count-result.count)
    }
}

struct DeckShortage {
    struct Entry:Identifiable {
        let card:DeckCard
        let need, owned:Int
        let unitCost:Int?
        var id:String { card.id }
        var missing:Int { need - owned }
    }
    let items:[Entry]
    let count:Int
    let dust:Int?
    var label:String {
        if count == 0 { return "已集齐" }
        return "缺 \(count) 张 · " + (dust.map { "约 \($0) 尘" } ?? "费用待核实")
    }
    init(_ deck:PartnerDeck,inventory:RecommendationCollection) {
        self.init(main:deck.cards,sideboard:deck.sideboard,inventory:inventory)
    }
    init(main:[DeckCard],sideboard:[DeckCard],inventory:RecommendationCollection) {
        // E.T.C.'s band members consume real cards. Zilliax modules/skins are
        // configuration entries of the same card and cannot be crafted separately.
        let required = main + sideboard.filter { !$0.id.hasPrefix("TOY_330t") }
        let costs = ["COMMON":40,"RARE":100,"EPIC":400,"LEGENDARY":1600]
        var needs = [Entry]()
        for (id,group) in Dictionary(grouping:required,by:\.id) {
            guard let card = group.first else { continue }
            let n = group.reduce(0) { $0 + $1.count }
            let owned = inventory.copies[id,default:0]
            if n <= owned { continue }
            let free = id.hasPrefix("CORE_") || card.rarity.uppercased() == "FREE"
            needs.append(Entry(card:card,need:n,owned:owned,unitCost:free ? 0 : costs[card.rarity.uppercased()]))
        }
        items = needs.sorted { ($0.card.cost,$0.card.name,$0.id) < ($1.card.cost,$1.card.name,$1.id) }
        count = items.reduce(0) { $0 + $1.missing }
        dust = items.allSatisfy { $0.unitCost != nil } ? items.reduce(0) { $0 + ($1.unitCost ?? 0)*$1.missing } : nil
    }
}

struct DeckRecommendation:Identifiable {
    let article:PartnerFeed.Article
    let deck:PartnerDeck
    let shortage:DeckShortage?
    var id:String { deck.code }

    static func build(_ articles:[PartnerFeed.Article],inventory:RecommendationCollection?) -> [Self] {
        var seen = Set<String>()
        return articles.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }.compactMap { article in
            guard let deck = article.deck, seen.insert(deck.code).inserted else { return nil }
            return Self(article:article,deck:deck,shortage:inventory.map { DeckShortage(deck,inventory:$0) })
        }
    }

    enum Order:String,CaseIterable {
        case match = "缺卡最少", dust = "合成费用最低", newest = "最新发布"
    }

    static func filter(_ rows:[Self],format:String,classes:Set<String>,ready:Bool,order:Order) -> [Self] {
        rows.filter { row in
            (format == "全部模式" || row.deck.format == format) &&
                (classes.isEmpty || classes.contains(row.deck.hero)) && (!ready || row.shortage?.count == 0)
        }.sorted { a,b in
            let x = a.shortage, y = b.shortage
            if order == .match && x?.count != y?.count { return (x?.count ?? .max) < (y?.count ?? .max) }
            if order != .newest {
                if x?.dust != y?.dust { return (x?.dust ?? .max) < (y?.dust ?? .max) }
                if x?.count != y?.count { return (x?.count ?? .max) < (y?.count ?? .max) }
            }
            return (a.article.date ?? .distantPast) > (b.article.date ?? .distantPast)
        }
    }
}

@MainActor final class RecommendationModel:ObservableObject {
    @Published private(set) var rows = [DeckRecommendation]()
    @Published private(set) var inventory:RecommendationCollection?
    @Published private(set) var feedLabel = ""
    @Published private(set) var collectionLabel = "未读取收藏"
    @Published private(set) var loading = false
    @Published private(set) var notice = ""
    private var snapshot:PartnerFeed.Snapshot?

    func load(force:Bool = false, file:URL? = nil, reset:Bool = false) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        notice = ""
        let fromDisk = file != nil || reset
        let cached = (fromDisk ? snapshot : nil) ?? PartnerAccess.recent(.decks)
        if PartnerAccess.inGame && (force || fromDisk || cached == nil) {
            notice = PartnerAccess.paused
            return
        }
        if !PartnerAccess.inGame && (inventory == nil || fromDisk) {
            do {
                let value = try await Task.detached(priority:.utility) { () throws -> RecommendationCollection? in
                    let url = file ?? RecommendationCollection.localFile
                    if file == nil && !FileManager.default.fileExists(atPath:url.path) { return nil }
                    return try RecommendationCollection.read(url)
                }.value
                try Task.checkCancellation()
                inventory = value
                if let value {
                    collectionLabel = (file == nil ? "本机收藏" : "临时收藏") + " · \(value.copies.count) 种" +
                        (value.ignored > 0 ? " · 未识别 \(value.ignored) 种" : "")
                } else { collectionLabel = "暂无本机收藏，选择完整收藏 JSON 后可分析缺卡" }
            } catch {
                if Task.isCancelled { return }
                notice = "收藏格式无效或无法读取，未替换已有数据。"
                if snapshot != nil { return }
            }
        }
        if let cached, !force {
            snapshot = cached
            show(cached,cached:true)
        } else if !fromDisk || snapshot == nil {
            do {
                let result = try await PartnerFeed.decks.fetch()
                try Task.checkCancellation()
                PartnerAccess.cache[.decks] = result
                snapshot = result
                show(result,cached:false)
            } catch {
                if Task.isCancelled { return }
                if snapshot == nil, let prior = PartnerAccess.cache[.decks] {
                    snapshot = prior
                    show(prior,cached:true)
                }
                notice = PartnerAccess.inGame ? PartnerAccess.paused :
                    (snapshot == nil ? "读取失败，请稍后刷新。" : "刷新失败，仍显示上次读取的套牌。")
            }
        }
        guard let snapshot, !Task.isCancelled else { return }
        let owned = inventory
        let next = await Task.detached(priority:.utility) {
            DeckRecommendation.build(snapshot.articles,inventory:owned)
        }.value
        if !Task.isCancelled { rows = next }
    }
    private func show(_ response:PartnerFeed.Snapshot,cached:Bool) {
        feedLabel = (response.fallback ? "备用 RSS" : "Hearthstone-Decks") +
            (cached ? " · 缓存 " : " · ") + response.readAt.formatted(date:.numeric,time:.shortened)
    }
}
