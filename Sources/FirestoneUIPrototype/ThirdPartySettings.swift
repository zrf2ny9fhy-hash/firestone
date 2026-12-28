import SwiftUI
import UniformTypeIdentifiers

private enum ExchangeSheet:String, Identifiable {
    case reports, decks, paste, ranked, collection, share, files, submit, permissions, plays, guru
    var id:String { rawValue }
}

struct ThirdPartySettings:View {
    @State private var sheet:ExchangeSheet?

    var body:some View {
        VStack(spacing:0) {
            Text("第三方").font(FSFont.ui(18,weight:.semibold)).foregroundStyle(SC.gold).padding(.vertical,8)
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    Text("仅按需读取，进入对局后暂停新请求。五个平台均未绑定账号，导出仅在本机保存，投稿需你在网站确认。")
                        .foregroundStyle(SC.dim).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                    HStack {
                        action("导入套牌代码", "square.and.arrow.down", .paste)
                        action("分享我的套牌", "doc.on.doc", .share)
                        action("合作授权", "envelope", .permissions)
                    }
                    partner("HSGuru","suit.spade.fill",0x6D739A,"手动交换",
                            "可导入已保存网页中的套牌。复制自己的套牌码后，前往网站粘贴。回放和收藏直传待授权。") {
                        action("导入网页","doc",.files)
                        action("分享套牌","doc.on.doc",.guru)
                        website("浏览套牌","https://www.hsguru.com/decks")
                    }
                    partner("Vicious Syndicate","chart.line.uptrend.xyaxis",0xAD3B36,"公开周报",
                            "读取环境周报和更新。天梯导出只统计本机的职业对局胜负，暂不直传 vS。") {
                        VStack(alignment:.leading,spacing:10) {
                            HStack(spacing:10) {
                                action("读取周报","newspaper",.reports)
                                action("导入网页","doc",.files)
                                website("套牌库","https://www.vicioussyndicate.com/deck-library/")
                            }
                            HStack(spacing:10) {
                                action("天梯汇总","square.and.arrow.up",.ranked)
                                action("出牌样本","doc.text",.plays)
                                website("贡献说明","https://www.vicioussyndicate.com/data-collection/")
                            }
                        }
                    }
                    partner("Hearthstone-Decks","square.stack.3d.up.fill",0xAC6A20,"公开套牌",
                            "查看高分段套牌资讯。带代码的文章可直接预览，投稿时请自行粘贴代码并提交。") {
                        action("读取套牌","rectangle.stack",.decks)
                        action("准备投稿","square.and.pencil",.submit)
                        website("打开投稿页","https://hearthstone-decks.net/submit/")
                    }
                    partner("Out of Games","sparkles",0x985988,"本机导出",
                            "可以导出已导入本机的卡牌收藏。网站账号关联和收藏同步尚未接入。") {
                        action("导出收藏","square.and.arrow.up",.collection)
                        website("访问网站","https://outof.games/realms/hearthstone/")
                    }
                    partner("HearthPwn","flame.fill",0x97612C,"本机导出",
                            "从网站复制套牌代码即可导入。本机收藏可另存为 JSON，暂不支持账号同步。") {
                        action("导入套牌","square.and.arrow.down",.paste)
                        action("导出收藏","square.and.arrow.up",.collection)
                        website("访问网站","https://www.hearthpwn.com/")
                    }
                    Text("导出的 JSON 使用本应用的格式，第三方网站可能无法直接导入。")
                        .foregroundStyle(SC.dim).fixedSize(horizontal:false,vertical:true)
                }.padding(.horizontal,16).padding(.bottom,18)
            }
        }
        .sheet(item:$sheet) { route in
            switch route {
            case .reports: PartnerReader(feed:.reports)
            case .decks: PartnerReader(feed:.decks)
            case .paste: PartnerDeckSheet()
            case .share: ShareDeckSheet()
            case .guru: ShareDeckSheet(guru:true)
            case .files: PartnerFileSheet()
            case .submit: PartnerSubmissionSheet()
            case .permissions: PartnerRequestSheet()
            case .ranked,.collection,.plays: ExportSheet(route:route)
            }
        }
    }

    private func partner<Actions:View>(_ name:String,_ icon:String,_ color:UInt32,_ badge:String,
                                       _ detail:String,@ViewBuilder actions:()->Actions) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:10) {
                Image(systemName:icon).font(.system(size:17,weight:.semibold)).foregroundStyle(.white)
                    .frame(width:34,height:34).background(Color(hex:color),in:Circle())
                Text(name).font(FSFont.ui(16,weight:.semibold))
                Spacer()
                Text(badge).font(FSFont.ui(12)).foregroundStyle(SC.gold)
            }
            Text(detail).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:10) { actions() }
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(SC.panel)
    }

    private func action(_ text:String,_ icon:String,_ route:ExchangeSheet) -> some View {
        Button { sheet = route } label:{ Label(text,systemImage:icon).partnerButton() }
    }
    private func website(_ text:String,_ url:String) -> some View {
        Link(destination:URL(string:url)!) { Label(text,systemImage:"arrow.up.right").foregroundStyle(SC.gold) }
    }
}

extension View {
    func partnerButton() -> some View {
        font(FSFont.ui(13)).foregroundStyle(SC.gold).padding(.horizontal,10).frame(height:30)
            .background(SC.panel2,in:RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).stroke(SC.line))
    }
    func partnerPanel() -> some View {
        padding(18).frame(width:530,height:440,alignment:.topLeading)
            .font(FSFont.ui(13)).foregroundStyle(SC.text).background(SC.bg).buttonStyle(.plain)
            .preferredColorScheme(.dark)
    }
}

struct PanelTitle:View {
    let text:String
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        HStack {
            Text(text).font(FSFont.ui(18,weight:.semibold)).foregroundStyle(SC.gold)
            Spacer()
            Button { dismiss() } label: { Image(systemName:"xmark").frame(width:24,height:24) }
                .accessibilityLabel("关闭").keyboardShortcut(.cancelAction)
        }
    }
}

private struct PartnerReader:View {
    let feed:PartnerFeed
    @State private var rows = [PartnerFeed.Article]()
    @State private var selected:PartnerFeed.Article?
    @State private var generation = 0
    @State private var loading = true
    @State private var status = ""
    @State private var onlyCodes = false
    @State private var source:URL?
    @State private var cached = false

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            PanelTitle(text:feed.title)
            HStack {
                Text(loading ? "正在读取公开订阅…" : status).foregroundStyle(SC.dim)
                Spacer()
                if rows.contains(where: { $0.deck != nil }) {
                    Toggle("只看有代码的套牌",isOn:$onlyCodes)
                }
                Button { generation += 1 } label:{ Label("刷新",systemImage:"arrow.clockwise").partnerButton() }
                    .disabled(loading)
            }
            ScrollView {
                LazyVStack(spacing:8) {
                    ForEach(rows.filter { !onlyCodes || $0.deck != nil }) { article in
                        VStack(alignment:.leading,spacing:8) {
                            Text(article.title).font(FSFont.ui(14,weight:.medium)).fixedSize(horizontal:false,vertical:true)
                            HStack {
                                if let date = article.date { Text(date,style:.date).foregroundStyle(SC.dim) }
                                Spacer()
                                if article.deck != nil {
                                    Button { selected = article } label: { Text("预览套牌").partnerButton() }
                                }
                                Link("查看原文 ↗",destination:article.id).foregroundStyle(SC.gold)
                            }
                        }.padding(12).background(SC.panel)
                    }
                }
            }
            HStack {
                if let source {
                    Text(source == PartnerFeed.deckPosts ? "公开文章接口" : (feed == .decks ? "备用 RSS · 部分文章缺少代码" : "公开 RSS"))
                    if cached { Text("· 5 分钟内缓存") }
                }
                Spacer()
                Link("访问原站 ↗",destination:feed.url.deletingLastPathComponent()).foregroundStyle(SC.gold)
            }.foregroundStyle(SC.dim)
        }.partnerPanel()
        .task(id:generation,priority:.utility) {
            loading = true
            defer { loading = false }
            do {
                let snapshot:PartnerFeed.Snapshot
                if generation == 0, let latest = PartnerAccess.recent(feed) {
                    snapshot = latest
                    cached = true
                } else {
                    guard !PartnerAccess.inGame else { status = PartnerAccess.paused; return }
                    snapshot = try await feed.fetch()
                    try Task.checkCancellation()
                    PartnerAccess.cache[feed] = snapshot
                    cached = false
                }
                source = snapshot.source
                rows = snapshot.articles
                let count = rows.filter { $0.deck != nil }.count
                if count == 0 { onlyCodes = false }
                status = "\(rows.count) 篇" + (feed == .decks ? " · \(count) 套含代码" : "") +
                    " · " + snapshot.readAt.formatted(date:.omitted,time:.shortened)
            } catch {
                if !Task.isCancelled { status = rows.isEmpty ? "读取失败，请重试或访问原站。" : "刷新失败，已保留上次内容。" }
            }
        }
        .sheet(item:$selected) { PartnerDeckSheet(deck:$0.deck,title:$0.title) }
    }
}

struct PartnerDeckSheet:View {
    @State private var input = ""
    @State private var preview:PartnerDeck?
    @State private var name:String
    @State private var notice = ""
    private let fromFeed:Bool
    private let shortage:DeckShortage?
    @State private var onlyMissing = false

    init(deck:PartnerDeck? = nil,title:String = "",shortage:DeckShortage? = nil) {
        self.shortage = shortage
        _onlyMissing = State(initialValue:(shortage?.count ?? 0) > 0)
        _preview = State(initialValue:deck)
        _name = State(initialValue:title)
        fromFeed = deck != nil
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            PanelTitle(text:preview == nil ? "导入套牌" : "套牌预览")
            if let deck = preview {
                TextField("套牌名称",text:$name).textFieldStyle(.roundedBorder)
                HStack {
                    Text(deck.label + (deck.sideboard.isEmpty ? "" : " ＋ 备牌 \(deck.sideboard.reduce(0) { $0 + $1.count }) 张")).foregroundStyle(SC.gold)
                    Spacer()
                    Text("仅校验结构，以游戏为准").font(FSFont.ui(12)).foregroundStyle(SC.dim)
                }
                if let shortage {
                    HStack {
                        Text(shortage.label).foregroundStyle(SC.gold)
                        Spacer()
                        if shortage.count > 0 {
                            Button { onlyMissing.toggle() } label: {
                                Text(onlyMissing ? "查看完整套牌" : "只看缺卡").partnerButton()
                            }
                        }
                    }
                }
                ScrollView {
                    VStack(spacing:5) {
                        if onlyMissing, let shortage, shortage.count > 0 {
                            ForEach(shortage.items) { row in
                                HStack {
                                    Text(row.card.name).lineLimit(1)
                                    Spacer()
                                    Text("拥有 \(row.owned)/\(row.need)").foregroundStyle(SC.dim)
                                    Text("缺 \(row.missing)").foregroundStyle(SC.gold).frame(width:48)
                                    Text(row.unitCost.map { $0 == 0 ? "免费解锁" : "\($0 * row.missing) 尘" } ?? "待核实")
                                        .foregroundStyle(SC.dim).frame(width:78,alignment:.trailing)
                                }
                            }
                        } else {
                            list(deck.cards)
                            if !deck.sideboard.isEmpty {
                                Text("备牌 · 复制时保留原始代码").foregroundStyle(SC.gold).padding(.top,6)
                                list(deck.sideboard)
                            }
                        }
                    }.padding(10)
                }.background(SC.panel)
                HStack {
                    if !fromFeed {
                        Button { preview = nil; notice = "" } label:{ Text("返回").partnerButton() }
                    }
                    Spacer()
                    Button { notice = copyDeck(deck.code) } label:{ Text("复制代码").partnerButton() }
                    Button { notice = deck.save(name:name,to:.shared) } label:{ Text("保存到我的套牌").partnerButton() }
                }
            } else {
                Text("粘贴一套标准或狂野套牌的代码、游戏导出文本，或含 deckcode 参数的链接。链接只在本机解析。")
                    .fixedSize(horizontal:false,vertical:true).lineSpacing(4)
                TextEditor(text:$input).font(.system(size:13,design:.monospaced))
                    .scrollContentBackground(.hidden).padding(8).background(SC.panel)
                HStack {
                    Button {
                        input = NSPasteboard.general.string(forType:.string) ?? ""
                        notice = input.isEmpty ? "剪贴板中没有文字。" : ""
                    } label:{ Text("粘贴").partnerButton() }
                    Spacer()
                    Button {
                        guard let deck = PartnerDeck.extract(input) else {
                            notice = "请粘贴一套完整的标准或狂野套牌代码。"
                            return
                        }
                        let title = input.split(whereSeparator:\.isNewline).first { $0.hasPrefix("### ") }
                        name = title.map { String($0.dropFirst(4).prefix(100)) } ?? deck.label
                        preview = deck
                        notice = ""
                    } label:{ Text("预览套牌").partnerButton() }
                }
            }
            Text(notice).foregroundStyle(SC.gold).frame(height:18)
        }.partnerPanel()
    }

    private func list(_ cards:[DeckCard]) -> some View {
        ForEach(Array(cards.enumerated()),id:\.offset) { _,card in
            HStack {
                Text("\(card.cost)").foregroundStyle(SC.gold).frame(width:24)
                Text(card.name)
                Spacer()
                Text("× \(card.count)").foregroundStyle(SC.dim)
            }
        }
    }
}

@MainActor private func copyDeck(_ code:String) -> String {
    NSPasteboard.general.clearContents()
    return NSPasteboard.general.setString(code,forType:.string) ? "已复制套牌代码。" : "复制失败，请重试。"
}

private struct ShareDeckSheet:View {
    var guru = false
    @State private var decks = [DeckSummary]()
    @State private var notice = ""
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            PanelTitle(text:guru ? "分享套牌至 HSGuru" : "分享我的套牌")
            Text("仅将所选套牌的代码复制到剪贴板。名称、账号和战绩不会一同复制。")
            if decks.isEmpty { Text("暂无可分享的套牌。请先导入或保存一套完整套牌。").foregroundStyle(SC.dim) }
            ScrollView {
                LazyVStack {
                    ForEach(decks) { deck in
                        HStack {
                            VStack(alignment:.leading,spacing:4) {
                                Text(deck.deckName).lineLimit(2)
                                Text(arenaClassZh(deck.heroClass) + " · " + deck.format).foregroundStyle(SC.dim)
                            }
                            Spacer()
                            Button {
                                if let code = PartnerDeck.shareCode(deck) { notice = copyDeck(code) }
                            } label: { Text("复制代码").partnerButton() }
                        }.padding(10).background(SC.panel)
                    }
                }
            }
            HStack {
                Text(notice)
                Spacer()
                if guru {
                    Link("前往 HSGuru 粘贴 ↗",destination:URL(string:"https://www.hsguru.com/")!).foregroundStyle(SC.gold)
                } else {
                    Link("前往 Hearthstone-Decks 投稿 ↗",destination:URL(string:"https://hearthstone-decks.net/submit/")!)
                        .foregroundStyle(SC.gold)
                }
            }
        }.partnerPanel()
        .task {
            guard !PartnerAccess.inGame else { notice = PartnerAccess.paused; return }
            let saved = MyDecksStore.shared.load() ?? []
            decks = await Task.detached(priority:.utility) { saved.filter { PartnerDeck.shareCode($0) != nil } }.value
        }
    }
}

private struct ExportSheet:View {
    let route:ExchangeSheet
    private var collection:Bool { route == .collection }
    @State private var export:PartnerExport?
    @State private var notice = "正在准备本机数据…"
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            PanelTitle(text:collection ? "导出本机收藏" : (route == .plays ? "本机出牌样本 · 最多 50 场" : "导出天梯汇总"))
            Text("仅保存到你指定的位置。使用本应用的 JSON 格式，网站可能无法直接导入。")
                .fixedSize(horizontal:false,vertical:true).foregroundStyle(SC.dim)
            if let export {
                Text(export.summary)
                ScrollView {
                    Text(String(decoding:export.data.prefix(3000),as:UTF8.self))
                        .font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                        .padding(10).frame(maxWidth:.infinity,alignment:.leading)
                }.background(SC.panel)
                if export.data.count > 3000 { Text("仅预览开头部分，保存时包含全部记录。").foregroundStyle(SC.dim) }
                Button {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.json]
                    panel.nameFieldStringValue = export.file
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    do {
                        try export.data.write(to:url,options:.atomic)
                        notice = "文件已保存。"
                    } catch { notice = "保存失败，请检查所选位置。" }
                } label:{ Text("另存为 JSON…").partnerButton() }
            }
            Text(notice).foregroundStyle(SC.gold).fixedSize(horizontal:false,vertical:true)
        }.partnerPanel()
        .task {
            guard !PartnerAccess.inGame else { notice = PartnerAccess.paused; return }
            do {
                if collection {
                    export = try await Task.detached(priority:.utility) {
                        let rows = try ProgressFile.load("cards",as:ProgressItem.self) { _ in true }
                        return try PartnerExport.collection(rows)
                    }.value
                } else {
                    let games = LocalHistory.shared.games
                    let plays = route == .plays
                    export = try await Task.detached(priority:.utility) {
                        try plays ? PartnerExport.publicPlays(games) : PartnerExport.ranked(games)
                    }.value
                }
                notice = export != nil ? "" : (collection ? "暂无可导出的卡牌，请先在收藏页导入卡牌数据。" : "暂无已知职业与胜负的标准或狂野天梯记录。")
            } catch { notice = "无法读取本机记录，未生成文件。" }
        }
    }
}
