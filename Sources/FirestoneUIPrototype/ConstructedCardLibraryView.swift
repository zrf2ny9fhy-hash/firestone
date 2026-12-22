import SwiftUI

private func cleanCardText(_ raw: String?) -> String {
    (raw ?? "").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
}

/// Local constructed-card usage counter. Counts every "Play" event by the local player
/// once per game, persists to JSON, and exposes an explicit recording API so any
/// future tracker path can just call `recordUsage(cardID:count:)`.
@MainActor
final class CardUsageBackend: ObservableObject {
    static let shared = CardUsageBackend()
    @Published private(set) var counts: [String: Int] = [:]
    private var processedGames: Set<String> = []
    private var loaded = false

    private var fileURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("constructed_card_usage.json") }
    struct FileData: Codable { var counts: [String: Int] = [:]; var processedGames: [String] = [] }

    init() {}

    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: fileURL),
           let f = try? JSONDecoder().decode(FileData.self, from: data) {
            counts = f.counts; processedGames = Set(f.processedGames)
        }
        ingestAllLocal()
    }

    /// Public recording API: one call = one use of that card. Persists immediately.
    func recordUsage(cardID: String, count: Int = 1) {
        guard count != 0 else { return }
        counts[cardID, default: 0] = max(0, (counts[cardID] ?? 0) + count)
        save()
    }

    func usage(for cardID: String) -> Int { counts[cardID] ?? 0 }

    /// Automatically collect local usage from TrackerStatDatabase history (Play, player == me),
    /// only new games are counted (deduped by game id).
    func ingestAllLocal() {
        var changed = false
        for game in LocalHistory.shared.games where !processedGames.contains(game.id) {
            processedGames.insert(game.id)
            for e in game.events where e.action == "Play" && e.player == game.me {
                counts[e.card, default: 0] += 1
            }
            changed = true
        }
        if changed { save() }
    }

    func save() {
        let f = FileData(counts: counts, processedGames: Array(processedGames))
        try? FileManager.default.createDirectory(at: ReferenceLibraryCache.directoryURL, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(f) { try? data.write(to: fileURL, options: .atomic) }
    }
}

struct ConstructedCardLibraryView: View {
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    @EnvironmentObject private var usage: CardUsageBackend
    @State private var subTab = CommandLine.arguments.contains("--card-discover") ? "发现" : "拼装"
    @State private var classFilter = "所有职业"
    @State private var query = ""
    @State private var sortField = "使用次数"
    @State private var sortAscending = false
    @State private var selectedCard: RefCard?
    @State private var hoveredCard: RefCard?
    @State private var pinnedCard: RefCard?
    @State private var discoverRowRects: [String: CGRect] = [:]

    private let classChips = ["所有职业", "Deathknight", "Demonhunter", "Druid", "Hunter", "Mage", "Neutral", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]

    private var constructedCards: [RefCard] {
        refLib.cards.filter { $0.isStandard || $0.isWild }
    }

    private var filteredCards: [RefCard] {
        var list = constructedCards
        if classFilter != "所有职业" {
            let raw = classFilter == "Deathknight" ? "DEATHKNIGHT" : (classFilter == "Demonhunter" ? "DEMONHUNTER" : classFilter.uppercased())
            list = list.filter { ($0.classes ?? []).contains(raw) }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            list = list.filter { ($0.name + " " + ($0.nameEN ?? "") + " " + ($0.text ?? "")).localizedCaseInsensitiveContains(q) }
        }
        switch sortField {
        case "卡牌": list.sort { sortAscending ? $0.name < $1.name : $0.name > $1.name }
        default: list.sort { a, b in
            let av = usage.usage(for: a.id), bv = usage.usage(for: b.id)
            if av == bv { return sortAscending ? a.name < b.name : a.name > b.name }
            return sortAscending ? av < bv : av > bv
        } }
        return list
    }

    private var assembleCards: [RefCard] {
        constructedCards.filter { ($0.text ?? "").contains("拼装") }.sorted { ($0.cost ?? 0) < ($1.cost ?? 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            subTabs
            if subTab == "拼装" { assembleGrid } else { discoverList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { if CommandLine.arguments.contains("--card-discover") { subTab = "发现" }; await refLib.loadIfNeeded(); usage.loadIfNeeded() }
        .sheet(item: $selectedCard) { card in
            ConstructedCardDetail(card: card)
                .environmentObject(usage)
                .frame(minWidth: 420, minHeight: 360)
        }
    }

    private var subTabs: some View {
        HStack(spacing: 22) {
            subTabButton("拼装", icon: "square.grid.3x3.fill")
            subTabButton("发现", icon: "magnifyingglass")
            Spacer()
        }
        .padding(.top, 4)
    }

    private func subTabButton(_ label: String, icon: String) -> some View {
        Button { subTab = label } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12))
                Text(label).font(FSFont.ui(15, weight: subTab == label ? .semibold : .regular))
            }
            .foregroundStyle(subTab == label ? FS.accent : FS.tabInactive)
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) { Rectangle().fill(subTab == label ? FS.accent : Color.clear).frame(height: 2) }
        }.buttonStyle(.plain)
    }

    // MARK: 拼装 (latest keyword cards)

    private var assembleGrid: some View {
        FSPageScroll {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(assembleCards) { card in
                    Button { selectedCard = card } label: { assembleCard(card) }.buttonStyle(.plain)
                }
            }
            if assembleCards.isEmpty { Text("暂无拼装卡牌").foregroundStyle(FS.textDim).padding(.top, 40) }
        }
    }

    private func assembleCard(_ card: RefCard) -> some View {
        AsyncImage(url: URL(string: "https://art.hearthstonejson.com/v1/render/latest/zhCN/256x/\(card.id).png")) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
            case .failure:
                VStack(spacing: 8) {
                    Text(card.name).font(FSFont.ui(17, weight: .bold)).foregroundStyle(FS.textBright)
                    Text("卡图加载失败").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                VStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(card.name).font(FSFont.ui(15, weight: .semibold)).foregroundStyle(FS.textBright)
                    Text(cleanCardText(card.text)).font(FSFont.ui(11)).foregroundStyle(FS.textDim).lineLimit(3)
                }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(256.0 / 388.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .padding(7)
        .background(FS.surface.opacity(0.36), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(FS.line.opacity(0.55), lineWidth: 1))
    }

    // MARK: 发现 (all constructed cards + usage)

    private var discoverList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(FS.accent)
                TextField("搜索卡牌", text: $query).textFieldStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            }
            .padding(.horizontal, 10).frame(height: 36)
            .background(Color.white.opacity(0.05)).overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.7), lineWidth: 1))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(classChips, id: \.self) { chip in
                    Button { classFilter = chip } label: {
                        HStack(spacing: 5) {
                            if let icon = ClassCrestStore.image(chip) {
                                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                                    .frame(width: 16, height: 16).clipShape(Circle())
                            }
                            Text(chip).font(FSFont.ui(12, weight: classFilter == chip ? .semibold : .regular))
                                .foregroundStyle(classFilter == chip ? FS.textBright : FS.text)
                        }
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(classFilter == chip ? FS.surfaceRaised : FS.surface.opacity(0.35), in: Capsule())
                        .overlay(Capsule().stroke(classFilter == chip ? FS.accent : FS.line.opacity(0.5), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }

            ZStack {
                HStack {
                    Spacer()
                    Button { if sortField == "卡牌" { sortAscending.toggle() } else { sortField = "卡牌"; sortAscending = true } } label: {
                        HStack(spacing: 4) { Text("卡牌"); Text(sortField == "卡牌" ? (sortAscending ? "▴" : "▾") : "↕").font(.system(size: 10)) }
                    }.buttonStyle(.plain)
                    Spacer()
                }
                HStack {
                    Spacer()
                    Button { if sortField == "使用次数" { sortAscending.toggle() } else { sortField = "使用次数"; sortAscending = false } } label: {
                        HStack(spacing: 4) { Text("使用次数"); Text(sortField == "使用次数" ? (sortAscending ? "▴" : "▾") : "↕").font(.system(size: 10)) }
                    }.buttonStyle(.plain)
                }
            }.font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textDim).padding(.horizontal, 4)

            FSPageScroll {
                LazyVStack(spacing: 0) {
                    ForEach(filteredCards) { card in
                        Button {
                            if pinnedCard?.id == card.id { pinnedCard = nil } else { pinnedCard = card }
                        } label: { discoverRow(card) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("记录使用一次（+1）") { usage.recordUsage(cardID: card.id) }
                        }
                        .zIndex((pinnedCard ?? hoveredCard)?.id == card.id ? 100 : 0)
                    }
                    if filteredCards.isEmpty { Text("没有符合条件的卡牌。").foregroundStyle(FS.textDim).padding(.top, 40) }
                }
            }
            .background(Color.black.opacity(0.0001).contentShape(Rectangle()).onTapGesture { pinnedCard = nil; hoveredCard = nil })
        }
        .coordinateSpace(name: "discoverRoot")
        .onPreferenceChange(DiscoverRowFramesKey.self) { discoverRowRects = $0 }
        .overlay(alignment: .topLeading) {
            GeometryReader { geo in
                if let active = pinnedCard ?? hoveredCard, let rect = discoverRowRects[active.id] {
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

    private func discoverRow(_ card: RefCard) -> some View {
        let active = (pinnedCard ?? hoveredCard)?.id == card.id
        return HStack(spacing: 0) {
            FirestoneDeckCardRow(artID: card.id, cost: card.cost ?? 0, name: card.name, count: 1,
                                 isLegendary: (card.rarity ?? "").lowercased() == "legendary",
                                 rarity: card.rarity, height: 30,
                                 onHoverChange: { inside in
                                     if inside { hoveredCard = card }
                                     else if hoveredCard?.id == card.id { hoveredCard = nil }
                                 }, forceHover: active)
                .frame(width: 210)
            Spacer(minLength: 6)
            Text(usage.usage(for: card.id).formatted())
                .font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.text)
                .frame(width: 80, alignment: .trailing).padding(.trailing, 12)
        }
        .padding(.leading, 8)
        .padding(.vertical, 4)
        .frame(height: 38)
        .contentShape(Rectangle())
        .background(GeometryReader { proxy in
            Color.clear.preference(key: DiscoverRowFramesKey.self,
                                   value: [card.id: proxy.frame(in: .named("discoverRoot"))])
        })
    }

    private func localArt(_ cardID: String, height: CGFloat) -> some View {
        CardArtView(cardID: cardID, height: height)
    }

}

struct ConstructedCardDetail: View {
    @EnvironmentObject private var usage: CardUsageBackend
    @Environment(\.dismiss) private var dismiss
    let card: RefCard
    @State private var flash: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(card.cost ?? 0)  \(card.name)").font(FSFont.ui(22, weight: .bold)).foregroundStyle(FS.textBright)
                Spacer()
                Button("关闭") { dismiss() }.buttonStyle(.plain).foregroundStyle(FS.accent)
            }
            Text(cleanCardText(card.text)).font(FSFont.ui(14)).foregroundStyle(FS.text)
            Text("使用次数：\(usage.usage(for: card.id).formatted())").font(FSFont.ui(15)).foregroundStyle(FS.accent)
            HStack {
                Button("记录使用一次（+1）") {
                    usage.recordUsage(cardID: card.id)
                    flash = "已累计 1 次"
                }.buttonStyle(.borderedProminent).tint(FS.accentDeep)
                if let flash { Text(flash).foregroundStyle(FS.win).font(FSFont.ui(12)) }
            }
            Spacer()
            Text("卡牌 ID：\(card.id) · \(card.type) · \(card.rarity ?? "-")").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
        }.padding(18)
    }
}


@MainActor
final class ConstructedCardArtCache {
    static let shared = ConstructedCardArtCache()
    private let cache = NSCache<NSString, NSImage>()
    private var inflight: [String: Task<NSImage?, Never>] = [:]

    func cached(_ id: String) -> NSImage? {
        if let i = cache.object(forKey: id as NSString) { return i }
        if let i = MetaCardArtStore.image(id) { cache.setObject(i, forKey: id as NSString); return i }
        return nil
    }

    func load(_ id: String) async -> NSImage? {
        if let c = cached(id) { return c }
        if let t = inflight[id] { return await t.value }
        let task = Task<NSImage?, Never> {
            guard let url = URL(string: "https://static.zerotoheroes.com/hearthstone/cardart/256x/\(id).jpg") else { return nil }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                return NSImage(data: data)
            } catch { return nil }
        }
        inflight[id] = task
        let img = await task.value
        inflight[id] = nil
        if let img { cache.setObject(img, forKey: id as NSString) }
        return img
    }
}

struct DiscoverArtStrip: View {
    let cardID: String
    let height: CGFloat
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFill().frame(width: 165, height: height).clipped()
            } else {
                LinearGradient(colors: [Color(hex: 0x295c6f), Color(hex: 0x3c2341)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(width: 165, height: height)
            }
        }
        .frame(width: 165, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .task(id: cardID) {
            image = ConstructedCardArtCache.shared.cached(cardID)
            if image == nil { image = await ConstructedCardArtCache.shared.load(cardID) }
        }
    }
}


private extension View {
    @ViewBuilder func allowScrollOverflow() -> some View {
        if #available(macOS 14.0, *) { scrollClipDisabled() } else { self }
    }
}


private struct DiscoverRowFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}
