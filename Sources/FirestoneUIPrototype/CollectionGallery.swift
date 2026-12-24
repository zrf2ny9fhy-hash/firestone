import SwiftUI

struct CosmeticEntry: Identifiable {
    let id: String
    let name: String
    let group: String
    let detail: String
    let mode: String
    let back: Int?
    var dbfId: Int? = nil

    static func cardBacks(_ data:Data) throws -> [CosmeticEntry] {
        struct Back: Decodable { let id:Int; let name:String; let text:String? }
        let rows = try JSONDecoder().decode([Back].self,from:data)
        guard !rows.isEmpty, Set(rows.map(\.id)).count == rows.count else { throw BGStatsFeed.Failure.invalid }
        return rows.filter { $0.id >= 0 }.map {
            CosmeticEntry(id:String($0.id),name:$0.name,group:"卡背图案",detail:$0.text ?? "",mode:"",back:$0.id)
        }
    }

    static let classOrder = ["死亡骑士","恶魔猎手","德鲁伊","猎人","法师","圣骑士","牧师","潜行者","萨满祭司","术士","战士"]

    static func items(_ section:String, cards:[String:ArenaOfficialCard]) -> [Self] {
        let classes = ["","战士","萨满祭司","潜行者","圣骑士","猎人","德鲁伊","术士","法师","牧师","恶魔猎手","死亡骑士"]
        return cards.values.compactMap { card -> Self? in
            let id = card.id
            let group:String
            let mode:String
            if section == "coins" {
                guard card.type == "SPELL", card.name == "幸运币", (id.contains("_COIN") || id == "GAME_005") else { return nil }
                group = "幸运币"
                mode = ""
            } else if section == "portraits", card.type == "HERO" {
                if id.hasPrefix("HERO_"), let n = Int(id.dropFirst(5).prefix(2)), n > 0, n < classes.count {
                    group = classes[n]
                    mode = "构筑"
                } else if id.contains("_HERO_"), id.contains("_SKIN_"), id.hasPrefix("BG") || id.hasPrefix("TB_BaconShop") {
                    mode = "酒馆战棋"
                    group = cards[id.components(separatedBy:"_SKIN_")[0]]?.name ?? "其他"
                } else { return nil }
            } else { return nil }
            return Self(id:id,name:card.name,group:group,detail:card.text ?? "",mode:mode,back:nil,dbfId:card.dbfId)
        }.sorted { ($0.dbfId ?? 0,$0.id) < ($1.dbfId ?? 0,$1.id) }
    }
}

struct CollectionGallery:View {
    let section:String
    let progress:[String:ProgressItem]
    let status:String
    let query:String
    @ObservedObject private var catalog = OfficialCardCatalog.shared
    @State private var entries:[CosmeticEntry] = []
    @State private var mode = "构筑"
    @State private var selection:CosmeticEntry?
    @State private var loading = true
    @State private var notice = ""
    @State private var refresh = 0
    private var portraits:Bool { section == "portraits" }
    private func record(_ item:CosmeticEntry) -> ProgressItem? {
        progress[item.id] ?? item.dbfId.flatMap { progress[String($0)] }
    }
    private func ownership(_ item:CosmeticEntry) -> String {
        guard let row = record(item) else { return "拥有状态未知" }
        return row.count > 0 || (row.golden ?? 0) > 0 ? "已拥有" : "缺失"
    }

    private func load() async {
        loading = true
        notice = ""
        defer { loading = false }
        if section == "card-backs" {
            do {
                let url = URL(string:"https://static.zerotoheroes.com/hearthstone/data/card-backs.json")!
                let (data,stale) = try await CommunityCache.read(url:url,key:"card-backs",refresh:refresh > 0,decode:CosmeticEntry.cardBacks)
                entries = data
                if stale { notice = "离线缓存" }
            } catch { notice = "卡背目录暂时不可用" }
        } else {
            entries = CosmeticEntry.items(section,cards:catalog.byID)
        }
    }

    var body:some View {
        let scope = entries.filter { !portraits || $0.mode == mode }
        let filtered = scope.filter { item in
            (status == "全部状态" || ownership(item) == status) &&
            (query.isEmpty || [item.id,item.name,item.group,item.detail,record(item)?.name ?? ""].contains { $0.localizedCaseInsensitiveContains(query) })
        }
        let grouped = Dictionary(grouping:filtered,by:\.group)
        let owned = scope.filter { ownership($0) == "已拥有" }.count
        let known = scope.filter { record($0) != nil }.count
        return VStack(spacing:12) {
            HStack {
                if portraits { FSFilterMenu(selection:$mode,options:["构筑","酒馆战棋"],width:150) }
                if section == "card-backs" {
                    Text("静态卡背").foregroundStyle(FS.textDim)
                    Button { refresh += 1 } label: { Image(systemName:"arrow.clockwise") }.disabled(loading).help("刷新卡背目录")
                }
                Text(notice).foregroundStyle(FS.accent)
                Spacer()
                Text("图鉴 \(filtered.count) / \(scope.count)")
                if known > 0 { Text("已确认拥有 \(owned) · 未知 \(scope.count-known)").foregroundStyle(FS.accent) }
            }.zIndex(2)
            FSPageScroll {
                if loading { ProgressView().padding(20) }
                else if filtered.isEmpty { Text("没有符合条件的记录").padding(16).foregroundStyle(FS.textDim) }
                LazyVStack(alignment:.leading,spacing:18) {
                    ForEach(mode == "构筑" && portraits ? CosmeticEntry.classOrder.filter { grouped[$0] != nil } : grouped.keys.sorted(),id:\.self) { group in
                        if portraits { Text(group).font(FSFont.ui(18)).foregroundStyle(FS.accent) }
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:portraits ? 136 : 144),spacing:14)],spacing:16) {
                            ForEach(grouped[group] ?? []) { item in
                                Button { selection = item } label: {
                                    VStack(spacing:5) {
                                        artwork(item,width:portraits ? 116 : 138)
                                            .opacity(ownership(item) == "缺失" ? 0.38 : 1)
                                        Text(record(item)?.name ?? (section == "coins" ? item.id : item.name))
                                            .font(FSFont.ui(12)).lineLimit(1)
                                        if record(item) != nil { Text(ownership(item)).foregroundStyle(FS.accent) }
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain).help(item.name+" · "+ownership(item))
                            }
                        }
                    }
                }.padding(.bottom,16)
            }
        }
        .task(id:"\(refresh)-\(catalog.byID.count)") { await load() }
        .sheet(item:$selection) { item in
            VStack(spacing:12) {
                artwork(item,width:218)
                Text(record(item)?.name ?? item.name).font(FSFont.ui(18)).foregroundStyle(FS.accent)
                Text(ownership(item)+" · "+item.id).foregroundStyle(FS.textDim)
                Text(refPlainText(record(item)?.detail ?? item.detail)).frame(width:390).textSelection(.enabled)
                Button("关闭") { selection = nil }.keyboardShortcut(.cancelAction)
            }.padding(20)
        }
    }

    @ViewBuilder private func artwork(_ item:CosmeticEntry,width:CGFloat) -> some View {
        if let id = item.back {
            AsyncImage(url:URL(string:"https://static.firestoneapp.com/cardbacks/512/\(id).png")) { phase in
                if let image = phase.image { image.resizable().scaledToFit() }
                else if phase.error != nil { Text(item.name).foregroundStyle(FS.textDim) }
                else { ProgressView().controlSize(.small) }
            }.frame(width:width,height:width*1.45)
        } else if portraits {
            CardArtView(cardID:item.id,height:width*1.16)
                .frame(width:width,height:width*1.16).clipShape(BGHeroArchShape())
                .overlay {
                    if let frame = BGHeroArtStore.heroFrame { Image(nsImage:frame).resizable().scaledToFit() }
                    else { BGHeroArchShape().stroke(FS.accent,lineWidth:1) }
                }
        } else {
            HearthstoneCardRender(cardID:item.id).frame(width:width,height:width*1.52)
        }
    }
}
