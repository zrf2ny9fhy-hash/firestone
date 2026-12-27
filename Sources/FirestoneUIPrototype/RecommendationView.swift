import SwiftUI

struct RecommendationView:View {
    @StateObject private var model = RecommendationModel()
    @State private var format = "全部模式"
    @State private var classes = Set<String>()
    @State private var order = DeckRecommendation.Order.match.rawValue
    @State private var ready = false
    @State private var selected:DeckRecommendation?

    private var classOptions:[MetaMultiFilterOption] {
        MetaFilters.heroClassPairs.map { name,label in
            MetaMultiFilterOption(id:name,label:label,icon:ClassCrestStore.image(name))
        }
    }
    private var visible:[DeckRecommendation] {
        DeckRecommendation.filter(model.rows,format:format,classes:classes,ready:ready && model.inventory != nil,
            order:model.inventory == nil ? .newest : DeckRecommendation.Order(rawValue:order) ?? .match)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:8) {
                FSFilterMenu(selection:$format,options:["全部模式","Standard","Wild"],width:120)
                MetaMultiFilterMenu(selection:$classes,options:classOptions,width:130,menuWidth:190,emptyLabel:"所有职业")
                if model.inventory != nil {
                    FSFilterMenu(selection:$order,options:DeckRecommendation.Order.allCases.map(\.rawValue),width:144)
                    Toggle("仅已集齐",isOn:$ready).toggleStyle(FirestoneSwitch(tint:BGInk.light))
                } else {
                    Text("按最新发布排序").foregroundStyle(FS.textDim)
                }
                Spacer()
                Text(model.feedLabel).font(FSFont.ui(11)).foregroundStyle(FS.textDim).lineLimit(1)
                if model.loading { ProgressView().controlSize(.small) }
                else {
                    Button { Task(priority:.utility) { await model.load(force:true) } } label: {
                        Image(systemName:"arrow.clockwise").frame(width:28,height:28)
                    }.help("刷新 Hearthstone-Decks 推荐")
                }
            }.zIndex(2)
            HStack(spacing:10) {
                Image(systemName:"rectangle.stack").foregroundStyle(FS.tabInactive)
                Text(model.collectionLabel).foregroundStyle(FS.text)
                Spacer()
                Button("使用本机收藏") {
                    Task(priority:.utility) { await model.load(reset:true) }
                }.foregroundStyle(FS.tabInactive).disabled(model.loading)
                Button("选择收藏 JSON…") {
                    ProgressFile.choose { file in
                        Task(priority:.utility) { await model.load(file:file) }
                    }
                }.foregroundStyle(FS.accent).disabled(model.loading)
                .help("本次临时比对。支持收藏页导入格式及第三方页的收藏导出格式，不会覆盖原收藏。")
            }.padding(.horizontal,12).frame(height:38).background(FS.surface,in:RoundedRectangle(cornerRadius:5))
            if !model.notice.isEmpty { Text(model.notice).foregroundStyle(FS.accent) }
            let rows = visible
            HStack {
                Text("\(rows.count) / \(model.rows.count) 套").foregroundStyle(FS.accent)
                Text(model.inventory == nil ? "排名与战绩来自投稿标题，不代表整体胜率。" :
                    "按完整收藏估算，未列出的卡牌按 0 张计。含备牌，核心卡不计尘。")
                    .foregroundStyle(FS.textDim).lineLimit(2)
                Spacer()
                Button("重置筛选") { classes = []; format = "全部模式"; ready = false; order = DeckRecommendation.Order.match.rawValue }
                    .foregroundStyle(FS.tabInactive)
            }.font(FSFont.ui(12))
            if rows.isEmpty {
                Text(model.loading ? "正在读取套牌…" : (model.rows.isEmpty ? "暂无可用套牌" : "没有符合筛选条件的套牌"))
                    .foregroundStyle(FS.textDim).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                FSPageScroll {
                    LazyVStack(spacing:6) {
                        ForEach(rows) { row in
                            RecommendationRow(row:row) { selected = row }
                        }
                    }.padding(.bottom,14)
                }
            }
        }
        .font(FSFont.ui(13)).foregroundStyle(FS.text).buttonStyle(.plain).padding(.horizontal,24)
        .task(priority:.utility) { await model.load() }
        .sheet(item:$selected) { row in
            PartnerDeckSheet(deck:row.deck,title:row.article.title,shortage:row.shortage)
        }
    }
}

struct RecommendationRow:View {
    let row:DeckRecommendation
    let select:()->Void
    @State private var hovering = false
    var body:some View {
        HStack(spacing:12) {
            Button(action:select) {
                HStack(spacing:12) {
                    if let crest = ClassCrestStore.image(row.deck.hero) {
                        Image(nsImage:crest).resizable().scaledToFit().frame(width:42,height:42)
                    }
                    VStack(alignment:.leading,spacing:6) {
                        Text(row.article.title).font(FSFont.ui(14,weight:.medium)).lineLimit(2).foregroundStyle(FS.textBright)
                        HStack(spacing:9) {
                            Text(row.deck.label).foregroundStyle(FS.tabInactive)
                            if let date = row.article.date { Text(date,style:.date).foregroundStyle(FS.textDim) }
                        }.font(FSFont.ui(12))
                    }
                    Spacer(minLength:4)
                    VStack(alignment:.trailing,spacing:6) {
                        Text(row.shortage?.label ?? "未比对").foregroundStyle(row.shortage?.count == 0 ? FS.win : FS.text)
                        Text((row.shortage?.count ?? 0) > 0 ? "查看缺卡与套牌 ›" : "预览套牌 ›").foregroundStyle(FS.accent)
                    }.fixedSize()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Link(destination:row.article.id) {
                Image(systemName:"arrow.up.right.square").foregroundStyle(FS.tabInactive).frame(width:24,height:30)
            }.help("查看 Hearthstone-Decks 原文")
        }
        .padding(.horizontal,14).frame(minHeight:74)
        .background(hovering ? FS.surfaceRaised.opacity(0.62) : FS.surface.opacity(0.55),in:RoundedRectangle(cornerRadius:5))
        .onHover { hovering = $0 }
    }
}
