import Foundation

/// Local-only interchange format. Only the fields below can reach the save panel.
struct PartnerExport {
    let file: String
    let summary: String
    let data: Data

    private struct CollectionRow:Encodable {
        let id:String
        let normal:Int
        let golden:Int?
    }
    private struct Matchup:Hashable {
        let format, hero, opponent:String
    }
    private struct Results:Encodable {
        let format, hero, opponent:String
        var wins = 0, losses = 0
    }
    private static func encode<T:Encodable>(_ rows:[T]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return try encoder.encode(rows)
    }
    static func collection(_ items:[ProgressItem]) throws -> Self? {
        let index = ZhCardIndex.shared
        let rows = items.compactMap { item -> CollectionRow? in
            guard index.cards[item.id] != nil, (0...1000000).contains(item.count),
                  (0...1000000).contains(item.golden ?? 0), item.count > 0 || (item.golden ?? 0) > 0 else { return nil }
            return .init(id:item.id,normal:item.count,golden:item.golden)
        }.sorted { $0.id < $1.id }
        guard !rows.isEmpty else { return nil }
        return try .init(file:"Firestone-Collection.json",
                         summary:"共 \(rows.count) 种已识别的卡牌。仅含卡牌 ID、普通数量和已知的金色数量。",
                         data:encode(rows))
    }
    static func ranked(_ games:[LocalGame]) throws -> Self? {
        let classes = Set((1...11).compactMap { DraftRun.classForHero(String(format:"HERO_%02d",$0)) })
        var totals = [Matchup:Results]()
        for game in games where game.type == "GT_RANKED" {
            let deck = game.deck
            guard ["Standard","Wild"].contains(deck.format), classes.contains(deck.heroClass),
                  classes.contains(game.opponent), let won = game.won else { continue }
            let key = Matchup(format:deck.format,hero:deck.heroClass,opponent:game.opponent)
            var row = totals[key] ?? Results(format:key.format,hero:key.hero,opponent:key.opponent)
            if won { row.wins += 1 } else { row.losses += 1 }
            totals[key] = row
        }
        let rows = totals.values.sorted { ($0.format,$0.hero,$0.opponent) < ($1.format,$1.hero,$1.opponent) }
        guard !rows.isEmpty else { return nil }
        let count = rows.reduce(0) { $0 + $1.wins + $1.losses }
        return try .init(file:"Firestone-Ranked.json",
                         summary:"共 \(count) 场已知职业和胜负的天梯对局。仅按模式、双方职业汇总胜负场次。",
                         data:encode(rows))
    }
}

extension PartnerExport {
    /// Local review sample. Not a replay, a vendor schema or a delivery queue.
    static func publicPlays(_ games:[LocalGame]) throws -> Self? {
        struct Game:Encodable {
            let format, hero, opponent:String
            let won:Bool
            let ownPlays, opponentPlays:[String:Int]
        }
        let classes = Set((1...11).compactMap { DraftRun.classForHero(String(format:"HERO_%02d",$0)) })
        let index = ZhCardIndex.shared
        var rows = [Game]()
        for game in games where game.type == "GT_RANKED" {
            guard let won = game.won, [1,2].contains(game.me), ["Standard","Wild"].contains(game.deck.format),
                  classes.contains(game.deck.heroClass), classes.contains(game.opponent) else { continue }
            var mine = [String:Int](), theirs = [String:Int]()
            for event in game.events where event.action == "Play" && index.cards[event.card] != nil {
                if event.player == game.me { mine[event.card,default:0] += 1 }
                if event.player == 3-game.me { theirs[event.card,default:0] += 1 }
            }
            if mine.isEmpty && theirs.isEmpty { continue }
            rows.append(Game(format:game.deck.format,hero:game.deck.heroClass,opponent:game.opponent,
                             won:won,ownPlays:mine,opponentPlays:theirs))
            if rows.count == 50 { break }
        }
        guard !rows.isEmpty else { return nil }
        return try .init(file:"Firestone-Played-Cards.json",
                         summary:"\(rows.count) 场天梯样本，含模式、双方职业、胜负和已打出卡牌的次数。无玩家名或手牌。请勿公开分享个人记录。",
                         data:encode(rows))
    }
}
