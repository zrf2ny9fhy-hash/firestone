import SwiftUI

struct ArenaCardStatsView: View {
    @EnvironmentObject private var backend: ArenaCardStatsBackend
    @EnvironmentObject private var library: ReferenceLibraryBackend
    @State private var subtab = "Stats"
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
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.arenaType, options: backend.arenaOptions, width: 130)
                FSFilterMenu(selection: $backend.patchFilter, options: backend.patchOptions, width: 120)
                FSFilterMenu(selection: $backend.classFilter, options: backend.classOptions, width: 120)
                if subtab == "Stats" {
                FSFilterMenu(selection: $backend.cardClassFilter, options: backend.cardClassOptions, width: 130)
                FSFilterMenu(selection: $backend.cardTypeFilter, options: backend.cardTypeOptions, width: 120)
                Toggle("Advanced stats", isOn: $backend.advancedStats).toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(12)).foregroundStyle(FS.text)
                Toggle("Use class icons", isOn: $backend.useClassIcons).toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(12)).foregroundStyle(FS.text)
                }
                Spacer(minLength: 4)
                if subtab != "Discover" {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("Search card...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }
                .padding(.horizontal, 10).frame(width: 190, height: 30)
                .background(Color.white.opacity(0.08))
                .overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                } else {
                    Text(backend.pending ? "读取竞技场数据…" : backend.played.isEmpty ? "暂无竞技场使用次数" : "Firestone · "+backend.updated).foregroundStyle(FS.textDim)
                }
            }.zIndex(100)

            HStack(spacing: 22) {
                ForEach(["Stats", "Discover", "Legendaries"], id: \.self) { t in
                    Button { subtab = t } label: {
                        Text(t).font(FSFont.ui(14, weight: subtab == t ? .semibold : .regular))
                            .foregroundStyle(subtab == t ? FS.accent : FS.textDim)
                            .padding(.vertical, 3)
                            .overlay(alignment: .bottom) { Rectangle().fill(FS.accent).frame(height: subtab == t ? 1 : 0) }
                    }.buttonStyle(.plain)
                }
                Spacer()
                if subtab == "Stats" {
                    Text(backend.pending ? "读取公开数据…" : (backend.firestoneRows == nil ? "公开数据暂不可用 · 本机" : "Firestone · "+backend.updated) + " · 对局 \(backend.totalGames.formatted()) · 选牌 \(backend.totalCardsDrafted.formatted())")
                        .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
                }
            }

            if backend.isLoading || (subtab == "Stats" && backend.pending) { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if subtab == "Stats" { cardTable }
            else if subtab == "Legendaries" { legendariesView }
            else if subtab == "Discover" { arenaDiscoverList }
            else { Text("Nothing here yet").font(FSFont.ui(14)).foregroundStyle(FS.textDim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .overlay(alignment: .topLeading) {
            GeometryReader { root in
                if subtab == "Legendaries", let id = legendDetailID {
                    let rootGlobal = root.frame(in: .global)
                    let h: CGFloat = 388
                    let y = min(max(legendDetailAnchor.midY - rootGlobal.minY, h / 2 + 2), max(h / 2 + 2, root.size.height - h / 2 - 2))
                    HearthstoneCardRender(cardID: id, size: "512x")
                        .frame(width: 256)
                        .shadow(color: .black.opacity(0.62), radius: 6, x: 0, y: 2)
                        .position(x: legendDetailAnchor.maxX - rootGlobal.minX + 12 + 128, y: y)
                }
            }.allowsHitTesting(false)
        }
        .task { await library.loadIfNeeded() }
        .task(id: "\(library.cards.count)|\(subtab)|\(backend.arenaType)|\(backend.patchFilter)|\(backend.classFilter)") {
            guard !library.cards.isEmpty else { return }
            backend.attachCards(library.cards)
            if subtab == "Stats" || subtab == "Discover" {
                await backend.loadFirestoneStatsIfNeeded()
                return
            }
            guard subtab == "Legendaries" else { return }
            await legends.load(cards: library.cards, arenaType: backend.arenaType, patch: backend.patchFilter, classFilter: backend.classFilter)
        }
    }

    private var cardTable: some View {
        FSPageScroll {
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    sortHeader("Name", .name, 300, .leading)
                    sortHeader("Deck WR", .deckWR, 80, .trailing)
                    sortHeader("Drawn WR", .drawnWR, 80, .trailing)
                    sortHeader("Pick rate 6+ wins", .pickRate6Plus, 110, .trailing)
                    sortHeader("Mulligan WR", .mulliganWR, 95, .trailing)
                    sortHeader("Kept%", .keptPct, 70, .trailing)
                    sortHeader("Total games", .totalGames, 85, .trailing)
                    sortHeader("Total offered", .totalOffered, 95, .trailing)
                    sortHeader("Pick rate", .pickRate, 80, .trailing)
                }
                .padding(.horizontal, 14).frame(height: 34)

                ForEach(backend.filteredRows) { row in
                    HStack(spacing: 0) {
                        FirestoneDeckCardRow(artID: row.id, cost: row.cost, name: row.name, count: 1,
                            isLegendary: row.rarity?.lowercased() == "legendary", rarity: row.rarity,
                            height: 30, compactArena: true)
                            .frame(width: 300, alignment: .leading)
                        pctCell(row.deckWR, 80)
                        pctCell(row.totalDrawn > 0 ? row.drawnWR : nil, 80)
                        pctCell(row.pickRate6Plus, 110)
                        pctCell(row.mulliganWR, 95)
                        pctCell(row.keptPct, 70)
                        Text(row.totalGames.formatted()).frame(width: 85, alignment: .trailing)
                        Text(row.totalOffered.formatted()).frame(width: 95, alignment: .trailing)
                        pctCell(row.pickRate, 80)
                    }
                    .font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.textBright)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(FS.surface.opacity(0.30))
                }
                if backend.filteredRows.isEmpty { Text("No cards match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    @ViewBuilder private func pctCell(_ v: Double?, _ width: CGFloat) -> some View {
        Text(v == nil ? "–" : String(format: "%.1f%%", v!))
            .frame(width: width, alignment: .trailing)
    }

    private func sortHeader(_ title: String, _ column: ArenaCardSort, _ width: CGFloat, _ alignment: Alignment) -> some View {
        FSSortHeader(title: title, ascending: backend.sort == column ? backend.sortAscending : false, fontSize: 12) { backend.sortBy(column) }
            .frame(width: width, alignment: alignment)
    }

    private var legendariesView: some View {
        let byID = Dictionary(uniqueKeysWithValues: library.cards.map { ($0.id, $0) })
        let shown = legends.rows.filter { (!hideLowData || $0.offered >= 1000) && (backend.query.isEmpty || $0.name.localizedCaseInsensitiveContains(backend.query) || $0.id.localizedCaseInsensitiveContains(backend.query)) }.sorted { a, b in
            switch legendSort {
            case "Pick rate": return a.pickRate > b.pickRate
            case "Average wins": return a.avgWins > b.avgWins
            default: return a.offered > b.offered
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle("Hide low data", isOn: $hideLowData).toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(12)).foregroundStyle(FS.text)
                Spacer()
                Text("Sort:").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                FSFilterMenu(selection: $legendSort, options: ["Offered", "Pick rate", "Average wins"], width: 130)
                Spacer()
                Text("\(legends.dataPoints.formatted()) legendary picks · \(legends.legendaryCount.formatted()) legendaries")
                    .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
            }
            if legends.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if legends.rows.isEmpty { Text(legends.error ?? "Nothing here yet").foregroundStyle(FS.textDim).frame(maxWidth: .infinity, maxHeight: .infinity) }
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
        .onPreferenceChange(LegendDetailAnchorKey.self) { legendDetailAnchor = $0 }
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
                legendMetric("选取率", String(format: "%.1f%%", row.pickRate), ArenaMetricColor.rate(row.pickRate))
                legendMetric("6+胜选取率", String(format: "%.1f%%", row.pickRate6), ArenaMetricColor.rate(row.pickRate6))
                legendMetric("平均胜场", String(format: "%.2f/12", row.avgWins), nil)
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
                            Text(chip).font(FSFont.ui(12, weight: discoverClassFilter == chip ? .semibold : .regular))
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
