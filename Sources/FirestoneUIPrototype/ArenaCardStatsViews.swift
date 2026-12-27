import SwiftUI

struct ArenaCardStatsView: View {
    @EnvironmentObject private var backend: ArenaCardStatsBackend
    @EnvironmentObject private var library: ReferenceLibraryBackend
    @ObservedObject private var hub = IndependentStats.shared
    @State private var subtab = IndependentStats.shared.independentFor(.arena) ? "Independent" : "Stats"
    @StateObject private var legends = ArenaLegendariesBackend()
    @State private var hideLowData = false
    @State private var legendSort = "Offered"
    @State private var legendDetailID: String? = nil
    @State private var legendActiveKey: String? = nil
    @State private var legendDetailAnchor: CGRect = .zero
    @State private var discoverQuery = ""
    @State private var discoverClassFilter = "所有职业"
    @State private var discoverSortField = "使用次数"
    @State private var discoverSortAscending = false
    @State private var discoverHoveredCard: RefCard?
    @State private var discoverPinnedCard: RefCard?
    @State private var discoverRowRects: [String: CGRect] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if subtab != "Independent" { ViewThatFits(in:.horizontal) {
                HStack(spacing:8) { filters; actions }.fixedSize(horizontal:true,vertical:false)
                VStack(alignment:.leading,spacing:8) { filters; actions }
            }.zIndex(100) }

            HStack(spacing: 22) {
                ForEach(["Independent","Stats", "Discover", "Legendaries"], id: \.self) { t in
                    Button { subtab = t } label: {
                        Text(["Independent":"独立选牌统计","Stats":"Firestone","Discover":"使用次数","Legendaries":"传说卡牌"][t] ?? t).font(FSFont.ui(14, weight: subtab == t ? .semibold : .regular))
                            .foregroundStyle(subtab == t ? FS.accent : FS.textDim)
                            .padding(.vertical, 3)
                            .overlay(alignment: .bottom) { Rectangle().fill(FS.accent).frame(height: subtab == t ? 1 : 0) }
                    }.buttonStyle(.plain)
                }
                Spacer()
                if subtab == "Stats" && FirestoneAccess.arena.enabled {
                    Text(backend.sourceSummary)
                        .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
                        .help("选牌统计 \(backend.updated) · 对局统计 \(backend.cardUpdated.isEmpty ? "暂无" : backend.cardUpdated)")
                    Button { Task { await backend.loadFirestoneStatsIfNeeded(force:true) } } label: {
                        Image(systemName:"arrow.clockwise")
                    }.buttonStyle(.plain).disabled(backend.pending).help("刷新当前模式、职业与周期的公开统计")
                }
            }

            if subtab == "Independent" { SharedCardTable(arena:true) }
            else if subtab == "Legendaries" && !FirestoneAccess.legendaryBuckets.enabled { Text("原版传说卡组包未申请授权，保持关闭。").foregroundStyle(FS.textDim).padding() }
            else if !FirestoneAccess.arena.enabled { Text(FirestoneAccess.pending+" · 可切换至独立选牌统计").foregroundStyle(FS.textDim).padding() }
            else if backend.isLoading || (subtab == "Stats" && backend.pending) { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if subtab == "Stats" { cardTable }
            else if subtab == "Legendaries" { legendariesView }
            else if subtab == "Discover" { arenaDiscoverList }
            else { Text("Nothing here yet").font(FSFont.ui(14)).foregroundStyle(FS.textDim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .overlay(alignment: .topLeading) {
            GeometryReader { root in
                if subtab != "Discover", let id = legendDetailID, !legendDetailAnchor.isEmpty {
                    let rootGlobal = root.frame(in: .global)
                    let h: CGFloat = 388
                    let y = min(max(legendDetailAnchor.midY - rootGlobal.minY, h / 2 + 2), max(h / 2 + 2, root.size.height - h / 2 - 2))
                    HearthstoneCardRender(cardID: id, size: "512x")
                        .frame(width: 256)
                        .shadow(color: .black.opacity(0.62), radius: 6, x: 0, y: 2)
                        .position(x: legendDetailAnchor.maxX - rootGlobal.minX + 268 <= root.size.width
                            ? legendDetailAnchor.maxX - rootGlobal.minX + 140
                            : max(128,legendDetailAnchor.minX - rootGlobal.minX - 140), y: y)
                }
            }.allowsHitTesting(false)
        }
        .onPreferenceChange(LegendDetailAnchorKey.self) { legendDetailAnchor = $0 }
        .onChange(of:hub.source(.arena)) { _ in subtab = hub.independentFor(.arena) ? "Independent" : "Stats" }
        .onChange(of:backend.query) { _ in legendDetailID = nil; legendActiveKey = nil }
        .task { await library.loadIfNeeded() }
        .task(id: "\(hub.source(.arena).rawValue)|\(library.cards.count)|\(subtab)|\(backend.arenaType)|\(backend.patchFilter)|\(backend.classFilter)") {
            legendActiveKey = nil
            legendDetailID = nil
            discoverPinnedCard = nil
            discoverHoveredCard = nil
            guard !library.cards.isEmpty else { return }
            backend.attachCards(library.cards)
            guard FirestoneAccess.arena.enabled else { return }
            if subtab == "Stats" || subtab == "Discover" {
                await backend.loadFirestoneStatsIfNeeded()
                return
            }
            guard subtab == "Legendaries" else { return }
            await legends.load(cards: library.cards, arenaType: backend.arenaType, patch: backend.patchFilter, classFilter: backend.classFilter)
        }
    }

    private var filters:some View {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.arenaType, options: backend.arenaOptions, width: 130)
                FSFilterMenu(selection: $backend.patchFilter, options: backend.patchOptions, width: 120)
                FSFilterMenu(selection: $backend.classFilter, options: backend.classOptions, width: 120)
                if subtab == "Stats" {
                FSFilterMenu(selection: $backend.cardClassFilter, options: backend.cardClassOptions, width: 130)
                FSFilterMenu(selection: $backend.cardTypeFilter, options: backend.cardTypeOptions, width: 120)
                }
            }
    }
    private var actions:some View {
            HStack(spacing:8) {
                if subtab == "Stats" {
                Toggle("高级统计", isOn: $backend.advancedStats).toggleStyle(FirestoneSwitch(tint:BGInk.light)).font(FSFont.ui(12)).foregroundStyle(FS.text)
                Toggle("使用职业图标", isOn: $backend.useClassIcons).toggleStyle(FirestoneSwitch(tint:BGInk.light)).font(FSFont.ui(12)).foregroundStyle(FS.text)
                }
                if subtab != "Discover" {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("搜索卡牌…", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }
                .padding(.horizontal, 10).frame(width: 190, height: 30)
                .background(Color.white.opacity(0.08))
                .overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                } else {
                    Text(backend.pending ? "读取竞技场数据…" : backend.played.isEmpty ? "暂无竞技场使用次数" : "Firestone · "+backend.cardUpdated).foregroundStyle(FS.textDim)
                }
            }
    }

    private var cardTable: some View {
        GeometryReader { geo in
            ScrollView(.horizontal) {
                tableContent.frame(width:max(geo.size.width,backend.advancedStats ? 1030 : 690),height:geo.size.height)
            }
        }
    }
    private var tableContent: some View {
        let rows = backend.filteredRows
        return ScrollView {
            LazyVStack(spacing: 2) {
                HStack(spacing: 0) {
                    sortHeader("卡牌", .name, 300, .leading)
                    Spacer(minLength:8)
                    sortHeader("套牌胜率", .deckWR, 80, .trailing)
                    sortHeader("抽到胜率", .drawnWR, 80, .trailing)
                    if backend.advancedStats { sortHeader("6 胜以上选取率", .pickRate6Plus, 110, .trailing).help("仅显示六胜档的选取次数占提供次数的比例，缺失时显示横线") }
                    if backend.advancedStats { sortHeader("起手胜率", .mulliganWR, 95, .trailing) }
                    if backend.advancedStats { sortHeader("保留率", .keptPct, 70, .trailing) }
                    sortHeader("携带场次", .totalGames, 85, .trailing).help("套牌胜率的对局样本数")
                    if backend.advancedStats { sortHeader("提供次数", .totalOffered, 95, .trailing) }
                    sortHeader("选取率", .pickRate, 80, .trailing)
                }
                .padding(.horizontal, 14).frame(height: 34)

                ForEach(rows) { row in
                    HStack(spacing: 0) {
                        HStack(spacing:6) {
                            if backend.useClassIcons {
                                if let icon = ClassCrestStore.image(row.cardClass) {
                                    Image(nsImage:icon).resizable().scaledToFit().frame(width:24,height:24).help(arenaClassZh(row.cardClass))
                                } else {
                                    Text(row.cardClass.uppercased() == "NEUTRAL" ? "中立" : "–").frame(width:24).font(FSFont.ui(10))
                                }
                            }
                            FirestoneDeckCardRow(artID: row.id, cost: row.cost, name: row.name, count: 1,
                            isLegendary: row.rarity?.lowercased() == "legendary", rarity: row.rarity,
                            height: 30, compactArena: true)
                        }.frame(width:300,alignment:.leading)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            if inside { legendDetailID = row.id }
                            else if legendDetailID == row.id { legendDetailID = nil }
                        }
                        .overlay { legendDetailInline(active:legendDetailID == row.id,id:row.id) }
                        Spacer(minLength:8)
                        pctCell(row.deckWR, 80)
                        pctCell(row.totalDrawn > 0 ? row.drawnWR : nil, 80)
                        if backend.advancedStats { pctCell(row.pickRate6Plus, 110) }
                        if backend.advancedStats { pctCell(row.mulliganWR, 95) }
                        if backend.advancedStats { pctCell(row.keptPct, 70) }
                        Text(row.totalGames?.formatted() ?? "–").frame(width: 85, alignment: .trailing)
                        if backend.advancedStats { Text(row.totalOffered.formatted()).frame(width: 95, alignment: .trailing) }
                        pctCell(row.pickRate, 80)
                    }
                    .font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.textBright)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(FS.surface.opacity(0.30))
                }
                if rows.isEmpty { Text("没有符合筛选条件的卡牌").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    @ViewBuilder private func pctCell(_ v: Double?, _ width: CGFloat) -> some View {
        Text(v == nil ? "–" : String(format: "%.1f%%", v!))
            .frame(width: width, alignment: .trailing)
    }

    private func sortHeader(_ title: String, _ column: ArenaCardSort, _ width: CGFloat, _ alignment: Alignment) -> some View {
        FSSortHeader(title: title, ascending: backend.sort == column ? backend.sortAscending : nil, fontSize: 12) { backend.sortBy(column) }
            .frame(width: width, alignment: alignment)
    }

    private var legendariesView: some View {
        let byID = Dictionary(uniqueKeysWithValues: library.cards.map { ($0.id, $0) })
        let shown = legends.rows.filter { (!hideLowData || $0.offered >= 1000) && (backend.query.isEmpty || $0.name.localizedCaseInsensitiveContains(backend.query) || $0.id.localizedCaseInsensitiveContains(backend.query)) }.sorted { a, b in
            switch legendSort {
            case "Pick rate": return (a.pickRate ?? -1) > (b.pickRate ?? -1)
            case "Average wins": return (a.avgWins ?? -1) > (b.avgWins ?? -1)
            default: return a.offered > b.offered
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("隐藏小样本", isOn: $hideLowData).toggleStyle(FirestoneSwitch(tint:BGInk.light)).font(FSFont.ui(12)).foregroundStyle(FS.text)
                Spacer()
                Text("排序").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                FSFilterMenu(selection: $legendSort, options: ["Offered", "Pick rate", "Average wins"], width: 130)
                Spacer()
                Text("\(legends.dataPoints.formatted()) 次选取 · \(legends.legendaryCount.formatted()) 张传说卡牌")
                    .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
            }
            if legends.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if shown.isEmpty { Text(legends.error ?? "没有符合筛选条件的传说卡牌").foregroundStyle(FS.textDim).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        ForEach(shown) { row in
                            legendCard(row, byID: byID)
                                .zIndex({ let cid = row.id.components(separatedBy: "|").first ?? row.id; return (legendActiveKey == cid || legendActiveKey?.hasPrefix(row.id + "#") == true) ? 10 : 0 }())
                        }
                    }.padding(.horizontal, 24).padding(.bottom, 20)
                }
            }
        }
    }

    private func legendCard(_ row: ArenaLegendaryRow, byID: [String: RefCard]) -> some View {
        let cardID = row.id.components(separatedBy: "|").first ?? row.id
        let typeCN: String
        switch row.cardType.lowercased() {
        case "minion": typeCN = "随从"
        case "spell": typeCN = "法术"
        case "weapon": typeCN = "武器"
        case "location": typeCN = "地标"
        default: typeCN = row.cardType
        }
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 12) {
                ZStack(alignment: .topLeading) {
                    BGRoundArt(size: 74) { ArenaLegendaryCircle(cardID: cardID, size: 74) }
                        .overlay(Circle().stroke(FS.accent.opacity(0.85), lineWidth: 1.5))
                    Text("\(row.cost)").font(FSFont.ui(15, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(LinearGradient(colors: [Color(hex: 0x55a6ff), Color(hex: 0x2b62d9)], startPoint: .top, endPoint: .bottom), in: Circle())
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name).font(FSFont.ui(20, weight: .semibold)).foregroundStyle(FS.accent).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 5) {
                        if let crest = ClassCrestStore.image(row.playerClass.lowercased()) {
                            Image(nsImage: crest).resizable().scaledToFit().frame(width: 14, height: 14)
                        }
                        Text(typeCN).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                    }
                }
            }
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { legendActiveKey = cardID; legendDetailID = cardID }
                else if legendActiveKey == cardID { legendActiveKey = nil; legendDetailID = nil }
            }
            .onTapGesture { legendActiveKey = cardID; legendDetailID = cardID }
            .overlay(alignment: .leading) { legendDetailInline(active: legendActiveKey == cardID, id: cardID) }
            Rectangle().fill(FS.line.opacity(0.6)).frame(height: 1)
            Text("包含").font(FSFont.ui(11, weight: .medium)).foregroundStyle(FS.textDim)
            VStack(spacing: 2) {
                ForEach(Array(row.packageCardIds.enumerated()), id: \.offset) { idx, id in
                    legendPackageRow(id: id, card: byID[id], key: "\(row.id)#\(idx)")
                }
            }.padding(.horizontal, -14)
            HStack(spacing: 0) {
                legendMetric("出现次数", row.offered.formatted(), nil)
                legendMetric("选取率", row.pickRate.map { String(format:"%.1f%%",$0) } ?? "–", row.pickRate.map { ArenaMetricColor.rate($0) })
                legendMetric("6+胜选取率", row.pickRate6.map { String(format:"%.1f%%",$0) } ?? "–", row.pickRate6.map { ArenaMetricColor.rate($0) })
                legendMetric("平均胜场", row.avgWins.map { String(format:"%.2f",$0) } ?? "–", nil)
            }.padding(.top, 3)
        }
        .padding(14)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(FS.surface.opacity(0.30))
                RoundedRectangle(cornerRadius: 4).stroke(FS.line.opacity(0.4), lineWidth: 1)
            }
        )
    }

    private func legendPackageRow(id: String, card: RefCard?, key: String) -> some View {
        let active = legendActiveKey == key
        let oc = legends.officialCards[id]
        let cname = OfficialCardCatalog.shared.name(id) ?? oc?.name ?? card?.name ?? id
        let ccost = oc?.cost ?? card?.cost ?? 0
        let crarity = oc?.rarity ?? card?.rarity
        return ZStack(alignment: .leading) {
            DeckbuilderTileBanner(cardID: id)
                .frame(maxWidth: .infinity).frame(height: 26).clipped()
            LinearGradient(colors: [Color.black.opacity(0.65), Color.black.opacity(0.15)], startPoint: .leading, endPoint: .trailing)
            HStack(spacing: 6) {
                Text("\(ccost)").font(FSFont.ui(12, weight: .bold)).monospacedDigit().foregroundStyle(firestoneManaCostForeground(crarity))
                    .frame(width: 24, height: 24).background(firestoneManaCostBackground(crarity), in: RoundedRectangle(cornerRadius: 2))
                Text(cname).font(FSFont.ui(12)).foregroundStyle(FS.textBright).lineLimit(1)
                    .shadow(color: .black.opacity(0.85), radius: 0.4)
            }.padding(.leading, 4)
        }
        .frame(height: 26)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(active ? Color.white.opacity(0.8) : Color.clear, lineWidth: 1))
        .shadow(color: active ? Color.white.opacity(0.35) : .clear, radius: active ? 5 : 0)
        .scaleEffect(active ? 1.08 : 1)
        .offset(x: active ? -4 : 0)
        .zIndex(active ? 2 : 0)
        .contentShape(Rectangle())
        .overlay(alignment: .leading) { legendDetailInline(active: active, id: id) }
        .onHover { inside in
            if inside { legendActiveKey = key; legendDetailID = id }
            else if legendActiveKey == key { legendActiveKey = nil; legendDetailID = nil }
        }
        .onTapGesture { legendActiveKey = key; legendDetailID = id }
        .animation(.easeOut(duration: 0.1), value: active)
    }

    @ViewBuilder private func legendDetailInline(active: Bool, id: String) -> some View {
        if active {
            GeometryReader { g in
                Color.clear.preference(key: LegendDetailAnchorKey.self, value: g.frame(in: .global))
            }.allowsHitTesting(false)
        }
    }

    private func legendMetric(_ title: String, _ value: String, _ color: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(FSFont.ui(10)).foregroundStyle(FS.textDim)
            Text(value).font(FSFont.ui(12, weight: .semibold)).monospacedDigit().foregroundStyle(color ?? FS.textBright)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private let arenaDiscoverClassChips = ["所有职业", "Deathknight", "Demonhunter", "Druid", "Hunter", "Mage", "Neutral", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]

    private var arenaDiscoverCards: [RefCard] {
        var list = library.cards.filter { backend.played.isEmpty ? $0.isArena : backend.played[$0.id] != nil }
        if discoverClassFilter != "所有职业" {
            let raw = discoverClassFilter == "Deathknight" ? "DEATHKNIGHT" : (discoverClassFilter == "Demonhunter" ? "DEMONHUNTER" : discoverClassFilter.uppercased())
            list = list.filter { ($0.classes ?? []).contains(raw) }
        }
        let q = discoverQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { list = list.filter { ($0.name + " " + ($0.nameEN ?? "") + " " + ($0.text ?? "")).localizedCaseInsensitiveContains(q) } }
        switch discoverSortField {
        case "卡牌": list.sort { discoverSortAscending ? $0.name < $1.name : $0.name > $1.name }
        default: list.sort { a, b in
            let av = backend.played[a.id] ?? -1, bv = backend.played[b.id] ?? -1
            if (av < 0) != (bv < 0) { return av >= 0 }
            if av == bv { return discoverSortAscending ? a.name < b.name : a.name > b.name }
            return discoverSortAscending ? av < bv : av > bv
        } }
        return list
    }

    private var arenaDiscoverList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(FS.accent)
                TextField("搜索卡牌", text: $discoverQuery).textFieldStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            }
            .padding(.horizontal, 10).frame(height: 36)
            .background(Color.white.opacity(0.05)).overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.7), lineWidth: 1))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(arenaDiscoverClassChips, id: \.self) { chip in
                    Button { discoverClassFilter = chip } label: {
                        HStack(spacing: 5) {
                            if let icon = ClassCrestStore.image(chip) {
                                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                                    .frame(width: 16, height: 16).clipShape(Circle())
                            }
                            Text(chip == "所有职业" ? chip : chip == "Neutral" ? "中立" : arenaClassZh(chip)).font(FSFont.ui(12, weight: discoverClassFilter == chip ? .semibold : .regular))
                                .foregroundStyle(discoverClassFilter == chip ? FS.textBright : FS.text)
                        }
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(discoverClassFilter == chip ? FS.surfaceRaised : FS.surface.opacity(0.35), in: Capsule())
                        .overlay(Capsule().stroke(discoverClassFilter == chip ? FS.accent : FS.line.opacity(0.5), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }

            ZStack {
                HStack { Spacer()
                    Button { if discoverSortField == "卡牌" { discoverSortAscending.toggle() } else { discoverSortField = "卡牌"; discoverSortAscending = true } } label: {
                        HStack(spacing: 4) { Text("卡牌"); Text(discoverSortField == "卡牌" ? (discoverSortAscending ? "▴" : "▾") : "↕").font(.system(size: 10)) }
                    }.buttonStyle(.plain)
                    Spacer()
                }
                HStack { Spacer()
                    Button { if discoverSortField == "使用次数" { discoverSortAscending.toggle() } else { discoverSortField = "使用次数"; discoverSortAscending = false } } label: {
                        HStack(spacing: 4) { Text("使用次数"); Text(discoverSortField == "使用次数" ? (discoverSortAscending ? "▴" : "▾") : "↕").font(.system(size: 10)) }
                    }.buttonStyle(.plain)
                }
            }.font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textDim).padding(.horizontal, 4)

            FSPageScroll {
                LazyVStack(spacing: 0) {
                    ForEach(arenaDiscoverCards) { card in
                        Button { if discoverPinnedCard?.id == card.id { discoverPinnedCard = nil } else { discoverPinnedCard = card } } label: {
                            arenaDiscoverRow(card)
                        }.buttonStyle(.plain)
                        .zIndex((discoverPinnedCard ?? discoverHoveredCard)?.id == card.id ? 100 : 0)
                    }
                    if arenaDiscoverCards.isEmpty { Text("没有符合条件的卡牌。").foregroundStyle(FS.textDim).padding(.top, 40) }
                }
            }
            .background(Color.black.opacity(0.0001).contentShape(Rectangle()).onTapGesture { discoverPinnedCard = nil; discoverHoveredCard = nil })
        }
        .coordinateSpace(name: "arenaDiscoverRoot")
        .onPreferenceChange(ArenaDiscoverRowFramesKey.self) { discoverRowRects = $0 }
        .overlay(alignment: .topLeading) {
            GeometryReader { geo in
                if let active = discoverPinnedCard ?? discoverHoveredCard, let rect = discoverRowRects[active.id] {
                    let detailH: CGFloat = 400
                    let mid = min(max(rect.midY, detailH / 2 + 2), max(detailH / 2 + 2, geo.size.height - detailH / 2 - 2))
                    TrackerCardDetailOverlay(name: active.name, cardID: active.id, tokenIDs: [])
                        .fixedSize()
                        .position(x: 8 + 210 + 24 + 132, y: mid)
                        .allowsHitTesting(false)
                }
            }.allowsHitTesting(false)
        }
    }

    private func arenaDiscoverRow(_ card: RefCard) -> some View {
        let active = (discoverPinnedCard ?? discoverHoveredCard)?.id == card.id
        return HStack(spacing: 0) {
            FirestoneDeckCardRow(artID: card.id, cost: card.cost ?? 0, name: card.name, count: 1,
                                 isLegendary: (card.rarity ?? "").lowercased() == "legendary",
                                 rarity: card.rarity, height: 30,
                                 onHoverChange: { inside in
                                     if inside { discoverHoveredCard = card }
                                     else if discoverHoveredCard?.id == card.id { discoverHoveredCard = nil }
                                 }, forceHover: active)
                .frame(width: 210)
            Spacer(minLength: 6)
            Text(backend.played[card.id]?.formatted() ?? "—")
                .font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.text)
                .frame(width: 80, alignment: .trailing).padding(.trailing, 12)
        }
        .padding(.leading, 8)
        .padding(.vertical, 4)
        .frame(height: 38)
        .contentShape(Rectangle())
        .background(GeometryReader { proxy in
            Color.clear.preference(key: ArenaDiscoverRowFramesKey.self,
                                   value: [card.id: proxy.frame(in: .named("arenaDiscoverRoot"))])
        })
    }


}


private struct ArenaLegendaryCircle: View {
    let cardID: String
    let size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: size, height: size)
        .task(id: cardID) {
            if let hit = await ConstructedCardArtCache.shared.load(cardID) { image = hit; return }
            if let url = URL(string: "https://art.hearthstonejson.com/v1/256x/\(cardID).webp"),
               let (d, resp) = try? await URLSession.shared.data(from: url),
               let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let im = NSImage(data: d) { image = im }
        }
    }
}

private struct LegendDetailAnchorKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let v = nextValue()
        if v != .zero { value = v }
    }
}

private struct ArenaDiscoverRowFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}
