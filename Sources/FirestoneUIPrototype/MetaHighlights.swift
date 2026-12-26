import SwiftUI

struct MetaHighlights {
    let label:String
    let ids:[String]
    let coverage:[String:Int]
    let samples:Int

    // One vote per distinct deck, regardless of card copies or games played.
    init(_ rows:[MetaDeckRow], cards:(MetaDeckRow)->Set<String>) {
        let cores = rows.map(\.detail.coreCards).filter { !$0.isEmpty }
        if let first = cores.first {
            let common = cores.dropFirst().reduce(Set(first.map(\.id))) { $0.intersection($1.map(\.id)) }
            if !common.isEmpty {
                label = "核心卡"
                ids = first.map(\.id).filter(common.contains)
                coverage = [:]
                samples = cores.count
                return
            }
        }
        let decks = Dictionary(grouping:rows,by:{ $0.deckCode ?? $0.id }).values.compactMap { $0.first }
            .map { cards($0).filter { !$0.hasPrefix("#") } }.filter { !$0.isEmpty }
        var counts = [String:Int]()
        for deck in decks { for id in deck { counts[id,default:0] += 1 } }
        let threshold = (decks.count * 3 + 3) / 4
        ids = counts.keys.filter { counts[$0]! >= threshold }.sorted {
            counts[$0] == counts[$1] ? $0 < $1 : counts[$0]! > counts[$1]!
        }
        label = decks.isEmpty ? "暂无牌表" : decks.count == 1 ? "牌表" : ids.isEmpty ? "无高频卡" : "高频卡"
        coverage = counts
        samples = decks.count
    }
}

struct MetaHighlightsView:View {
    let cards:MetaHighlights
    var body:some View {
        HStack(spacing:7) {
            Text(cards.label).font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                .help(cards.label == "核心卡" ? "数据源提供的核心卡" : cards.samples < 2 ? cards.label : "高频卡至少出现在 75% 的可读牌表中，每套牌只计一次")
            HStack(spacing:-8) {
                ForEach(Array(cards.ids.prefix(8)),id:\.self) { id in
                    let art = id.components(separatedBy:"-").last ?? id
                    let card = OfficialCardCatalog.shared.byID[art]
                    MetaCardCircle(artID:art,rarity:card?.rarity,size:32)
                        .help((card?.name ?? art) + (cards.coverage[id].map { " · \($0)/\(cards.samples) 套牌携带" } ?? " · 来源核心卡"))
                }
            }
        }.padding(.leading,12).frame(width:264,alignment:.leading)
    }
}
