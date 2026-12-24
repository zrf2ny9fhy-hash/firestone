import SwiftUI
import UniformTypeIdentifiers

// Only user-selected JSON enters this store. Never include it in cloud game payloads.
struct ProgressItem:Codable, Identifiable {
    let id:String
    let name:String
    let group:String?
    let count:Int
    let total:Int?
    let golden:Int?
    let detail:String?
    var boosterId:Int?
    var history:[PackOpening]?
    var catchUp:Bool?
}

enum ProgressFile {
    static func read<T:Codable & Identifiable>(_ data:Data,as type:T.Type,valid:(T)->Bool) throws -> [T] where T.ID == String {
        guard data.count <= 8_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let rows = try JSONDecoder().decode([T].self,from:data)
        guard !rows.isEmpty, rows.count <= 40000, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ !$0.id.isEmpty && valid($0) }) else { throw CocoaError(.fileReadCorruptFile) }
        return rows
    }
    static func load<T:Codable & Identifiable>(_ key:String,from url:URL? = nil,as type:T.Type,
                                               valid:(T)->Bool) throws -> [T] where T.ID == String {
        let file = ReferenceLibraryCache.directoryURL.appendingPathComponent("progress-"+key+".json")
        let source = url ?? file
        if url == nil && !FileManager.default.fileExists(atPath:file.path) { return [] }
        let values = try source.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
        guard values.isRegularFile == true, (values.fileSize ?? Int.max) <= 8_000_000 else { throw CocoaError(.fileReadTooLarge) }
        let result = try read(Data(contentsOf:source),as:type,valid:valid)
        if url != nil { try JSONEncoder().encode(result).write(to:file,options:.atomic) }
        return result
    }
    @MainActor static func choose(_ action:(URL)->Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.prompt = "导入此分类"
        if panel.runModal() == .OK, let url = panel.url { action(url) }
    }
}

struct AccountProgressView:View {
    let section:String
    let title:String
    @EnvironmentObject private var library:ReferenceLibraryBackend
    @EnvironmentObject private var store:PrototypeStore
    @ObservedObject private var prefs = SettingsCenterBackend.shared
    @State private var rows = [ProgressItem]()
    @State private var query = ""
    @State private var group = "全部"
    @State private var status = "全部状态"
    @State private var error = ""
    @State private var selectedSet:String?
    @State private var selectedCard:RefCard?
    @State private var format = "全部"
    @State private var rarity = "全部稀有度"
    @State private var heroClass = "全部职业"
    @State private var type = "全部类型"
    private var gallery:Bool { ["portraits","card-backs","coins"].contains(section) }
    @State private var showRecords = false
    private var achievements:Bool { section == "achievements" }
    private var categories:Bool { achievements && store.activeTabID == "categories" }
    private var counts:[String:ProgressItem] { Dictionary(uniqueKeysWithValues:rows.map { ($0.id,$0) }) }
    private func refresh(_ file:URL? = nil) {
        do {
            rows = try ProgressFile.load(section,from:file,as:ProgressItem.self) { item in
                !item.name.isEmpty && (0...1000000).contains(item.count) && (0...1000000).contains(item.golden ?? 0)
                && (item.count...1000000).contains(item.total ?? item.count) && (!achievements || (item.total ?? 0) > 0)
                && (section != "packs" || PackOpening.valid(item))
            }
            error = ""
            if file != nil { query = ""; group = "全部"; status = "全部状态" }
        } catch { self.error = "未能读取进度，请检查 JSON 格式和重复 ID。原记录已保留。" }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                if section == "cards" {
                    if let set = selectedSet {
                        Button("‹  返回系列") { selectedSet = nil; query = ""; resetFilters() }
                        Text(library.cards.first(where:{ $0.set == set })?.setName ?? set).foregroundStyle(FS.accent)
                    }
                    FSFilterMenu(selection:$format,options:["全部","标准","狂野"],width:105)
                } else if gallery && !rows.isEmpty {
                    Toggle("仅导入记录",isOn:$showRecords).toggleStyle(.switch).controlSize(.mini)
                } else if !categories && !gallery {
                    FSFilterMenu(selection:$group,options:["全部"]+Set(rows.map { $0.group ?? "其他" }).sorted())
                }
                if section != "packs" {
                    FSFilterMenu(selection:$status,options:achievements ? ["全部状态","已完成","未完成"] : ["全部状态","已拥有","缺失"],width:130)
                        .disabled(rows.isEmpty)
                }
                TextField("搜索\(title)…",text:$query).textFieldStyle(.plain).padding(8).frame(width:238)
                    .overlay(Rectangle().stroke(FS.line))
                Spacer()
                Text(rows.isEmpty ? "尚未接入个人进度" : "本机导入 · \(rows.count) 条").foregroundStyle(FS.textDim)
                Button("导入 \(title) JSON") { ProgressFile.choose { refresh($0) } }
                    .help("导入完整分类，将替换该分类上次导入的记录。仅保存在本机。")
            }.zIndex(5)
            if !error.isEmpty { Text(error).foregroundStyle(FS.loss) }
            if section == "cards" { cards }
            else if section == "packs" {
                PackHistoryView(rows:rows,group:group,query:query)
            }
            else if gallery && (!showRecords || rows.isEmpty) {
                CollectionGallery(section:section,progress:counts,status:status,query:query)
            }
            else if rows.isEmpty {
                VStack(spacing:14) {
                    Image(systemName:achievements ? "rosette" : "square.stack").font(.system(size:44)).foregroundStyle(FS.accent)
                    Text("暂无\(title)记录").font(FSFont.ui(20))
                    Text("本机对战日志不含此项进度。可导入包含 id、name、count\(achievements ? "、total" : "") 的 JSON 数组。").foregroundStyle(FS.textDim)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else { progress }
        }.foregroundStyle(FS.text).padding(.horizontal,24).padding(.top,6)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .task { refresh(); if section == "cards" { await library.loadIfNeeded() } }
        .sheet(item:$selectedCard) { c in
            VStack {
                HearthstoneCardRender(cardID:c.id,size:"512x").frame(width:330)
                Text(c.name).font(FSFont.ui(19)).foregroundStyle(FS.accent)
                Text(c.text ?? "").frame(width:390)
                if prefs.flag("collectionShowRelatedCards",false), let related = ZhCardIndex.shared.related[c.id], !related.isEmpty {
                    Text("关联卡牌").foregroundStyle(FS.accent)
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(related,id:\.self) { id in
                                HearthstoneCardRender(cardID:id).frame(width:120)
                                    .help(OfficialCardCatalog.shared.name(id) ?? id)
                            }
                        }
                    }.frame(width:405,height:190)
                }
                Button("关闭") { selectedCard = nil }.keyboardShortcut(.cancelAction)
            }.padding(24)
        }
    }
    private func accepted(_ item:ProgressItem?) -> Bool {
        if status == "全部状态" { return true }
        guard let item else { return false }
        let done = achievements ? item.count == item.total : item.count > 0 || (item.golden ?? 0) > 0
        return done == (status == "已完成" || status == "已拥有")
    }
    private var progress:some View {
        let matching = rows.filter {
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) && accepted($0) &&
            (categories || group == "全部" || ($0.group ?? "其他") == group)
        }
        let groups = Dictionary(grouping:matching) { $0.group ?? "其他" }
        return FSPageScroll {
            if matching.isEmpty { Text("没有符合条件的记录") }
            if categories {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:210),spacing:14)],spacing:14) {
                    ForEach(groups.keys.sorted(),id:\.self) { key in
                        let list = groups[key] ?? []
                        Button {
                            group = key
                            if let tab = store.tabs.last { store.selectTab(tab) }
                        } label: {
                            VStack(spacing:16) {
                                Image(systemName:"rosette").font(.system(size:36))
                                Text(key).foregroundStyle(FS.accent)
                                Text("\(list.filter { $0.count == $0.total }.count) / \(list.count)")
                            }.frame(maxWidth:.infinity,minHeight:160).background(FS.surface)
                        }.buttonStyle(.plain)
                    }
                }
            } else {
                LazyVStack(alignment:.leading,spacing:4) {
                    ForEach(matching) { item in
                        HStack {
                            Text(item.group ?? "").foregroundStyle(FS.textDim).frame(width:164)
                            Text(item.name).foregroundStyle(FS.accent)
                            Text(item.detail ?? "").lineLimit(2)
                            Spacer()
                            if let total = item.total, total > 0 {
                                ProgressView(value:Double(item.count),total:Double(total)).frame(width:180)
                                Text("\(item.count) / \(total)")
                            } else { Text("\(item.count)") }
                        }.padding(14).background(FS.surface)
                    }
                }
            }
        }
    }
    private func resetFilters() { type = "全部类型"; heroClass = "全部职业"; rarity = "全部稀有度" }
    private var cards:some View {
        let map = counts
        let list = library.cards.filter { c in
            (format == "全部" || (format == "标准" ? c.isStandard : c.isWild)) && accepted(map[c.id])
            && (query.isEmpty || c.name.localizedCaseInsensitiveContains(query) || (c.setName ?? c.set).localizedCaseInsensitiveContains(query))
            && (selectedSet == nil || selectedSet == c.set)
        }
        let grouped = Dictionary(grouping:list,by:\.set)
        let width = CGFloat(min(150,max(75,prefs.amount("collectionCardScale"))))*1.6
        let filtered = selectedSet == nil ? list : list.filter { (heroClass == "全部职业" || $0.classes?.contains(heroClass) == true) &&
            (type == "全部类型" || $0.type == type) && (rarity == "全部稀有度" || $0.rarity == rarity) }
        return HStack(alignment:.top,spacing:14) {
          VStack(alignment:.leading) {
            if selectedSet != nil {
                HStack {
                    FSFilterMenu(selection:$heroClass,options:["全部职业"]+Set(library.cards.flatMap { $0.classes ?? [] }).sorted())
                    FSFilterMenu(selection:$rarity,options:["全部稀有度"]+Set(library.cards.compactMap(\.rarity)).sorted())
                    FSFilterMenu(selection:$type,options:["全部类型"]+Set(library.cards.map(\.type)).sorted())
                    Button("重置筛选") { resetFilters(); query = ""; status = "全部状态"; format = "全部" }
                }.zIndex(2)
            }
            FSPageScroll {
                if library.isLoading { ProgressView() }
                else if list.isEmpty { Text(library.errorMessage ?? "没有符合条件的卡牌") }
                else if selectedSet == nil {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:150),spacing:12)],spacing:12) {
                        ForEach(grouped.keys.sorted { (grouped[$0]?.first?.isStandard == true ? 0 : 1,$0) < (grouped[$1]?.first?.isStandard == true ? 0 : 1,$1) },id:\.self) { key in
                            let set = grouped[key] ?? []
                            let normal = CollectionSummary(set,map,golden:false)
                            let golden = CollectionSummary(set,map,golden:true)
                            let title = set.first?.setName ?? key
                            Button { selectedSet = key } label: {
                                VStack(spacing:5) {
                                    AsyncImage(url:URL(string:"https://static.zerotoheroes.com/hearthstone/asset/firestone/images/sets/"+key.lowercased()+".png")) { phase in
                                        if let art = phase.image { art.resizable().scaledToFit() }
                                        else { Text(title).font(FSFont.ui(15,weight:.semibold)).multilineTextAlignment(.center) }
                                    }.frame(width:136,height:84)
                                    Text(normal.total.label)
                                    Text(golden.total.label).foregroundStyle(FS.accent)
                                }.frame(maxWidth:.infinity,minHeight:166).background(FS.surface.opacity(0.68))
                            }.buttonStyle(.plain).help(title)
                        }
                    }
                } else {
                    if filtered.isEmpty { Text("没有符合条件的卡牌") }
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:width+10))]) {
                        ForEach(filtered) { c in
                            Button { selectedCard = c } label: {
                                VStack {
                                    HearthstoneCardRender(cardID:c.id).frame(width:width)
                                    Text(c.name)
                                    if let item = map[c.id] { Text("普通 ×\(item.count)    金色 ×\(item.golden.map(String.init) ?? "—")").foregroundStyle(FS.accent) }
                                }.padding(.bottom,10)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
          }
          CollectionSidePanel(cards:filtered,map:map)
        }
    }
}
