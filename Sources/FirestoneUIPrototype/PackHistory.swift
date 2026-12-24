import SwiftUI

struct PackOpening: Codable {
    struct Card: Codable {
        let id: String
        var golden: Bool?
    }
    let openedAt: Int64
    let cards: [Card]

    static func valid(_ item: ProgressItem) -> Bool {
        let events = item.history ?? []
        return (0...1_000_000).contains(item.boosterId ?? 0)
            && events.count <= item.count
            && events.allSatisfy { event in
                (1...253402300799).contains(event.openedAt) && (1...100).contains(event.cards.count)
                    && event.cards.allSatisfy { !$0.id.isEmpty && $0.id.count <= 80 }
            }
    }

    // Original Best Packs ranking uses a 4× premium multiplier, not actual disenchant proceeds.
    func score(_ catalog: [String:ArenaOfficialCard]) -> Int? {
        let weights = ["COMMON":5,"RARE":20,"EPIC":100,"LEGENDARY":400]
        var value = 0
        for card in cards {
            guard let rarity = catalog[card.id]?.rarity, let n = weights[rarity.uppercased()] else { return nil }
            value += card.golden == true ? n * 4 : n
        }
        return value
    }
}

struct OpenedPack: Identifiable {
    let id: String
    let title: String
    let event: PackOpening
    let score: Int?
    var date: String { Date(timeIntervalSince1970: Double(event.openedAt)).formatted(date:.abbreviated,time:.shortened) }
}

struct PackSnapshot {
    let rows: [ProgressItem]
    let events: [OpenedPack]
    let ranked: [OpenedPack]
    let total: Int

    init(_ input:[ProgressItem],group:String,query:String,mainOnly:Bool,catalog:[String:ArenaOfficialCard]) {
        let matches = input.filter {
            (!mainOnly || ["main","主系列","主要系列"].contains(($0.group ?? "").lowercased()))
                && (group == "全部" || ($0.group ?? "其他") == group)
                && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query))
        }
        rows = matches
        total = matches.reduce(0) { $0+$1.count }
        var list = [OpenedPack]()
        for row in matches {
            for (i,event) in (row.history ?? []).enumerated() {
                list.append(OpenedPack(id:row.id+"#"+String(i),title:row.name,event:event,
                                       score:row.catchUp == true ? nil : event.score(catalog)))
            }
        }
        list.sort { ($0.event.openedAt,$0.id) > ($1.event.openedAt,$1.id) }
        events = list
        ranked = list.filter { $0.score != nil }.sorted { ($0.score ?? 0) > ($1.score ?? 0) }
    }
}

struct PackHistoryView: View {
    let rows: [ProgressItem]
    let group:String
    let query:String
    @ObservedObject private var catalog = OfficialCardCatalog.shared
    @State private var mainOnly = false
    @State private var best = false
    @State private var selected:OpenedPack?

    var body:some View {
        let snapshot = PackSnapshot(rows,group:group,query:query,mainOnly:mainOnly,catalog:catalog.byID)
        return HStack(alignment:.top,spacing:22) {
            VStack(alignment:.leading,spacing:18) {
                HStack(spacing:20) {
                    ForEach([false,true],id:\.self) { value in
                        Button(value ? "最佳卡包" : "统计") { best = value }
                            .buttonStyle(.plain).padding(.vertical,8)
                            .foregroundStyle(value == best ? FS.accent : FS.textDim)
                            .overlay(alignment:.bottom) { if value == best { Rectangle().fill(FS.accent).frame(height:1) } }
                    }
                    Spacer()
                    Toggle("仅显示主系列",isOn:$mainOnly).toggleStyle(.switch).controlSize(.mini)
                        .help("按导入记录中的 Main 或主系列分组筛选")
                }
                if best {
                    Text("按卡牌分值排序，追赶包和稀有度未知的卡包不参与排名。").foregroundStyle(FS.textDim)
                    FSPageScroll {
                        LazyVStack(alignment:.leading,spacing:15) {
                            if snapshot.ranked.isEmpty { Text("暂无可排名的开包明细") }
                            ForEach(snapshot.ranked) { pack in
                                Button { selected = pack } label: { display(pack) }.buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    Text(rows.isEmpty ? "累计卡包  —" : "累计卡包  \(snapshot.total.formatted())").font(FSFont.ui(19))
                    if snapshot.rows.isEmpty {
                        empty(rows.isEmpty ? "导入卡牌包记录后查看系列统计" : "没有符合筛选条件的卡包")
                    } else { summary(snapshot.rows) }
                }
            }.frame(maxWidth:.infinity, maxHeight:.infinity,alignment:.topLeading)
            VStack(alignment:.leading,spacing:12) {
                Text("我的开包历史").font(FSFont.ui(17))
                if snapshot.events.isEmpty { empty("暂无开包明细") }
                else {
                    ScrollView {
                        LazyVStack(spacing:4) {
                            ForEach(snapshot.events) { pack in
                                Button { selected = pack } label: {
                                    VStack(alignment:.leading,spacing:6) {
                                        Text(pack.title).foregroundStyle(FS.accent)
                                        Text(pack.date).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                                    }.padding(10).frame(maxWidth:.infinity,alignment:.leading).background(FS.surface)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }.padding(14).frame(width:302).background(Color.black.opacity(0.18))
        }.sheet(item:$selected) { pack in
            VStack {
                display(pack)
                Button("关闭") { selected = nil }.keyboardShortcut(.cancelAction)
            }.frame(width:680).padding(18)
        }
    }

    private func empty(_ message:String) -> some View {
        VStack(spacing:16) {
            Image(systemName:"rectangle.stack").font(.system(size:36))
            Text(message)
        }.foregroundStyle(FS.textDim).frame(maxWidth:.infinity,maxHeight:.infinity)
    }

    private func summary(_ rows:[ProgressItem]) -> some View {
        let groups = Dictionary(grouping:rows) { $0.group ?? "其他" }
        return FSPageScroll {
            LazyVStack(alignment:.leading,spacing:16) {
                ForEach(groups.keys.sorted(),id:\.self) { key in
                    let list = groups[key] ?? []
                    Text("\(key)  (\(list.reduce(0) { $0+$1.count }))").foregroundStyle(FS.accent)
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:110),spacing:12)],spacing:18) {
                        ForEach(list) { row in
                            VStack {
                                if let id = row.boosterId {
                                    AsyncImage(url:URL(string:"https://static.firestoneapp.com/cardPacks/256/\(id).png")) { phase in
                                        if let image = phase.image { image.resizable().scaledToFit() }
                                        else { Image(systemName:"rectangle.stack").foregroundStyle(FS.textDim) }
                                    }.frame(width:94,height:110)
                                }
                                Text(row.name).lineLimit(2)
                                Text(row.count.formatted()).foregroundStyle(FS.accent)
                            }.padding(8).help(row.detail ?? row.name)
                        }
                    }
                }
            }
        }
    }

    private func display(_ pack:OpenedPack) -> some View {
        VStack(alignment:.leading) {
            HStack {
                Text(pack.title).foregroundStyle(FS.accent)
                Text(pack.date).foregroundStyle(FS.textDim)
                Spacer()
                if let score = pack.score { Text("分值 \(score)").help("普通、稀有、史诗、传说各计 5、20、100、400 分，金卡乘四。") }
            }
            ScrollView(.horizontal) {
                HStack {
                    ForEach(pack.event.cards.indices,id:\.self) { index in
                        let card = pack.event.cards[index]
                        VStack {
                            if let known = catalog.byID[card.id] {
                                HearthstoneCardRender(cardID:known.id).frame(width:111,height:165).help(known.name)
                            } else { Text(card.id).frame(width:111,height:165) }
                            Text(card.golden == true ? "金色" : " ").foregroundStyle(FS.accent)
                        }
                    }
                }
            }
        }.padding(12).background(FS.surface)
    }
}
