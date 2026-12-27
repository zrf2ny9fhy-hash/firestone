import AppKit
import SwiftUI

struct MetaFilters:View {
    @ObservedObject private var hub = IndependentStats.shared
    private var source:String { hub.source(.constructed).rawValue }
    @EnvironmentObject private var backend:ConstructedMetaBackend
    static let heroClassPairs: [(String, String)] = [
        ("Paladin", "圣骑士"), ("Druid", "德鲁伊"), ("Demon Hunter", "恶魔猎手"), ("Warrior", "战士"),
        ("Warlock", "术士"), ("Death Knight", "死亡骑士"), ("Mage", "法师"), ("Rogue", "潜行者"),
        ("Priest", "牧师"), ("Hunter", "猎人"), ("Shaman", "萨满祭司")
    ]
    private var heroClassFilterOptions: [MetaMultiFilterOption] {
        Self.heroClassPairs.map { en, zh in MetaMultiFilterOption(id: en, label: zh, icon: ClassCrestStore.image(en)) }
    }
    private var archetypeFilterOptions: [MetaMultiFilterOption] {
        backend.archetypeOptions.filter { $0 != "所有类型" }.map { a in
            let cls = backend.rows.first(where: { $0.archetype == a })?.heroClass ?? ""
            return MetaMultiFilterOption(id: a, label: a, icon: ClassCrestStore.image(cls))
        }
    }

    var body:some View {
        VStack(spacing:8) {
            HStack(spacing:8) {
                FSFilterMenu(selection:$backend.format,options:backend.formatOptions,width:123)
                if !backend.custom && !backend.personal {
                    FSFilterMenu(selection:$backend.patch,options:backend.patchOptions,width:119)
                    FSFilterMenu(selection:$backend.rank,options:backend.rankOptions,width:110)
                }
                MetaMultiFilterMenu(selection:$backend.heroClasses,options:heroClassFilterOptions,width:127,menuWidth:180,emptyLabel:"所有职业")
                MetaMultiFilterMenu(selection:$backend.archetypes,options:archetypeFilterOptions,width:154,menuWidth:320,emptyLabel:"所有类型")
                if !backend.personal { FSFilterMenu(selection:$backend.minGames,options:backend.minGamesOptions,width:133) }
                Spacer(minLength:0)
            }
            HStack(spacing:8) {
                if !backend.personal { FSFilterMenu(selection:$backend.dust,options:backend.dustOptions,width:170) }
                MetaMultiFilterMenu(selection:$backend.selectedCards,options:backend.cardOptions,width:160,menuWidth:260,emptyLabel:"选择卡牌")
                    .help("仅显示同时包含所选卡牌的套牌")
                Spacer(minLength:0)
                Toggle("保守胜率估计",isOn:$backend.conservativeWinrate).toggleStyle(FirestoneSwitch(tint:BGInk.light))
                    .help("使用 95% Wilson 置信区间下限，详情页仍显示原始胜率")
            }
            HStack {
                Spacer(minLength:0)
                Text(backend.sourceLabel).font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                if backend.isLoading { ProgressView().controlSize(.small) }
                else {
                    Button { Task { await backend.loadScope(force:true) } } label: { Image(systemName:"arrow.clockwise") }
                        .buttonStyle(.plain).help("刷新当前环境套牌")
                }
            }
        }.task(id:backend.scope+"|"+source) { await backend.loadScope() }
        .onReceive(NotificationCenter.default.publisher(for:.myDecksDidChange)) { _ in
            if backend.personal { backend.loadPersonal(LocalHistory.shared.games) }
        }
    }
}

struct ConstructedMetaDecksView: View {
    @EnvironmentObject private var backend: ConstructedMetaBackend
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    @State private var recommendations = false
    @State private var selectedRow: MetaDeckRow?
    @State private var sortField = "胜率"
    @State private var sortAscending = false
    @State private var hoveredRow: String?

    private var sortedRows: [MetaDeckRow] {
        let rows = backend.filteredRows
        return rows.sorted { lhs, rhs in
            let (a,b) = sortAscending ? (lhs,rhs) : (rhs,lhs)
            let less: Bool
            switch sortField {
            case "职业": less = a.heroClass < b.heroClass
            case "套牌类型": less = a.archetype < b.archetype
            case "对局": less = a.games < b.games
            case "消耗":
                if (lhs.knownCost == false) != (rhs.knownCost == false) { return rhs.knownCost == false }
                less = a.cost < b.cost
            default: less = backend.displayedRate(a) < backend.displayedRate(b)
            }
            return less
        }
    }

    private func headerButton(_ label: String) -> some View {
        Button {
            if sortField == label { sortAscending.toggle() } else { sortField = label; sortAscending = false }
        } label: {
            HStack(spacing: 3) {
                Text(label)
                Text(sortField == label ? (sortAscending ? "▴" : "▾") : "↕")
                    .font(.system(size: 9)).foregroundStyle(FS.textDim.opacity(0.7))
            }
        }.buttonStyle(.plain)
    }

    var body: some View {
        Group {
            if let selectedRow {
                MetaDeckDetailView(row: selectedRow) { self.selectedRow = nil }
            } else {
                VStack(alignment:.leading,spacing:8) {
                    HStack(spacing:6) {
                        sourceButton("环境统计",recommend:false)
                        sourceButton("Hearthstone-Decks 推荐",recommend:true)
                        Spacer()
                    }.padding(.horizontal,24)
                    if recommendations {
                        RecommendationView()
                    } else { metaList }
                }
            }
        }
        .task {
            await refLib.loadIfNeeded()
            if selectedRow == nil, let i = CommandLine.arguments.firstIndex(of: "--meta-id"),
               CommandLine.arguments.indices.contains(i + 1) {
                selectedRow = backend.rows.first { $0.id == CommandLine.arguments[i + 1] }
            }
        }
    }

    private func sourceButton(_ title:String,recommend:Bool) -> some View {
        Button { recommendations = recommend } label: {
            Text(title).font(FSFont.ui(14,weight:.medium))
                .foregroundStyle(recommendations == recommend ? FS.accent : FS.tabInactive)
                .padding(.horizontal,14).frame(height:32)
                .background(recommendations == recommend ? FS.surfaceRaised : FS.surface,in:RoundedRectangle(cornerRadius:5))
        }.buttonStyle(.plain)
    }

    private var metaList: some View {
        VStack(alignment: .leading, spacing: 8) {
            MetaFilters().zIndex(100)

            if let error = backend.loadError {
                Text(error).foregroundStyle(FS.loss).padding(.top, 40)
            } else if backend.isLoading && backend.rows.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FSPageScroll {
                    LazyVStack(spacing: 6) {
                        HStack(spacing: 0) {
                            headerButton("职业").frame(width: 95, alignment: .leading)
                            headerButton("套牌类型").frame(maxWidth: .infinity, alignment: .leading)
                            headerButton("胜率").frame(width: 92, alignment: .trailing)
                            headerButton("对局").frame(width: 85, alignment: .trailing)
                            headerButton("消耗").frame(width: 92, alignment: .trailing)
                            Text("卡牌").frame(width: 264, alignment: .leading)
                        }
                        .font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.textDim)
                        .padding(.horizontal, 16).frame(height: 34)

                        let decks = sortedRows
                        ForEach(decks) { row in
                            Button { selectedRow = row } label: {
                                metaRow(row)
                                    .background(hoveredRow == row.id ? Color.white.opacity(0.06) : Color.clear)
                            }.buttonStyle(.plain)
                            .onHover { inside in hoveredRow = inside ? row.id : (hoveredRow == row.id ? nil : hoveredRow) }
                        }
                        if decks.isEmpty {
                            Text(backend.personal ? "没有符合筛选的本机天梯记录" : "没有符合过滤条件的环境套牌。").foregroundStyle(FS.textDim).padding(.top, 60)
                        }
                    }
                    .padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }

    private func classView(_ heroClass: String, size: CGFloat) -> some View {
        Group {
            if let crest = ClassCrestStore.image(heroClass) {
                Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            } else {
                Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x624a4a)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: size, height: size)
                    .overlay(Text(String(heroClass.prefix(1))).font(FSFont.ui(size * 0.35, weight: .bold)).foregroundStyle(FS.background))
            }
        }
    }

    private func metaRow(_ row: MetaDeckRow) -> some View {
        HStack(spacing: 0) {
            classView(row.heroClass, size: 45).frame(width: 95, alignment: .leading)
            Text(row.displayName).lineLimit(2).font(FSFont.ui(15)).foregroundStyle(FS.textBright).frame(maxWidth: .infinity, alignment: .leading)
            Text(String(format:"%.1f%%",backend.displayedRate(row))).font(FSFont.ui(14, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent).frame(width: 92, alignment: .trailing)
            Text("\(row.games)").font(FSFont.ui(14)).monospacedDigit().foregroundStyle(FS.text).frame(width: 85, alignment: .trailing)
            Text(row.knownCost == false ? "–" : "\(row.cost.formatted()) 尘").help("估算合成费用，核心系列按免费计算").font(FSFont.ui(14)).monospacedDigit().foregroundStyle(FS.text).frame(width: 92, alignment: .trailing)
            MetaHighlightsView(cards:backend.highlights([row]))
        }
        .padding(.horizontal, 16).frame(height: 78)
        .background(FS.surface.opacity(0.36), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.45), lineWidth: 1))
    }
}

private struct MetaDeckDetailView: View {
    @EnvironmentObject private var backend:ConstructedMetaBackend
    let row: MetaDeckRow
    let onBack: () -> Void
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    @EnvironmentObject private var store: PrototypeStore
    @State private var hoveredCard: RefCard?
    @State private var hoveredKey: String?
    @State private var cardFrames: [String: CGRect] = [:]
    @State private var pinnedCard: RefCard?
    @State private var pinnedKey: String?

    var body: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button(action: onBack) { Image(systemName: "chevron.left").font(.system(size: 22, weight: .semibold)).foregroundStyle(FS.accent) }.buttonStyle(.plain)
                    if let crest = ClassCrestStore.image(row.heroClass) { Image(nsImage: crest).resizable().scaledToFit().frame(width: 34, height: 34) }
                    Text(row.displayName).font(FSFont.ui(25, weight: .semibold)).foregroundStyle(FS.accent)
                    Spacer()
                }
                Text("环境套牌 · "+row.detail.format).foregroundStyle(FS.textDim)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        classView(row.heroClass, size: 70)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.displayName).font(FSFont.ui(25, weight: .medium)).foregroundStyle(FS.accent)
                            Text("套牌模式  \(row.detail.format)").font(FSFont.ui(12)).foregroundStyle(FS.text)
                            Text("对局  \(row.games)      胜率  \(row.winrateLabel)").font(FSFont.ui(12)).foregroundStyle(FS.text)
                        }
                        Spacer()
                        VStack(alignment:.leading, spacing: 8) {
                            if let code = row.deckCode, LiveDeck.decode(code,name:"") != nil {
                                Button("复制套牌码") { copy(code) }
                            }
                            if !row.detail.coreCards.isEmpty {
                                Button("复制核心卡表") {
                                    copy(row.detail.coreCards.map { "\($0.count)× \($0.name)" }.joined(separator:"\n"))
                                }
                            }
                            if let code = row.deckCode, LiveDeck.decode(code,name:"") != nil,
                               let encoded = code.addingPercentEncoding(withAllowedCharacters:.alphanumerics),
                               let url = URL(string:"https://hearthstone.blizzard.com/zh-cn/deckbuilder?deckcode="+encoded) {
                                Link("在炉石官网查看",destination:url)
                            }
                        }.font(FSFont.ui(13))
                    }
                }
                .padding(18).frame(maxWidth: 680, alignment: .leading)
                .background(FS.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(FS.accent.opacity(0.65), lineWidth: 1))

                HStack(spacing: 26) {
                    Text("卡牌").font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent)
                    lockedLabel("卡牌统计")
                    lockedLabel("对阵数据")
                }
                .padding(.top, 10)
                Rectangle().fill(FS.line).frame(height: 1)

                let hasCardData = !(row.detail.coreCards.isEmpty && row.detail.removedCards.isEmpty && row.detail.addedCards.isEmpty)
                if !hasCardData {
                    Text("当前快照未提供此套牌的卡牌列表。").foregroundStyle(FS.textDim).padding(.vertical, 30)
                } else {
                    // Firestone constructed-meta-deck-details-cards.component.scss:
                    // .constructed-meta-deck-details-cards { justify-content: space-around }
                    // .container { flex-basis: 23% } → 1232 * 23% ≈ 283.4pt, same narrow look as deckbuilder.
                    HStack(alignment: .top, spacing: 22) {
                        if !row.detail.coreCards.isEmpty {
                            cardColumn("核心卡牌 (\(row.detail.coreCards.reduce(0) { $0 + $1.count }) 张)", cards: row.detail.coreCards)
                                .frame(width: 246, alignment: .topLeading)
                        }
                        if !row.detail.removedCards.isEmpty {
                            cardColumn("移除卡牌 (\(row.detail.removedCards.reduce(0) { $0 + $1.count }) 张)", cards: row.detail.removedCards, tint: Color(hex: 0x6e4c8e))
                                .frame(width: 246, alignment: .topLeading)
                        }
                        if !row.detail.addedCards.isEmpty {
                            cardColumn((row.detail.coreCards.isEmpty ? "实际牌表" : "新增卡牌")+" (\(row.detail.addedCards.reduce(0) { $0 + $1.count }) 张)", cards: row.detail.addedCards, tint: FS.accent)
                                .frame(width: 246, alignment: .topLeading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                Text(backend.sourceLabel)
                    .font(FSFont.ui(11)).foregroundStyle(FS.textDim)
            }
            .padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 24)
            .coordinateSpace(name: "metaDetail")
            .onPreferenceChange(MetaCardFrameKey.self) { cardFrames = $0 }
            .overlay(alignment: .topLeading) { metaHoverPreview }
            .overlay {
                if pinnedCard != nil {
                    Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture {
                        pinnedCard = nil; pinnedKey = nil
                        hoveredCard = nil; hoveredKey = nil
                    }
                }
            }
        }
        .task {
            await refLib.loadIfNeeded()
            while !refLib.isLoaded { try? await Task.sleep(nanoseconds: 50_000_000) }
            if let i = CommandLine.arguments.firstIndex(of: "--meta-hover-card"), CommandLine.arguments.indices.contains(i + 1) {
                pinnedCard = refLib.card(named: CommandLine.arguments[i + 1])
            }
        }
    }

    private var metaHoverPreview: some View {
        GeometryReader { geo in
            let preview = pinnedCard ?? hoveredCard
            let previewKey = pinnedKey ?? hoveredKey ?? preview.flatMap { p in cardFrames.keys.first(where: { $0.hasSuffix("#\(p.name)") }) }
            if let preview, let previewKey, let frame = cardFrames[previewKey] {
                let itemHeight: CGFloat = 260 * 776 / 512
                let fitsRight = frame.maxX + 22 + 260 <= geo.size.width
                let x = fitsRight ? frame.maxX + 22 : max(8, frame.minX - 22 - 260)
                HearthstoneCardRender(cardID: preview.id, size: "512x").frame(width: 260)
                    .offset(x: x, y: frame.midY - itemHeight / 2)
                    .allowsHitTesting(false)
                    .shadow(radius: 20)
            }
        }
    }

    private func classView(_ heroClass: String, size: CGFloat) -> some View {
        Group {
            if let crest = ClassCrestStore.image(heroClass) {
                Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            } else {
                Circle().fill(FS.surfaceRaised).frame(width: size, height: size)
            }
        }
    }

    private func copy(_ text:String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        store.flash(pb.setString(text,forType:.string) ? "已复制到剪贴板" : "复制失败")
    }

    private func miniFilter(_ label: String) -> some View {
        HStack(spacing: 12) { Text(label).font(.system(size: 12)); Image(systemName: "triangle.fill").font(.system(size: 6)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent) }
            .foregroundStyle(FS.textBright).padding(.horizontal, 10).frame(height: 28)
            .background(FS.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.lineStrong, lineWidth: 1))
    }

    private func lockedLabel(_ label: String) -> some View {
        HStack(spacing: 5) { Image(systemName: "lock.fill").foregroundStyle(FS.accent); Text(label).foregroundStyle(FS.textDim) }.font(.system(size: 15))
    }

    private func cardColumn(_ title: String, cards: [MetaCardEntry], tint: Color = FS.surfaceRaised) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(FSFont.ui(14)).foregroundStyle(FS.accent.opacity(0.8))
            VStack(spacing: 1) {
            ForEach(Array(cards.enumerated()), id: \.offset) { index, card in
                let ref = OfficialCardCatalog.shared.reference(card.id,fallback:refLib.card(named:card.name))
                let stateKey = "\(title)#\(index)#\(card.name)"
                Button {
                    guard let ref else { return }
                    if pinnedKey == stateKey { pinnedCard = nil; pinnedKey = nil; hoveredCard = nil; hoveredKey = nil }
                    else { pinnedCard = ref; pinnedKey = stateKey; hoveredCard = ref; hoveredKey = stateKey }
                } label: {
                    FirestoneDeckCardRow(artID: ref?.id, cost: card.cost, name: card.name, count: card.count, isLegendary: card.isLegendary, rarity: ref?.rarity, height: 26, highlighted: pinnedKey == stateKey, onHoverChange: { inside in
                        guard pinnedKey == nil else { return }
                        if inside { hoveredCard = ref; hoveredKey = stateKey }
                        else if hoveredKey == stateKey { hoveredCard = nil; hoveredKey = nil }
                    })
                }.buttonStyle(.plain).help("Click to pin \(card.name) card preview")
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: MetaCardFrameKey.self, value: [stateKey: proxy.frame(in: .named("metaDetail"))])
                })
            }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}


private struct MetaCardFrameKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}
