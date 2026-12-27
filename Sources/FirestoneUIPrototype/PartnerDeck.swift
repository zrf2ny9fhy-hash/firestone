import Foundation

/// Separate from the live log reader: clipboard input is untrusted and must be complete.
struct PartnerDeck:Identifiable {
    var id:String { code }
    let code: String
    let hero: String
    let format: String
    let cards: [DeckCard]
    let sideboard: [DeckCard]
    var count: Int { cards.reduce(0) { $0 + $1.count } }
    var label: String { (format == "Standard" ? "标准" : "狂野") + " · " + arenaClassZh(hero) + " · \(count) 张" }

    private static let heroes = [7,1066,930,671,31,274,893,637,813,56550,78065]

    static let pattern = #"(?<![a-zA-Z0-9+/])AAE[A-Za-z0-9+/]{8,2045}={0,2}(?![a-zA-Z0-9+/=])"#

    static func extract(_ text: String) -> PartnerDeck? {
        guard text.utf8.count <= 65536 else { return nil }
        // Decode query values locally. Never visit links from the clipboard.
        let input = text.trimmingCharacters(in:.whitespacesAndNewlines)
        if input.hasPrefix("https://"), !input.contains(where: \.isWhitespace),
           let components = URLComponents(string:input) {
            let values = (components.queryItems ?? []).filter { ["deckcode","code"].contains($0.name.lowercased()) }
            guard values.count == 1, let value = values.first?.value else { return nil }
            return PartnerDeck(code:value)
        }
        guard let regex = try? NSRegularExpression(pattern:pattern) else { return nil }
        var result: PartnerDeck?
        for match in regex.matches(in:input,range:NSRange(input.startIndex...,in:input)) {
            guard let range = Range(match.range,in:input), let deck = PartnerDeck(code:String(input[range])) else { continue }
            if let previous = result, previous.code != deck.code { return nil }
            result = deck
        }
        return result
    }

    init?(code:String) {
        guard code.utf8.count <= 2048, let bytes = Data(base64Encoded:code),
              bytes.base64EncodedString() == code else { return nil }
        var position = 0
        func number() -> Int? {
            var value = 0
            for shift in stride(from:0,through:28,by:7) {
                guard position < bytes.count else { return nil }
                let b = bytes[position]
                position += 1
                value |= Int(b & 127) << shift
                if b < 128 { return value <= Int(Int32.max) && (shift == 0 || b > 0) ? value : nil }
            }
            return nil
        }
        guard number() == 0, number() == 1, let mode = number(), [1,2].contains(mode),
              number() == 1, let heroID = number() else { return nil }
        let index = ZhCardIndex.shared
        guard let hero = index.ids[String(heroID)].flatMap(DraftRun.classForHero) else { return nil }
        var mainIDs = Set<Int>()
        func group(side:Bool) -> [DeckCard]? {
            var cards = [DeckCard]()
            var total = 0
            for copies in 1...3 {
                guard let size = number(), size <= 40 else { return nil }
                for _ in 0..<size {
                    guard let dbf = number(), dbf > 0, let n = copies == 3 ? number() : copies,
                          n >= copies, total + n <= 40 else { return nil }
                    total += n
                    if side {
                        guard let owner = number(), mainIDs.contains(owner) else { return nil }
                    } else if !mainIDs.insert(dbf).inserted { return nil }
                    let id = index.ids[String(dbf)] ?? "#\(dbf)"
                    let card = index.cards[id]
                    cards.append(.init(id:id,name:card?.name ?? id,cost:card?.cost ?? 0,count:n,
                                       rarity:card?.rarity ?? "",isLegendary:card?.rarity == "LEGENDARY"))
                }
            }
            // Azalina supplies the remaining cards only once the match starts.
            let mainSizeOK = mainIDs.contains(126055) ? total == 20 : [30,40].contains(total)
            guard side ? total > 0 : mainSizeOK else { return nil }
            return cards.sorted { ($0.cost,$0.name) < ($1.cost,$1.name) }
        }
        guard let main = group(side:false) else { return nil }
        var extra = [DeckCard]()
        if position < bytes.count {
            guard let flag = number(), flag <= 1 else { return nil }
            if flag == 1 {
                guard let side = group(side:true) else { return nil }
                extra = side
            }
        }
        guard position == bytes.count else { return nil }
        self.code = code
        self.hero = hero
        format = mode == 2 ? "Standard" : "Wild"
        cards = main
        sideboard = extra
    }

    // Reuse the same key as subsequent games in Decks.log, without creating a match.
    @MainActor func save(name:String, to store:MyDecksStore) -> String {
        let id = "live-" + code
        let current = store.load()
        guard current != nil || !FileManager.default.fileExists(atPath:store.fileURL.path) else {
            return "无法读取现有套牌，已取消保存。"
        }
        var list = current ?? []
        guard !list.contains(where: { $0.id == id }) else { return "我的套牌里已有这段代码，已保留原记录。" }
        let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
        list.insert(.init(id:id,deckName:title.isEmpty ? label : String(title.prefix(100)),archetype:"",
                          heroClass:hero,format:format,rank:"Unranked",totalGames:0,totalWins:0,daysAgo:0,
                          usedLabel:"导入",cards:cards,replays:[]),at:0)
        return store.save(list) ? "已保存到「构筑 → 我的套牌」。" : "保存失败，请检查本机存储。"
    }

    static func shareCode(_ deck:DeckSummary) -> String? {
        if deck.id.hasPrefix("live-"), !deck.id.hasPrefix("live-unassigned-") {
            let code = String(deck.id.dropFirst(5))
            // Existing live decks can also use Twist and other game-specific deck sizes.
            guard code.utf8.count <= 2048, LiveDeck.decode(code,name:"") != nil else { return nil }
            return code
        }
        guard deck.id.hasPrefix("my-"), ["Standard","Wild"].contains(deck.format),
              let hero = heroes.first(where: { hero in
                  ZhCardIndex.shared.ids[String(hero)].flatMap(DraftRun.classForHero) == deck.heroClass
              }) else { return nil }
        let index = ZhCardIndex.shared
        var groups = [[Int](),[Int]()]
        for card in deck.cards {
            guard (1...2).contains(card.count), let dbf = index.cards[card.id]?.dbfId, dbf > 0 else { return nil }
            groups[card.count-1].append(dbf)
        }
        var data = Data([0,1,deck.format == "Standard" ? 2 : 1,1])
        func append(_ value:Int) {
            var n = value
            while n >= 128 { data.append(UInt8(n & 127) | 128); n >>= 7 }
            data.append(UInt8(n))
        }
        append(hero)
        for group in groups {
            append(group.count)
            group.sorted().forEach(append)
        }
        data.append(contentsOf:[0,0])
        return PartnerDeck(code:data.base64EncodedString())?.code
    }
}
