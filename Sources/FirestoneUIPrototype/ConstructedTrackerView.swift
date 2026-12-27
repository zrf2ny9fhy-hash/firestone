import AppKit

import SwiftUI

enum TrackerColors {
    static let blue = Color(hex: 0x9FB6D7)
    static let panel = Color(hex: 0x07081F)
    static let panelAlt = Color(hex: 0x101530)
    static let win = Color(hex: 0x61FF47)
    static let loss = Color(hex: 0xFF4747)
    static let gold = Color(hex: 0xFFB948)
}

enum TrackerTheme:Sendable {
    case constructed, arena
    var rowHeight:CGFloat { 26 }
    var rowGap:CGFloat { 2 }
    var inset:CGFloat { self == .arena ? 8 : 0 }
    var headingHeight:CGFloat { self == .arena ? 24 : 27 }
    var text:Color { self == .arena ? DraftStyle.ink : TrackerColors.blue }
    var accent:Color { self == .arena ? DraftStyle.gold : TrackerColors.blue }
    var panel:Color { self == .arena ? DraftStyle.surface : TrackerColors.panel }
    var surface:Color { self == .arena ? DraftStyle.surface : Color(hex:0x0A0B22).opacity(0.86) }
    var header:Color { self == .arena ? Color(hex:0x301914) : Color(hex:0x11162E) }
    var cell:Color { self == .arena ? Color(hex:0x40251C) : Color(hex:0x1A2140).opacity(0.95) }
    var border:Color { self == .arena ? DraftStyle.rule : Color(hex:0x46537E) }
    var rate:Color { self == .arena ? Color(hex:0x25120E) : Color(hex:0x121733) }
}
private struct TrackerThemeKey:EnvironmentKey { static let defaultValue = TrackerTheme.constructed }
extension EnvironmentValues {
    var trackerTheme:TrackerTheme {
        get { self[TrackerThemeKey.self] }
        set { self[TrackerThemeKey.self] = newValue }
    }
}

@MainActor
enum TrackerArt {
    static let boardImage: NSImage? = {
        let wanted = "replay_board_091.png"
        for root in FSResources.roots {
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            while let u = e.nextObject() as? URL {
                if u.lastPathComponent == wanted { return NSImage(contentsOf: u) }
            }
        }
        return nil
    }()

    static let relatedTokens: [String: [String]] = [
        "Cosmic Keyboard": ["ETC_521t"],
        "Sif": ["TTN_480t"]
    ]
    static let relatedNames: [String: [String]] = [
        "Cosmic Keyboard": ["Elemental Inspiration", "Cosmic Creation"],
        "Sif": ["Elemental Inspiration"]
    ]
}

struct ConstructedTrackerView: View {
    @EnvironmentObject private var constructed: ConstructedBackend
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    @StateObject private var tracker = ConstructedTrackerBackend()
    @State private var preview = CommandLine.arguments.contains("--tracker-phase") || CommandLine.arguments.contains("--tracker-deck")

    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text(preview ? "构筑演示" : "构筑实战").font(FSFont.ui(19,weight:.semibold)).foregroundStyle(FS.accent)
                Spacer()
                Button(preview ? "返回实战" : "界面演示") { preview.toggle() }
            }.padding(.horizontal,20)
            if preview { previewBody } else { ConstructedLivePanel() }
        }
    }

    private var previewBody: some View {
        ZStack {
            switch tracker.phase {
            case .chooseDeck:
                TrackerChooseDeckView(decks: constructed.decks, onOpenDeckSelect: { tracker.showDeckSelectPreview() }) { deck in
                    tracker.chooseDeck(deck)
                }
            case .deckSelect:
                if let data = tracker.data, let state = data.deckSelect {
                    TrackerDeckSelectView(state: state) { choice in
                        if let d = constructed.decks.first(where: { $0.deckName.localizedCaseInsensitiveContains(choice.name) || $0.heroClass == choice.heroClass }) {
                            tracker.chooseDeck(d)
                        }
                    }
                } else { trackerLoadingView }
            case .mulligan:
                if let deck = tracker.selectedDeck, let data = tracker.data {
                    TrackerMulliganView(deck: deck, state: data.mulligan, record: tracker.record) {
                        tracker.backToChooseDeck()
                    } onContinue: {
                        tracker.continueToBattle()
                    }
                } else {
                    trackerLoadingView
                }
            case .battle:
                if let deck = tracker.selectedDeck, let data = tracker.data {
                    TrackerBattleView(deck: deck, data: data, record: tracker.record, onBack: { tracker.backToChooseDeck() }, onMulligan: { tracker.backToMulligan() })
                } else {
                    trackerLoadingView
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            Text("Preview · " + tracker.uploadStatus)
                .font(FSFont.ui(9, weight: .semibold))
                .foregroundStyle(FS.textDim)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(Color.black.opacity(0.45), in: Capsule())
                .padding(6)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .task {
            await constructed.loadIfNeeded()
            await refLib.loadIfNeeded()
            tracker.boot(decks: constructed.decks)
        }
    }

    private var trackerLoadingView: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(tracker.loadError ?? "Loading local tracker data…").foregroundStyle(FS.textDim)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Choose Your Deck

private struct TrackerChooseDeckView: View {
    let decks: [DeckSummary]
    let onOpenDeckSelect: () -> Void
    let onPick: (DeckSummary) -> Void
    @State private var query: String = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--tracker-query"), a.indices.contains(i + 1) { return a[i + 1] }
        return ""
    }()

    private var filteredDecks: [DeckSummary] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return decks }
        return decks.filter { d in
            d.deckName.localizedCaseInsensitiveContains(q)
                || d.heroClass.localizedCaseInsensitiveContains(q)
                || d.archetype.localizedCaseInsensitiveContains(q)
                || d.cards.contains(where: { $0.name.localizedCaseInsensitiveContains(q) })
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Spacer(minLength: 8)
                HStack(spacing: 12) {
                    Rectangle().fill(Color(hex: 0x7A2B28)).frame(height: 2)
                    Text("Choose Your Deck")
                        .font(FSFont.ui(28, weight: .bold)).foregroundStyle(FS.accent)
                        .shadow(color: .black.opacity(0.8), radius: 1, x: 0, y: 2)
                    Rectangle().fill(Color(hex: 0x7A2B28)).frame(height: 2)
                }.padding(.horizontal, 80)
                Text("Standard & Wild · Constructed deck tracker")
                    .font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.text)
                searchBar
                Button(action: onOpenDeckSelect) {
                    Label("Deck Select preview  ·  Standard / Legend  ·  Hearthstone ladder screen", systemImage: "rectangle.on.rectangle")
                        .font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.accent)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color(hex: 0x0B0D24).opacity(0.75), in: Capsule())
                        .overlay(Capsule().stroke(FS.accent.opacity(0.4), lineWidth: 1))
                }.buttonStyle(.plain)
                if let primary = filteredDecks.first {
                    HStack(spacing: 10) {
                        Label("Recognized mode: \(primary.format)", systemImage: "square.grid.2x2")
                        Label("My rank: \(primary.rank)", systemImage: "medal.fill")
                    }
                    .font(FSFont.ui(12, weight: .semibold)).foregroundStyle(TrackerColors.blue)
                    .padding(.horizontal, 14).padding(.vertical, 5)
                    .background(Color(hex: 0x0B0D24).opacity(0.75), in: Capsule())
                    .overlay(Capsule().stroke(TrackerColors.blue.opacity(0.3), lineWidth: 1))
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 22), GridItem(.flexible(), spacing: 22), GridItem(.flexible(), spacing: 22)], spacing: 18) {
                    ForEach(filteredDecks) { deck in
                        Button { onPick(deck) } label: { TrackerDeckChoiceTile(deck: deck) }
                            .buttonStyle(.plain)
                    }
                }.padding(.horizontal, 28).padding(.top, 6)
                if decks.isEmpty { Text("No saved decks yet.").foregroundStyle(FS.textDim).padding(.top, 30) }
                if !decks.isEmpty && filteredDecks.isEmpty {
                    Text("No decks or deck cards match \"\(query)\". Try another name.")
                        .font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.textDim).padding(.top, 30)
                }
                Text("Search my decks by deck name, class or a card in the decklist. Picking a deck retrieves its card list, recognizes Standard/Wild + rank and syncs the record before the mulligan.")
                    .font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                Spacer(minLength: 10)
            }
            .frame(maxWidth: 1150)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .background(
            ZStack {
                Color(hex: 0x200C10)
                LinearGradient(colors: [Color(hex: 0x3B1115).opacity(0.6), Color.clear, Color(hex: 0x16070A).opacity(0.8)], startPoint: .top, endPoint: .bottom)
            }.ignoresSafeArea()
        )
    }
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(TrackerColors.blue)
            TextField("Search my decks or decklist card…", text: $query)
                .textFieldStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            if !query.isEmpty {
                Button("Clear") { query = "" }
                    .buttonStyle(.plain).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(TrackerColors.blue)
            }
            Text("\(filteredDecks.count) / \(decks.count) decks")
                .font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.textDim)
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background(Color(hex: 0x0B0D24).opacity(0.78), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(TrackerColors.blue.opacity(0.35), lineWidth: 1))
        .frame(maxWidth: 720)
    }
}

private struct TrackerDeckChoiceTile: View {
    let deck: DeckSummary
    @State private var hovering = false

    private var tileStatsLine: String {
        if let totals = TrackerStatDatabase.shared.modeTotals(deckID: deck.id, mode: deck.format) {
            return "\(deck.format) · \(deck.rankLabel) · \(totals.winRateLabel) · \(totals.games) recorded games"
        }
        return "\(deck.format) · \(deck.rankLabel) · no recorded games"
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let img = HeroPortraitStore.image(deck.heroClass) {
                        Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                    } else {
                        LinearGradient(colors: [FS.surfaceRaised, FS.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .frame(height: 105).frame(maxWidth: .infinity).clipped()
                LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 105)
                Text(deck.deckName).font(FSFont.ui(18, weight: .heavy)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .shadow(color: .black.opacity(0.95), radius: 3, x: 0, y: 2)
                    .padding(.horizontal, 12).padding(.bottom, 10)
            }
            .frame(height: 105)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(FS.accent, lineWidth: 2))
            .shadow(color: hovering ? FS.accent.opacity(0.6) : .black.opacity(0.6), radius: hovering ? 7 : 2, x: 0, y: 2)

            HStack(spacing: 8) {
                if let crest = ClassCrestStore.image(deck.heroClass) {
                    Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: 48, height: 48)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(deck.heroClass).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.textBright)
                    Text(tileStatsLine).font(FSFont.ui(10)).foregroundStyle(FS.textDim)
                }
                Spacer(minLength: 0)
            }
            Text(deck.cards.reduce(0) { $0 + $1.count } > 0
                 ? "Deck list · \(deck.cards.count) types / \(deck.cards.reduce(0) { $0 + $1.count }) cards"
                 : "No local deck list")
                .font(FSFont.ui(9, weight: .semibold)).foregroundStyle(FS.textDim)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .scaleEffect(hovering ? 1.035 : 1)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: - Mulligan / Starting Hand

private struct TrackerMulliganView: View {
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    let deck: DeckSummary
    let state: TrackerMulliganSeed
    let record: TrackerStatRecord?
    let onBack: () -> Void
    let onContinue: () -> Void
    @State private var kept: [Bool] = []
    @State private var showDeckList = false
    @State private var mulliganSort: TrackerMulliganSort = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--tracker-mulligan-sort"), a.indices.contains(i + 1),
           let v = TrackerMulliganSort(rawValue: a[i + 1].lowercased()) { return v }
        return .kept
    }()
    @State private var mulliganSortAscending = false
    @State private var mulliganSortTouched = false
    @State private var hoveredMulliganRow: String? = {
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--tracker-mulligan-hover"), a.indices.contains(i + 1) { return a[i + 1] }
        return nil
    }()
    private let rowHeight: CGFloat = 21

    private func keptColor(_ v: Double) -> Color { v >= 50 ? TrackerColors.win : (v >= 45 ? Color(hex: 0xEAD15D) : TrackerColors.loss) }
    private func impactColor(_ v: Double) -> Color { v >= 0 ? TrackerColors.win : TrackerColors.loss }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x080C22), Color(hex: 0x0D1A38), Color(hex: 0x071022)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    Button("‹ Choose Your Deck", action: onBack).buttonStyle(.plain)
                        .font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.accent)
                    Spacer()
                    Text("\(deck.deckName) · \(deck.format) · \(deck.rankLabel) · Starting Hand")
                        .font(FSFont.ui(13, weight: .semibold)).foregroundStyle(FS.text)
                    Spacer()
                    Button(action: onContinue) {
                        Text("Continue to Match →").font(FSFont.ui(13, weight: .semibold)).foregroundStyle(FS.accent)
                    }.buttonStyle(.plain)
                }.padding(.horizontal, 20).padding(.top, 2)

                startingHandBanner
                if let record {
                    HStack(spacing: 8) {
                        Image(systemName: "externaldrive.fill.badge.checkmark").foregroundStyle(TrackerColors.blue)
                        Text("Local DB · \(record.mode) · \(record.rank)").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(TrackerColors.blue)
                        Spacer()
                        Text("\(record.winRateLabel) winrate · \(record.wins) / \(record.losses)").font(FSFont.ui(12, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright)
                    }.padding(.horizontal, 6)
                }
                HStack(spacing: 8) {
                    Button { showDeckList = true } label: {
                        Label("View retrieved deck list · \(deck.cards.reduce(0) { $0 + $1.count }) cards",
                              systemImage: "list.bullet.rectangle")
                            .font(FSFont.ui(12, weight: .semibold)).foregroundStyle(TrackerColors.blue)
                    }.buttonStyle(.plain)
                    Text("Retrieved from MyDecks · \(deck.cards.count) card types · synced before battle")
                        .font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                    Spacer()
                }.padding(.horizontal, 6)
                HStack(alignment: .top, spacing: 14) {
                    overview.frame(width: 400)
                    handArea
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear {
            if kept.count != state.hand.count { kept = Array(repeating: true, count: state.hand.count) }
            if !mulliganSortTouched { mulliganSortAscending = mulliganSort.defaultAscending }
        }
        .sheet(isPresented: $showDeckList) {
            TrackerDeckListSheet(deck: deck, record: record)
        }
        .task {
            guard CommandLine.arguments.contains("--tracker-deck-list") else { return }
            try? await Task.sleep(nanoseconds: 400_000_000)
            showDeckList = true
        }
    }

    private var startingHandBanner: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [Color(hex: 0xC9B269), Color(hex: 0xE1C976), Color(hex: 0xAE8E45)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 420, height: 48)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(hex: 0x4A340C), lineWidth: 2))
                    .shadow(color: Color(hex: 0x5B7CFF).opacity(0.9), radius: 12)
                Text("Starting Hand").font(FSFont.ui(30, weight: .heavy)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.9), radius: 1, x: 0, y: 2)
            }
            Text("Keep or Replace Cards").font(FSFont.ui(15, weight: .bold)).foregroundStyle(Color(hex: 0xFFE15A))
                .shadow(color: .black.opacity(0.9), radius: 2)
        }.padding(.top, 2)
    }

    private var overview: some View {
        VStack(spacing: 0) {
            VStack(spacing: 3) {
                Text("Deck mulligan overview").font(FSFont.ui(17, weight: .semibold)).foregroundStyle(FS.accent)
                Text(state.filterLine).font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xD9C3AB).opacity(0.9))
                Text("\(state.games.formatted(.number.grouping(.automatic))) games").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
            }.padding(.top, 10).padding(.bottom, 7)
            HStack(spacing: 0) {
                TrackerSortHeading(title: "Kept%", width: 66, alignment: .leading,
                                   isActive: mulliganSort == .kept, ascending: mulliganSortAscending,
                                   action: { chooseSort(.kept) })
                TrackerSortHeading(title: "Card", width: 240, alignment: .center,
                                   isActive: mulliganSort == .cost, ascending: mulliganSortAscending,
                                   action: { chooseSort(.cost) })
                TrackerSortHeading(title: "Impact", width: 62, alignment: .trailing,
                                   isActive: mulliganSort == .impact, ascending: mulliganSortAscending,
                                   action: { chooseSort(.impact) })
            }.padding(.horizontal, 6)
            Text(sortCaption)
                .font(FSFont.ui(10)).foregroundStyle(FS.textDim).padding(.bottom, 3)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(sortedMulliganRows) { row in mulliganRow(row) }
                }
            }.scrollIndicators(.hidden)
        }
        .frame(maxHeight: 545)
        .background(Color(hex: 0x090B1B).opacity(0.86), in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(hex: 0x232B4A), lineWidth: 1))
    }

    private var sortedMulliganRows: [TrackerMulliganRowSeed] {
        let ordered = state.rows.enumerated().sorted { lhs, rhs in
            let a = lhs.element, b = rhs.element
            let primary: ComparisonResult
            switch mulliganSort {
            case .kept: primary = compare(a.kept, b.kept)
            case .cost: primary = compare(Double(a.cost), Double(b.cost))
            case .impact: primary = compare(abs(a.impact), abs(b.impact))
            }
            if primary != .orderedSame { return mulliganSortAscending ? primary == .orderedAscending : primary == .orderedDescending }
            return lhs.offset < rhs.offset
        }
        return ordered.map(\.element)
    }
    private func compare(_ a: Double, _ b: Double) -> ComparisonResult { a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame) }
    private var sortCaption: String {
        switch mulliganSort {
        case .kept: return "Sort: Kept% \(mulliganSortAscending ? "lowest first ↑" : "highest first ↓") · click a header to change"
        case .cost: return "Sort: cost \(mulliganSortAscending ? "low to high ↑" : "high to low ↓") · click a header to change"
        case .impact: return "Sort: Impact magnitude \(mulliganSortAscending ? "smallest first ↑" : "biggest first ↓") · click a header to change"
        }
    }
    private func chooseSort(_ key: TrackerMulliganSort) {
        if mulliganSort == key {
            mulliganSortAscending.toggle()
        } else {
            mulliganSort = key
            mulliganSortAscending = key.defaultAscending
        }
        mulliganSortTouched = true
    }

    private func mulliganRow(_ row: TrackerMulliganRowSeed) -> some View {
        let ref = refLib.card(named: row.name)
        let focused = hoveredMulliganRow == row.name
        return HStack(spacing: 0) {
            Text(String(format: "%.2f%%", row.kept))
                .font(FSFont.ui(13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(keptColor(row.kept))
                .frame(width: 66, alignment: .leading)
            FirestoneDeckCardRow(artID: ref?.id, cost: row.cost, name: row.name, count: 1,
                                 isLegendary: (ref?.rarity ?? "").lowercased() == "legendary",
                                 rarity: ref?.rarity, height: rowHeight, tintName: SettingsCenterBackend.shared.flag("overlayShowRarityColors",false),
                                 highlighted: focused,
                                 onHoverChange: { inside in
                                     if inside { hoveredMulliganRow = row.name }
                                     else if hoveredMulliganRow == row.name { hoveredMulliganRow = nil }
                                 },
                                 forceHover: focused)
                .frame(width: 240)
                .zIndex(focused ? 2 : 0)
            Text(String(format: "%.2f", row.impact))
                .font(FSFont.ui(13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(impactColor(row.impact))
                .frame(width: 62, alignment: .trailing)
        }
        .frame(height: rowHeight)
        .padding(.horizontal, 6)
    }

    private var handArea: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(state.hand.enumerated()), id: \.offset) { index, item in
                    TrackerMulliganHandCard(item: item, isKept: kept.indices.contains(index) ? kept[index] : true,
                                            cardID: refLib.card(named: item.name)?.id, rarity: refLib.card(named: item.name)?.rarity)
                        .onTapGesture {
                            guard kept.indices.contains(index) else { return }
                            kept[index].toggle()
                        }
                }
            }
            HStack(spacing: 10) {
                Text("Click a card to keep / replace · green border = kept")
                    .font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                Spacer()
                Text("\(kept.filter { $0 }.count) kept").font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.win)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }
}

private enum TrackerMulliganSort: String {
    case kept, cost, impact
    var defaultAscending: Bool { self == .cost }
    var title: String { switch self { case .kept: "Kept%"; case .cost: "cost"; case .impact: "Impact" } }
}

private struct TrackerSortHeading: View {
    let title: String
    let width: CGFloat
    let alignment: Alignment
    let isActive: Bool
    let ascending: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title).font(FSFont.ui(12, weight: .medium)).foregroundStyle(TrackerColors.blue)
                Image(systemName: isActive ? (ascending ? "chevron.up" : "chevron.down") : "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .bold)).foregroundStyle(TrackerColors.blue)
            }
        }.buttonStyle(.plain)
        .frame(width: width, alignment: alignment)
    }
}

private struct TrackerMulliganHandCard: View {
    let item: TrackerMulliganRowSeed
    let isKept: Bool
    let cardID: String?
    let rarity: String?

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text("Kept%").font(FSFont.ui(10)).foregroundStyle(TrackerColors.blue)
                    Text(String(format: "%.1f%%", item.kept)).font(FSFont.ui(12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(item.kept >= 50 ? TrackerColors.win : Color(hex: 0xEAD15D))
                }.frame(maxWidth: .infinity)
                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 26)
                VStack(spacing: 0) {
                    Text("Impact").font(FSFont.ui(10)).foregroundStyle(TrackerColors.blue)
                    Text(String(format: "%.2f", item.impact)).font(FSFont.ui(12, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(item.impact >= 0 ? TrackerColors.win : TrackerColors.loss)
                }.frame(maxWidth: .infinity)
            }
            .padding(.vertical, 3).frame(width: 166)
            .background(Color(hex: 0x10142F), in: RoundedRectangle(cornerRadius: 4))

            Group {
                if let cardID {
                    HearthstoneCardRender(cardID: cardID, size: "512x").frame(width: 166)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x1C2140))
                        Text(item.name).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.textBright)
                    }.frame(width: 166, height: 250)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isKept ? Color(hex: 0x41FA86) : Color(hex: 0x777777), lineWidth: 3))
            .shadow(color: isKept ? Color(hex: 0x35FF83).opacity(0.8) : .clear, radius: 5)
            .opacity(isKept ? 1 : 0.55)
        }
    }
}

extension FS {
    static func iconTextOnMana(rarity: String?) -> Color { firestoneManaCostForeground(rarity) }
}

extension TrackerCardSeed: Identifiable {
    var id: String { "\(name)#\(cost)#\(count)#\(marker ?? "")#\(cardID ?? "")#\(spent == true)#\(originLabel ?? "")" }
}

private struct TrackerGlobalEffectsHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct TrackerActiveRowMidYKey: PreferenceKey {
    static let defaultValue: CGFloat = -1
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

// MARK: - Battle deck tracker

private struct TrackerBattleView: View {
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    let deck: DeckSummary
    let data: TrackerLocalData
    let record: TrackerStatRecord?
    let onBack: () -> Void
    let onMulligan: () -> Void

    @State private var hoveredName: String?
    @State private var pinnedName: String?
    @State private var hoveredRowKey: String?
    @State private var pinnedRowKey: String?
    @State private var didApplyCLI = false
    @State private var cliPinned = false
    @State private var detailsOpen = true
    @State private var opponentDrag: CGSize = .zero
    @State private var playerDrag: CGSize = .zero
    @State private var timerDrag: CGSize = .zero
    @State private var opponentAttackDrag: CGSize = .zero
    @State private var playerAttackDrag: CGSize = .zero
    @State private var activeRowMidY: CGFloat?
    @State private var secretHoveredId: String?
    @State private var secretPinnedId: String?
    @State private var secretHelperDrag: CGSize = .zero

    private var activeName: String? { pinnedName ?? hoveredName }
    private var activeRowKey: String? { pinnedRowKey ?? hoveredRowKey }

    private var displayCounters: TrackerCountersSeed {
        var player = data.battle.counters.player
        var opponent = data.battle.counters.opponent
        if let ex = data.battle.excavate {
            if ex.player > 0 {
                player.append(TrackerCounterSeed(id: "excavate", label: "Excavate", value: "\(ex.playerTier)/4",
                                                 cardID: "WW_417", icon: nil,
                                                 tooltip: "Excavate ×\(ex.player) — current treasure tier \(ex.playerTier)/4 (1/4→4/4 then cycles back to 1/4). Only advances when an Excavate keyword is used."))
            }
            if ex.opponent > 0 {
                opponent.append(TrackerCounterSeed(id: "excavate", label: "Excavate", value: "\(ex.opponentTier)/4",
                                                   cardID: "WW_417", icon: nil,
                                                   tooltip: "Opponent Excavate ×\(ex.opponent) — current treasure tier \(ex.opponentTier)/4."))
            }
        }
        return TrackerCountersSeed(player: player, opponent: opponent)
    }

    /// Keep the two tracker columns on one shared top baseline: after any column drag both
    /// column offsets share the uppermost Y, and tiny horizontal drift snaps back to 0.
    private func alignColumnTops() {
        let top = min(opponentDrag.height, playerDrag.height)
        opponentDrag.height = top
        playerDrag.height = top
        if abs(opponentDrag.width) < 12 { opponentDrag.width = 0 }
        if abs(playerDrag.width) < 12 { playerDrag.width = 0 }
    }

    private var highlightedNames: Set<String> {
        guard let activeName else { return [] }
        var names: Set<String> = [activeName.lowercased()]
        // After zhCN localization the legacy name-keyed map may not hit; live_related is
        // keyed by card id and covers the full card pool.
        if let active = refLib.card(named: activeName) {
            for id in LiveOverlay.related[active.id] ?? [] {
                if let linked = refLib.cards.first(where: { $0.id == id }) { names.insert(linked.name.lowercased()) }
            }
            for n in TrackerArt.relatedNames[active.nameEN ?? activeName] ?? [] { names.insert(n.lowercased()) }
        }
        for n in TrackerArt.relatedNames[activeName] ?? [] { names.insert(n.lowercased()) }
        return names
    }

    private func relatedTokenIDs(named name: String) -> [String] {
        if let card = refLib.card(named: name) {
            if let ids = LiveOverlay.related[card.id], !ids.isEmpty { return ids }
            if let ids = TrackerArt.relatedTokens[card.nameEN ?? ""], !ids.isEmpty { return ids }
        }
        return TrackerArt.relatedTokens[name] ?? []
    }

    var body: some View {
        GeometryReader { geo in
            battleBody(width: geo.size.width, height: geo.size.height)
        }
        .onAppear(perform: applyCLI)
    }

    @ViewBuilder private func battleBody(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            battleBackground
            ScrollView {
                VStack(spacing: 8) {
                    HStack(alignment: .top, spacing: 0) {
                        TrackerColumnView(side: data.battle.opponent, isPlayer: false, deck: nil, record: nil,
                                          topName: data.battle.timer.opponentName, highlightedNames: highlightedNames,
                                          focusRowKey: activeRowKey, onHover: rowHover, onTap: rowTap)
                            .frame(width: 256)
                            .trackerDraggable(offset: $opponentDrag, onEnd: alignColumnTops)
                        Spacer(minLength: 10)
                        TrackerColumnView(side: data.battle.player, isPlayer: true, deck: deck, record: record,
                                          topName: deck.deckName, highlightedNames: highlightedNames,
                                          focusRowKey: activeRowKey, onHover: rowHover, onTap: rowTap)
                            .frame(width: 256)
                            .trackerDraggable(offset: $playerDrag, onEnd: alignColumnTops)
                    }
                    .padding(.horizontal, 8).padding(.top, 3)

                }
                .frame(width: width, alignment: .topLeading)
            }.scrollIndicators(.hidden)
            .frame(width: width, height: height)

            VStack {
                Spacer()
                widgetBar
                    .padding(.bottom, 10)
            }
            .frame(width: width, height: height)

            if let entryTurns = data.battle.opponentEntryTurns {
                TrackerOpponentEntryMarkers(entries: entryTurns, boardSize: CGSize(width: width, height: height))
                    .zIndex(13)
            }

            TrackerAttackPair(opponentAttack: data.battle.boardAttack.opponentAttack,
                              playerAttack: data.battle.boardAttack.playerAttack,
                              opponentDrag: $opponentAttackDrag, playerDrag: $playerAttackDrag)
                .position(x: width / 2, y: height * 0.50)
                .zIndex(14)

            if let helper = data.battle.secretHelper, helper.secretCount > 0, let mode = SecretMode(format:deck.format),
               let opponentClass = data.battle.opponentClass, !opponentClass.isEmpty {
                SecretHelperOverlay(context:.init(mode:mode,hero:opponentClass,observations:helper.observations),
                                    secretCount:helper.secretCount,
                                    hoveredId: $secretHoveredId, pinnedId: $secretPinnedId)
                    .trackerDraggable(offset: $secretHelperDrag)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: 264, y: 24)
                    .zIndex(15)
            }

        }
        .overlay(alignment: .topTrailing) {
            if let active = activeName, detailsOpen,
               let card = refLib.card(named: active) {
                TrackerCardDetailOverlay(name: active, cardID: card.id, tokenIDs: relatedTokenIDs(named: active))
                    .padding(.trailing, 272)
                    .offset(y: (activeRowMidY ?? height / 2) - 204)
                    .allowsHitTesting(false)
                    .zIndex(20)
            }
        }
        .overlay(alignment: .top) {
            // Entry-turn hand badges are at the hand cards' bottom-left corners, so the
            // top caption no longer collides and stays available for navigation.
            HStack(spacing: 8) {
                Text("\(deck.format) · \(deck.rankLabel)").foregroundStyle(TrackerColors.blue)
                Text("·").foregroundStyle(FS.textDim)
                Button("‹ Change deck", action: onBack).buttonStyle(.plain)
                Text("·").foregroundStyle(FS.textDim)
                Button("Starting hand", action: onMulligan).buttonStyle(.plain)
            }
            .font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.accent.opacity(0.85))
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(Color.black.opacity(0.34), in: Capsule())
            .padding(.top, 2)
        }
        .overlay {
            if (pinnedName != nil && !cliPinned) || secretPinnedId != nil {
                Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture {
                    if !cliPinned {
                        pinnedName = nil
                        hoveredName = nil
                        pinnedRowKey = nil
                        hoveredRowKey = nil
                    }
                    if secretPinnedId != nil { secretPinnedId = nil; secretHoveredId = nil }
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .coordinateSpace(name: "trackerBattle")
        .onPreferenceChange(TrackerActiveRowMidYKey.self) { y in
            if y > 0 { activeRowMidY = y }
        }
        .clipped()
    }

    private func rowHover(_ key: String, _ name: String, _ inside: Bool) {
        guard pinnedRowKey == nil else { return }
        if inside {
            hoveredRowKey = key
            hoveredName = name
        } else if hoveredRowKey == key {
            hoveredRowKey = nil
            hoveredName = nil
        }
    }

    private func rowTap(_ key: String, _ name: String) {
        if pinnedRowKey == key {
            pinnedRowKey = nil
            pinnedName = nil
            hoveredRowKey = nil
            hoveredName = nil
        } else {
            pinnedRowKey = key
            pinnedName = name
            hoveredRowKey = key
            hoveredName = name
        }
    }

    /// Every concrete tracker row occurrence, keyed by zone + card (same-name cards in
    /// different zones are distinct occurrences and must focus independently).
    private var allTrackerRows: [(key: String, name: String)] {
        var rows: [(key: String, name: String)] = []
        for side in [data.battle.player, data.battle.opponent] {
            for zone in side.zones {
                for card in zone.cards {
                    rows.append(("\(zone.id)|\(card.id)", card.name))
                }
            }
        }
        return rows
    }

    private func applyCLI() {
        guard !didApplyCLI else { return }
        didApplyCLI = true
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--tracker-hover-key"), args.indices.contains(i + 1) {
            let key = args[i + 1]
            if let hit = allTrackerRows.first(where: { $0.key == key }) {
                pinnedRowKey = hit.key
                pinnedName = hit.name
                cliPinned = true
            }
        } else if let i = args.firstIndex(of: "--tracker-secret-hover"), args.indices.contains(i + 1) {
            let wanted = args[i + 1]
            let mode = deck.format
            let cls = data.battle.opponentClass ?? "Mage"
            let observations = data.battle.secretHelper?.observations ?? []
            if let mode = SecretMode(format:mode), let hit = SecretHelperEngine.candidates(mode: mode, opponentClass: cls, observations: observations, library: refLib)
                .first(where: { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }) {
                secretHoveredId = hit.id
            }
        } else if let i = args.firstIndex(of: "--tracker-hover"), args.indices.contains(i + 1) {
            let wanted = args[i + 1]
            if let hit = allTrackerRows.first(where: { $0.name.caseInsensitiveCompare(wanted) == .orderedSame }) {
                pinnedRowKey = hit.key
                pinnedName = hit.name
                cliPinned = true
            }
        }
    }

    private var widgetBar: some View {
        HStack(alignment: .bottom, spacing: 14) {
            if !data.battle.globalEffectCards.player.isEmpty || !data.battle.globalEffectCards.opponent.isEmpty {
                TrackerGlobalEffectPanel(effects: data.battle.globalEffectCards)
            }
            if !displayCounters.player.isEmpty || !displayCounters.opponent.isEmpty {
                TrackerKnownCountersCluster(counters: displayCounters)
            }
            TrackerTimerPanel(timer: data.battle.timer)
                .trackerDraggable(offset: $timerDrag)
        }
    }

    private var battleBackground: some View {
        GeometryReader { g in
            ZStack {
                if let img = TrackerArt.boardImage {
                    Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                        .frame(width: g.size.width, height: g.size.height).clipped().opacity(0.86)
                } else {
                    LinearGradient(colors: [Color(hex: 0x0B1636), Color(hex: 0x1D2745)], startPoint: .top, endPoint: .bottom)
                }
                Color(hex: 0x040821).opacity(0.40)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

struct TrackerRateRow: View {
    @Environment(\.trackerTheme) private var theme
    let label:String
    let rate:Double?
    let wins:Int?
    let losses:Int?

    var body:some View {
        HStack(spacing:4) {
            Text(label).font(FSFont.ui(11)).foregroundStyle(theme.text)
                .truncationMode(.tail).help(label)
            Spacer(minLength:0)
            Text(rate.map { String(format:"%.1f%%",$0) } ?? "—")
                .font(FSFont.ui(12,weight:.semibold)).foregroundStyle(.white).fixedSize()
            HStack(spacing:0) {
                Text(wins.map(String.init) ?? "—").foregroundStyle(TrackerColors.win)
                Text(" / ").foregroundStyle(theme.text)
                Text(losses.map(String.init) ?? "—").foregroundStyle(TrackerColors.loss)
            }.font(FSFont.ui(11,weight:.semibold)).fixedSize().frame(minWidth:42,alignment:.trailing)
        }
        .lineLimit(1).minimumScaleFactor(0.8).monospacedDigit()
        .padding(.horizontal,5).frame(height:23).background(theme.rate)
    }
}

struct TrackerActions {
    let deckCode: String?
    let settings: () -> Void
    let minimize: () -> Void
    let close: () -> Void
    var correctArenaScore:((Bool?) -> Void)?
    var includesCorrection = false
}

struct TrackerColumnView: View {
    @Environment(\.trackerTheme) private var theme
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    let side: TrackerSideSeed
    let isPlayer: Bool
    let deck: DeckSummary?
    let record: TrackerStatRecord?
    let topName: String
    let highlightedNames: Set<String>
    let focusRowKey: String?
    let onHover: (String, String, Bool) -> Void
    let onTap: (String, String) -> Void

    var compact = false
    var actions: TrackerActions?
    var runes = [String]()
    @State private var copied = false
    @State private var inspectingRate = false

    private var copyContent: (text:String, hint:String)? {
        if let code = actions?.deckCode, !code.isEmpty { return (code,"复制套牌代码") }
        // No deck string for an opponent. Only export what this tracker has revealed.
        let names = side.zones.filter { $0.id != "Discovery" }.flatMap(\.cards).filter { $0.cardID != nil && $0.mark != .gift }
        let rows = Dictionary(grouping:names,by:\.name).map { name, cards in
            "\(cards.reduce(0) { $0 + $1.count })x \(name)"
        }
        return rows.isEmpty ? nil : (rows.sorted().joined(separator:"\n"),"复制可见的非衍生卡牌清单")
    }

    @ViewBuilder private var compactRate: some View {
        let prefs = SettingsCenterBackend.shared
        let deckRate = prefs.flag("overlayShowDeckWinrate")
        let matchup = prefs.flag("overlayShowMatchupWinrate") && side.matchupWinRate != nil
        if deckRate || matchup {
            let showMatch = matchup && (!deckRate || inspectingRate)
            let wins = showMatch ? side.matchupWins : record?.wins
            let losses = showMatch ? side.matchupLosses : record?.losses
            let label = theme == .arena ? (actions?.includesCorrection == true ? "本轮胜率 · 含补记" : "本轮胜率") : "套牌胜率"
            let row = TrackerRateRow(label:showMatch ? side.matchupLabel ?? "对局胜率" : label,
                                     rate:showMatch ? side.matchupWinRate : record.flatMap { $0.games > 0 ? $0.winRate : nil },
                                     wins:wins, losses:losses)
                .contentShape(Rectangle())
                .onHover { inspectingRate = $0 }
            if let adjust = actions?.correctArenaScore {
                row.contextMenu {
                    Button("本轮此前漏记 1 胜") { adjust(true) }
                    Button("本轮此前漏记 1 负") { adjust(false) }
                    if actions?.includesCorrection == true { Button("撤销本轮全部补记") { adjust(nil) } }
                }.help("右键补记本轮遗漏的胜负。仅校正战绩，不生成回放或对手数据。")
            } else {
                row.help("\(showMatch ? side.matchupLabel ?? "对局" : "套牌") · \(wins ?? 0) 胜 / \(losses ?? 0) 负")
            }
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            let prefs = SettingsCenterBackend.shared
            if theme == .arena && prefs.flag("overlayShowTitleBar") {
                arenaIdentity
            } else {
                if prefs.flag("overlayShowControlBar") { TrackerWindowBar(actions:actions) }
                if prefs.flag("overlayShowTitleBar") { trackerIdentityRow }
            }
            if !runes.isEmpty {
                HStack {
                    Text("符文").font(FSFont.ui(11)).foregroundStyle(theme.text)
                    Spacer()
                    TrackerRuneIcons(runes:runes)
                }.padding(.horizontal,5).frame(height:23).background(theme.rate)
            }
            if isPlayer && compact && (theme != .arena || !prefs.flag("overlayShowTitleBar")) {
                compactRate
            } else if isPlayer && !compact {
                playerStatRows
                if let record { localDatabaseRow(record) }
            }
            if !side.globalEffects.isEmpty {
                TrackerGlobalEffectsBlock(effects: side.globalEffects)
            }
            ForEach(side.zones) { zone in
                TrackerZoneBlock(zone: zone, highlightedNames: highlightedNames, focusRowKey: focusRowKey, onHover: onHover, onTap: onTap)
            }
        }
        .padding(.horizontal,theme.inset)
        .padding(.bottom,theme.inset)
        .background(theme.surface,in:RoundedRectangle(cornerRadius:theme.inset))
    }

    private var arenaIdentity:some View {
        let prefs = SettingsCenterBackend.shared
        let payload = copyContent
        return HStack(spacing:5) {
            if prefs.flag("overlayShowControlBar"), let actions {
                ArenaEmblem(underground:record?.mode == "Underground",size:22)
                  .frame(width:22,height:22).overlay {
                    Menu {
                    Button("记牌器设置",action:actions.settings)
                    Button("最小化",action:actions.minimize)
                    Button("本局隐藏",action:actions.close)
                    Button("反馈问题") { NSWorkspace.shared.open(URL(string:"https://github.com/zrf2ny9fhy-hash/firestone/issues/new")!) }
                    } label: { Text("⋯") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .frame(width:22,height:22).opacity(0.03).accessibilityLabel("记牌器选项")
                  }.help("记牌器选项")
            }
            Button {
                guard let payload else { return }
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(payload.text,forType:.string)
            } label: {
                Image(systemName:copied ? "checkmark" : "doc.on.doc").frame(width:16,height:30)
            }.buttonStyle(.plain).disabled(payload == nil).help(payload?.hint ?? "暂无可复制的卡牌")
             .task(id:copied) {
                guard copied else { return }
                try? await Task.sleep(nanoseconds:1_500_000_000)
                if !Task.isCancelled { copied = false }
             }
            Text(topName).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).help(topName)
            if isPlayer, let record, prefs.flag("overlayShowDeckWinrate") || prefs.flag("overlayShowMatchupWinrate") {
                let matchup = prefs.flag("overlayShowMatchupWinrate") && side.matchupWinRate != nil && (inspectingRate || !prefs.flag("overlayShowDeckWinrate"))
                let wins = matchup ? side.matchupWins ?? 0 : record.wins
                let losses = matchup ? side.matchupLosses ?? 0 : record.losses
                let label = matchup ? side.matchupLabel ?? "对阵" : "本轮"
                let rate = wins + losses > 0 ? String(format:"%.1f%%",100*Double(wins)/Double(wins+losses)) : "–"
                Text("\(wins)-\(losses)").foregroundStyle(DraftStyle.gold)
                    .onHover { inspectingRate = $0 }
                    .help("\(label) \(wins) 胜 \(losses) 负 · \(rate)" + (actions?.includesCorrection == true && !matchup ? " · 含补记" : ""))
            }
            Image(systemName:"rectangle.stack.fill").font(.system(size:11))
            Text("\(side.handCount)").help("手牌")
            Image(systemName:"square.stack.3d.up.fill").font(.system(size:11))
            Text("\(side.deckCount)").help("牌库")
        }.monospacedDigit().font(FSFont.ui(13,weight:.semibold))
        .foregroundStyle(theme.text).frame(height:37)
        .overlay(alignment:.bottom) { Rectangle().fill(theme.border).frame(height:1) }
        .contextMenu {
            if let adjust = actions?.correctArenaScore {
                Button("本轮此前漏记 1 胜") { adjust(true) }
                Button("本轮此前漏记 1 负") { adjust(false) }
                if actions?.includesCorrection == true { Button("撤销本轮全部补记") { adjust(nil) } }
            }
        }
    }

    private var trackerIdentityRow: some View {
        // Three bordered cells, like the reference top bar: identity+copy | hand | deck.
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(topName).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(theme.text)
                    .lineLimit(1).minimumScaleFactor(0.75).help(topName)
                Spacer(minLength: 0)
                let payload = copyContent
                Button {
                    guard let payload else { return }
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(payload.text, forType:.string)
                } label: {
                    Image(systemName:copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size:11,weight:.semibold)).foregroundStyle(copied ? TrackerColors.win : theme.text)
                        .frame(width:20,height:25).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(payload == nil)
                 .help(copied ? "已复制" : payload?.hint ?? "暂无可复制的卡牌")
                 .task(id:copied) {
                     guard copied else { return }
                     try? await Task.sleep(nanoseconds:1_500_000_000)
                     if !Task.isCancelled { copied = false }
                 }
            }
            .padding(.horizontal, 5).frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 27)
            .background(theme.cell)
            .overlay(Rectangle().stroke(theme.border, lineWidth: 1))

            HStack(spacing: 3) {
                Image(systemName: "rectangle.stack.fill").font(.system(size: 11)).foregroundStyle(theme.text)
                Text("\(side.handCount)").font(FSFont.ui(12, weight: .bold)).monospacedDigit().foregroundStyle(.white)
            }.frame(width: 52, height: 27)
            .background(theme.cell)
            .overlay(Rectangle().stroke(theme.border, lineWidth: 1))
            .help("手牌 · \(side.handCount) 张")

            HStack(spacing: 3) {
                Image(systemName: "square.stack.3d.up.fill").font(.system(size: 11)).foregroundStyle(theme.text)
                Text("\(side.deckCount)").font(FSFont.ui(12, weight: .bold)).monospacedDigit().foregroundStyle(.white)
            }.frame(width: 52, height: 27)
            .background(theme.cell)
            .overlay(Rectangle().stroke(theme.border, lineWidth: 1))
            .help("牌库 · \(side.deckCount) 张")
        }
        .frame(height: 27)
    }

    private func localDatabaseRow(_ record: TrackerStatRecord) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "externaldrive.fill.badge.checkmark").font(.system(size: 10)).foregroundStyle(theme.text)
            Text("Local DB · \(record.mode) · \(record.rank)").font(FSFont.ui(11)).foregroundStyle(theme.text)
            Spacer(minLength: 0)
            Text("\(record.winRateLabel) · \(record.wins) / \(record.losses)").font(FSFont.ui(11, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
        }
        .padding(.horizontal, 5).frame(height: 21).background(Color(hex: 0x13183A))
    }

    @ViewBuilder private var playerStatRows: some View {
        if let deck {
            if SettingsCenterBackend.shared.flag("overlayShowDeckWinrate") { TrackerRateRow(label:deck.deckName,rate:record.flatMap { $0.games > 0 ? $0.winRate : nil },
                           wins:record?.wins,losses:record?.losses)
            }
            if SettingsCenterBackend.shared.flag("overlayShowMatchupWinrate"), let label = side.matchupLabel {
                TrackerRateRow(label:label,rate:side.matchupWinRate,wins:side.matchupWins,losses:side.matchupLosses)
            }
            if let record {
                let arena = ["Arena","Underground"].contains(record.mode)
                HStack(spacing: 4) {
                    if arena { ArenaEmblem(underground:record.mode == "Underground",size:21) }
                    else { SmallLadderMedal(rank:deck.rank,mode:deck.format) }
                    Text(arena ? "套牌评分" : "段位").font(FSFont.ui(11)).foregroundStyle(theme.text)
                    Spacer(minLength: 0)
                    Text(arena ? record.rank : deck.rankLabel).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(theme.text)
                }.padding(.horizontal, 5).frame(height: 21).background(Color(hex: 0x0E122B))
            }
        }
    }
}

private struct TrackerWindowBar: View {
    @Environment(\.trackerTheme) private var theme
    let actions: TrackerActions?
    @State private var confirming = false
    @State private var hover = ""

    private func control(_ icon:String, _ title:String, action:@escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:icon).font(.system(size:11,weight:.semibold))
                .frame(width:20,height:24).contentShape(Rectangle())
                .foregroundStyle(hover == icon ? Color.white : theme.text)
                .background(hover == icon ? Color.white.opacity(0.14) : .clear)
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
         .onHover { if $0 { hover = icon } else if hover == icon { hover = "" } }
    }

    var body: some View {
        HStack(spacing: 0) {
            if confirming, let actions {
                Text("本局隐藏此牌表？").font(FSFont.ui(12, weight:.semibold))
                Spacer()
                Button("取消") { confirming = false }
                Button("隐藏") { confirming = false; actions.close() }
                    .foregroundStyle(TrackerColors.loss).padding(.leading,14)
            } else {
                if let logo = FSIconStore.image("firestone_logo_no_text") {
                    Image(nsImage:logo).resizable().scaledToFit().frame(width:15,height:17)
                }
                Text("Firestone").font(FSFont.ui(12, weight:.medium)).foregroundStyle(theme.accent).padding(.leading,5)
                Spacer(minLength:0)
                if let actions {
                    control("ladybug.fill","反馈问题 · 在浏览器中打开 GitHub") {
                        NSWorkspace.shared.open(URL(string:"https://github.com/zrf2ny9fhy-hash/firestone/issues/new")!)
                    }
                    control("gearshape.fill","打开此牌表的设置",action:actions.settings)
                    control("minus","最小化",action:actions.minimize)
                    control("xmark","本局隐藏此牌表") { confirming = true }
                }
            }
        }
        .buttonStyle(.plain).foregroundStyle(theme.text)
        .padding(.horizontal,5).frame(height:24).background(theme.header)
    }
}

private struct TrackerGlobalEffectsBlock: View {
    let effects: [String]
    @State private var open = true
    var body: some View {
        VStack(spacing: 1) {
            Button { open.toggle() } label: {
                ZStack {
                    Text("Global effects (\(effects.count))").font(FSFont.ui(13)).foregroundStyle(TrackerColors.blue)
                    HStack { Spacer(); Image(systemName: open ? "chevron.down" : "chevron.up").font(.system(size: 9, weight: .bold)).foregroundStyle(TrackerColors.blue) }
                }.frame(height: 26).background(TrackerColors.panel)
            }.buttonStyle(.plain)
            if open {
                ForEach(Array(effects.enumerated()), id: \.offset) { i, effect in
                    Text(effect).font(FSFont.ui(12, weight: .medium)).foregroundStyle(Color(hex: 0xF4E8C1))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 9).frame(height: 22)
                        .background(i % 2 == 0 ? Color(hex: 0x6C7B33).opacity(0.7) : Color(hex: 0x207D93).opacity(0.55))
                }
            }
        }
    }
}

/// The four Argus portal spells all cost 0 and their Chinese names contain the ordinals
/// 第一 / 第二 / 第三 / 最后. Plain name sorting puts 第三 before 第二 (Unicode order),
/// which breaks the storyline sequence. Sort equal-cost cards by that sequence.
private func argusPortalChainPosition(_ name: String) -> Int {
    switch name {
    case "第一道阿古斯传送门": return 1
    case "第二道阿古斯传送门": return 2
    case "第三道阿古斯传送门": return 3
    case "最后一道阿古斯传送门": return 4
    default: return 0
    }
}
func trackerCardDisplayOrder(_ a: TrackerCardSeed, _ b: TrackerCardSeed) -> Bool {
    if a.cost != b.cost { return a.cost < b.cost }
    let ao = argusPortalChainPosition(a.name), bo = argusPortalChainPosition(b.name)
    if ao != bo { return ao < bo }
    if a.name != b.name { return a.name < b.name }
    // Same card can appear twice with different markers (e.g. a generated 火焰试炼
    // with the gift badge). Tie-break deterministically or their relative order
    // shuffles with Dictionary iteration and the gift badge appears to alternate.
    let am = a.marker ?? "", bm = b.marker ?? ""
    if am != bm { return am < bm }
    return a.count < b.count
}

struct TrackerZoneBlock: View {
    @Environment(\.trackerTheme) private var theme
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    let zone: TrackerZoneSeed
    let highlightedNames: Set<String>
    let focusRowKey: String?
    let onHover: (String, String, Bool) -> Void
    let onTap: (String, String) -> Void
    @State private var open = true

    var body: some View {
        VStack(spacing: theme.rowGap) {
            Button { open.toggle() } label: {
                if theme == .arena {
                    HStack(spacing:5) {
                        Text(["Deck":"牌库中","Hand":"手牌中"][zone.id] ?? zone.label)
                        if zone.showsTotal { Text(String(zone.total)).monospacedDigit() }
                        Image(systemName:open ? "chevron.down" : "chevron.up").font(.system(size:9))
                        Spacer(minLength:0)
                    }.font(FSFont.ui(13,weight:.semibold)).foregroundStyle(theme.text)
                    .padding(.leading,3).frame(height:theme.headingHeight).contentShape(Rectangle())
                } else {
                ZStack {
                    Text(zone.showsTotal ? "\(zone.label) (\(zone.total))" : zone.label)
                        .font(FSFont.ui(14)).foregroundStyle(theme.accent)
                    HStack { Spacer(); Image(systemName: open ? "chevron.down" : "chevron.up").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.accent) }
                }.frame(height: theme.headingHeight).background(theme.panel)
                }
            }.buttonStyle(.plain)
            if open {
                ForEach(zone.cards) { card in
                    let rowKey = "\(zone.id)|\(card.id)"
                    let focused = focusRowKey == rowKey
                    let isHighlighted = highlightedNames.contains(card.name.lowercased())
                    TrackerCardRowView(card: card, ref: card.cardID.flatMap { OfficialCardCatalog.shared.reference($0) } ?? refLib.card(named: card.name), rowKey: rowKey,
                                      highlighted: isHighlighted, focused: focused,
                                      shaded: zone.shaded || card.used == true, onHover: onHover, onTap: onTap)
                        .background {
                            if focused {
                                GeometryReader { geo in
                                    Color.clear.preference(key: TrackerActiveRowMidYKey.self,
                                                           value: geo.frame(in: .named("trackerBattle")).midY)
                                }
                            }
                        }
                        .zIndex(focused ? 9 : isHighlighted ? 2 : 0)
                }
            }
        }
    }
}

private struct TrackerCardRowView: View {
    @Environment(\.trackerTheme) private var theme
    let card: TrackerCardSeed
    let ref: RefCard?
    let rowKey: String
    let highlighted: Bool
    let focused: Bool
    let shaded: Bool
    let onHover: (String, String, Bool) -> Void
    let onTap: (String, String) -> Void

    private var isLegendary: Bool { (ref?.rarity ?? "").lowercased() == "legendary" }
    var body: some View {
        ZStack(alignment: .trailing) {
            if card.name == "Unknown card" && theme == .arena && rowKey.hasPrefix("Deck|") {
                Text("\(card.count) 张未知卡牌").font(FSFont.ui(13)).foregroundStyle(theme.text)
                    .frame(maxWidth:.infinity,minHeight:theme.rowHeight,alignment:.leading).padding(.leading,3)
            } else if card.name == "Unknown card" {
                unknownRow
            } else {
                FirestoneDeckCardRow(artID: card.cardID ?? ref?.id, cost: card.cost, name: card.name + (card.originLabel.map { " · " + $0 } ?? ""), count: card.count,
                                     isLegendary: isLegendary, rarity: ref?.rarity, height: theme.rowHeight, tintName: SettingsCenterBackend.shared.flag("overlayShowRarityColors",false),
                                     highlighted: highlighted, onHoverChange: { inside in onHover(rowKey, card.name, inside) },
                                     forceHover: focused, marker:card.mark)
            }
        }
        .opacity(shaded ? 0.56 : 1)
        .contentShape(Rectangle())
        .onTapGesture { onTap(rowKey, card.name) }
    }

    private var unknownRow: some View {
        HStack(spacing: 0) {
            Text("?").font(FSFont.ui(15, weight: .bold)).foregroundStyle(theme.accent)
                .frame(width: theme == .arena ? 26 : 30, height: theme.rowHeight).background(theme == .arena ? Color.gray : Color(hex: 0x303352))
            Text("未知卡牌").font(FSFont.ui(13, weight: .medium)).foregroundStyle(theme == .arena ? theme.text : FS.accent)
                .padding(.leading, 10)
            Spacer()
            if card.count > 1 {
                if theme == .arena { Text("×\(card.count)").font(FSFont.ui(12,weight:.bold)).foregroundStyle(theme.text) }
                else { FirestoneDeckBadge { Text("\(card.count)").font(FSFont.ui(15, weight: .bold)).foregroundStyle(theme.accent) } }
            }
        }
        .frame(height: 26).background(theme == .arena ? theme.rate : Color(hex: 0x141931))
    }
}

struct TrackerCardDetailOverlay: View {
    let name: String
    let cardID: String
    let tokenIDs: [String]

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            if !tokenIDs.isEmpty {
                // Related / derived cards: slightly smaller, right next to the main card,
                // with only a small soft gradient shadow around them (no framed panel).
                HStack(alignment: .top, spacing: 6) {
                    ForEach(tokenIDs, id: \.self) { id in
                        HearthstoneCardRender(cardID: id, size: "512x").frame(width: 158)
                            .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 1)
                            .shadow(color: .black.opacity(0.28), radius: 6, x: 0, y: 2)
                    }
                }
            }
            HearthstoneCardRender(cardID: cardID, size: "512x")
                .frame(width: 264)
                .shadow(color: .black.opacity(0.62), radius: 6, x: 0, y: 2)
                .shadow(color: FS.accent.opacity(0.12), radius: 3)
        }
        .padding(4)
    }
}

// MARK: - Tracker widgets

/// Restored two-column list panel for LONG-LASTING global-effect cards
/// (start of game / hero power / battlecry lasting for the whole game).
/// The number widgets live separately as round circles above.
struct TrackerGlobalEffectPanel: View {
    var useWindowDrag = false
    let effects: TrackerGlobalEffectsSeed
    @State private var expanded = true
    @State private var expandedHeight: CGFloat = 0
    @State private var drag = CGSize.zero

    var body: some View {
        VStack(spacing: 5) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Text("Counters").font(FSFont.ui(14)).foregroundStyle(TrackerColors.blue)
                    Image(systemName: expanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(TrackerColors.blue)
                    Spacer(minLength: 0)
                }
            }.buttonStyle(.plain)

            if expanded {
                HStack(alignment: .top, spacing: 8) {
                    column(effects.player, isPlayer: true)
                    column(effects.opponent, isPlayer: false)
                }
            }
        }
        .padding(.horizontal, 7).padding(.vertical, 6).frame(width: 270)
        .background(GeometryReader { g in
            Color.clear.preference(key: TrackerGlobalEffectsHeightKey.self,
                                   value: expanded ? g.size.height : 0)
        })
        .background(Color(hex: 0x07081C).opacity(0.95), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(hex: 0x263056), lineWidth: 1))
        // Bottom-anchored widget bar: reserve the expanded height after collapse and
        // align the visible panel to the top so the panel collapses UPWARD (top fixed).
        .frame(height: expandedHeight > 0 ? expandedHeight : nil, alignment: .top)
        .onPreferenceChange(TrackerGlobalEffectsHeightKey.self) { h in
            if h > 0 && expanded { expandedHeight = h }
        }
        .task {
            guard CommandLine.arguments.contains("--tracker-globals-collapsed") else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            expanded = false
        }
        .trackerDraggable(offset: useWindowDrag ? .constant(.zero) : $drag)
    }

    @ViewBuilder private func column(_ items: [TrackerGlobalEffectCardSeed], isPlayer: Bool) -> some View {
        VStack(spacing: 4) {
            Text(isPlayer ? "Player" : "Opponent")
                .font(FSFont.ui(13, weight: .semibold))
                .foregroundStyle(isPlayer ? TrackerColors.win : TrackerColors.loss)
                .frame(maxWidth: .infinity, alignment: .center)
            ForEach(items) { e in
                effectRow(e, isPlayer: isPlayer)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func effectRow(_ e: TrackerGlobalEffectCardSeed, isPlayer: Bool) -> some View {
        HStack(spacing: 4) {
            BGRoundArt(size: 32) { CardArtView(cardID: e.cardID, height: 32) }
                .overlay(Circle().stroke(Color(hex: 0xD8B25A).opacity(0.9), lineWidth: 1))
            VStack(alignment: .leading, spacing: 0) {
                Text(e.label).font(FSFont.ui(9.5, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.52)
                if let effect = e.effect, !effect.isEmpty {
                    Text(effect).font(FSFont.ui(8)).foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1).minimumScaleFactor(0.55)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 3).frame(height: 34)
        .background(isPlayer ? Color(hex: 0x174B2A) : Color(hex: 0x551A2A), in: RoundedRectangle(cornerRadius: 6))
        .help(e.tooltip ?? e.label)
    }
}

/// All known / triggered counters as independent round widgets (same scale as the
/// board-attack widget). Only entries present in the local state exist: unknown counters
/// (not in deck, not revealed, not triggered) are absent from the arrays and thus hidden.
struct TrackerKnownCountersCluster: View {
    let counters: TrackerCountersSeed

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if !counters.player.isEmpty { side(counters.player, isPlayer: true) }
            if !counters.opponent.isEmpty { side(counters.opponent, isPlayer: false) }
        }
    }

    @ViewBuilder private func side(_ items: [TrackerCounterSeed], isPlayer: Bool) -> some View {
        VStack(spacing: 4) {
            Text(isPlayer ? "Player" : "Opponent")
                .font(FSFont.ui(11, weight: .semibold))
                .foregroundStyle(isPlayer ? TrackerColors.win : TrackerColors.loss)
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(58), spacing: 6), count: min(5, max(1, items.count))),
                      alignment: .leading, spacing: 6) {
                ForEach(items) { c in
                    TrackerKnownCounterWidget(counter: c, isPlayer: isPlayer)
                }
            }
        }
    }
}

/// One independently draggable round counter widget:
/// big circle = card art (or fixed icon for fatigue / gold skull for corpses),
/// top small bubble = current value.
struct TrackerKnownCounterWidget: View {
    var useWindowDrag = false
    let counter: TrackerCounterSeed
    let isPlayer: Bool
    @State private var drag = CGSize.zero

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if counter.icon == "fatigue", let image = TrackerFixedIcons.fatigue {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                        .frame(width: 58, height: 58)
                } else if counter.icon == "dig" {
                Circle().fill(Color(hex: 0x2A2544)).frame(width:58,height:58)
                    .overlay(Image(systemName:"hammer.fill").foregroundStyle(FS.accent))
            } else if counter.icon == "skull" {
                    Circle().fill(Color(hex: 0x2A2544))
                        .frame(width: 58, height: 58)
                        .overlay(TrackerSkullGlyph().frame(width: 36, height: 36))
                } else if let icon = counter.icon, icon.hasPrefix("sf.") {
                    Circle().fill(Color(hex:0x2A2750)).frame(width:58,height:58)
                        .overlay(Image(systemName:String(icon.dropFirst(3))).font(.system(size:21)).foregroundStyle(TrackerColors.blue))
                } else if let cardID = counter.cardID {
                    BGRoundArt(size: 58) { CardArtView(cardID: cardID, height: 58) }
                } else {
                    Circle().fill(Color(hex: 0x2A2750)).frame(width: 58, height: 58)
                        .overlay(Image(systemName: "questionmark").foregroundStyle(TrackerColors.blue))
                }
            }
            .frame(width: 58, height: 58)
            .clipShape(Circle())
            .overlay(Circle().stroke(isPlayer ? Color(hex: 0x8CE89B) : Color(hex: 0xFF8B8B), lineWidth: 2))
            .padding(.top, 8)

            ZStack {
                Circle().fill(Color(hex: 0xAEB6D2)).frame(width: 32, height: 32)
                Text(counter.value)
                    .font(FSFont.ui(13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Color(hex: 0x1B1E2D))
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: 27)
            }
        }
        .frame(width: 58, height: 68)
        .contentShape(TrackerCounterHitShape())
        .help((counter.label.isEmpty ? "" : counter.label + ": ") + (counter.tooltip ?? counter.value))
        .trackerDraggable(offset: useWindowDrag ? .constant(.zero) : $drag)
    }
}

struct TrackerTimerPanel: View {
    let timer: TrackerTimerSeed
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("第\(timer.roundNumber)回合").font(FSFont.ui(13, weight: .semibold)).foregroundStyle(TrackerColors.blue)
                }
                Spacer(minLength: 0)
                if SettingsCenterBackend.shared.flag("showTurnTimerMatchLength",false) {
                    Text(timer.turnTime).font(FSFont.ui(13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                }
            }
            .help("One round = first player's personal turn + second player's personal turn. Individual turn \(timer.turn) is in round \(timer.roundNumber).")
            HStack {
                Text(timer.playerName).frame(width: 100, alignment: .leading).foregroundStyle(.white)
                Text(timer.opponentName).frame(width: 110, alignment: .trailing).foregroundStyle(.white).lineLimit(1)
            }.font(FSFont.ui(12, weight: .medium))
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(timer.playerTurnTime).font(FSFont.ui(13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                    if let progress = timer.playerTurnProgress { timerProgressLine(progress) }
                    else { Color.clear.frame(height: 3) }
                    Text(timer.playerTotalTime).font(FSFont.ui(12, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(timer.opponentTurnTime).font(FSFont.ui(13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                    if let progress = timer.opponentTurnProgress { timerProgressLine(progress, trailing: true) }
                    else { Color.clear.frame(height: 3) }
                    Text(timer.opponentTotalTime).font(FSFont.ui(12, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }.frame(width: 212)
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(width: 235)
        .background(Color(hex: 0x11142F).opacity(0.95), in: RoundedRectangle(cornerRadius: 9))
        .shadow(color: .black.opacity(0.6), radius: 6)
    }

    /// Only the active side has a line: starts empty at the beginning of that turn.
    /// Our turn grows left-to-right; the opponent's turn mirrors it, growing right-to-left.
    private func timerProgressLine(_ progress:Double, trailing:Bool = false) -> some View {
        GeometryReader { g in
            ZStack(alignment: trailing ? .trailing : .leading) {
                Capsule().fill(Color.white.opacity(0.2)).frame(height: 2)
                Capsule().fill(Color(hex: 0xF7A633)).frame(width: max(2, g.size.width * progress), height: 2)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: trailing ? .trailing : .leading)
        }.frame(height: 3)
    }
}

/// Open-circle hit region for the small round counter widgets. The gesture/frame alone is a
/// 58×68 rectangle whose four transparent corners steal clicks from whatever is underneath.
/// This union matches exactly the visible main circle plus the top value bubble.
struct TrackerCounterHitShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: 0, y: 8, width: 58, height: 58))
        p.addEllipse(in: CGRect(x: 13, y: 0, width: 32, height: 32))
        return p
    }
}

/// Same idea for the per-side board-attack circle (58×58 at y=12 + 30pt dagger badge at top).
struct TrackerAttackHitShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: 0, y: 12, width: 58, height: 58))
        p.addEllipse(in: CGRect(x: 14, y: 0, width: 30, height: 30))
        return p
    }
}

struct TrackerBoardAttackWidget: View {
    let value: Int
    var side = ""

    var body: some View {
        ZStack(alignment: .top) {
            // Reference 05: big dark circle carries the count...
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x302380), Color(hex: 0x18182B)], center:.center, startRadius:0, endRadius:29))
                .frame(width: 58, height: 58)
                .overlay(Circle().strokeBorder(Color(hex: 0x9FB6D7), lineWidth: 3.4))
                .overlay(
                    Text("\(value)").font(FSFont.ui(20, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.65)
                        .frame(width:46).offset(y:5)
                )
                .padding(.top, 12)
            // ...and the little light badge on top carries the dagger.
            ZStack {
                Circle().fill(Color(hex: 0x9FB6D7)).frame(width: 30, height: 30)
                if let attackImage = TrackerFixedIcons.attack {
                    Image(nsImage: attackImage).resizable().interpolation(.high).frame(width: 18, height: 18)
                } else {
                    DaggerGlyph().frame(width: 18, height: 18)
                }
            }
        }
        .frame(width: 58, height: 70)
        .contentShape(TrackerAttackHitShape())
        .help("\(side)场攻 \(value) · 拖动移动，双击复位")
    }
}

/// Two per-side board-attack circles placed symmetrically around the End Turn area.
private struct TrackerAttackPair: View {
    let opponentAttack: Int
    let playerAttack: Int
    @Binding var opponentDrag: CGSize
    @Binding var playerDrag: CGSize

    var body: some View {
        VStack(spacing: 6) {
            TrackerBoardAttackWidget(value: opponentAttack)
                .trackerDraggable(offset: $opponentDrag)
                .help("Opponent board attack: minion attack sum + equipped weapon attack")
            Text("End Turn")
                .font(FSFont.ui(11, weight: .bold))
                .foregroundStyle(Color(hex: 0xF7D87A))
                .frame(width: 84, height: 24)
                .background(Color(hex: 0x171326).opacity(0.75), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0xC5A252).opacity(0.6), lineWidth: 1))
            TrackerBoardAttackWidget(value: playerAttack)
                .trackerDraggable(offset: $playerDrag)
                .help("Your board attack: minion attack sum + your equipped weapon attack")
        }
        .frame(width: 92)
    }
}

/// Small diagonal dagger (match Firestone’s board-attack badge): blade + crossguard + pommel.
private struct DaggerGlyph: View {
    private let ink = Color(hex: 0x262735)
    var body: some View {
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 4.9, y: 13.1))
                p.addLine(to: CGPoint(x: 14.0, y: 4.0))
            }.stroke(ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            Path { p in
                p.move(to: CGPoint(x: 3.5, y: 11.8))
                p.addLine(to: CGPoint(x: 7.3, y: 15.6))
            }.stroke(ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            Circle().fill(ink).frame(width: 2.6, height: 2.6).offset(x: -4.5, y: 4.4)
        }.frame(width: 18, height: 18)
    }
}

struct TrackerSkullGlyph: View {
    var body: some View {
        ZStack {
            // skull crown
            Ellipse().fill(FS.accent).frame(width: 14, height: 12.5).offset(y: -1.5)
            // jaw
            RoundedRectangle(cornerRadius: 2.4).fill(FS.accent).frame(width: 8.5, height: 6.5).offset(y: 4.1)
            // eye sockets
            HStack(spacing: 3.4) {
                Ellipse().fill(Color(hex: 0x131010)).frame(width: 3.4, height: 4.4)
                Ellipse().fill(Color(hex: 0x131010)).frame(width: 3.4, height: 4.4)
            }.offset(y: -1.2)
            // nose
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 2.5, y: 3.2))
                p.addLine(to: CGPoint(x: -2.5, y: 3.2))
                p.closeSubpath()
            }.fill(Color(hex: 0x131010)).frame(width: 5, height: 3.5).offset(y: 2.1)
            // teeth gaps
            HStack(spacing: 1.5) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 0.5).fill(Color(hex: 0x131010)).frame(width: 1.0, height: 3.6)
                }
            }.offset(y: 5.1)
        }
        .frame(width: 18, height: 18)
    }
}

/// Fixed assets from Firestone: attack.svg (board attack badge) and FATIGUE.jpg.
@MainActor
enum TrackerFixedIcons {
    private static let images: [String: NSImage] = {
        var result: [String: NSImage] = [:]
        let fm = FileManager.default
        for root in FSResources.roots {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where url.deletingLastPathComponent().lastPathComponent == "TrackerIcons" {
                if let image = NSImage(contentsOf: url) { result[url.lastPathComponent.lowercased()] = image }
            }
        }
        return result
    }()

    static var attack: NSImage? { images["attack.svg"] }
    static var fatigue: NSImage? { images["fatigue.jpg"] }
}


// MARK: - Freely draggable overlay widgets (both axes)

private struct TrackerFreeDrag: ViewModifier {
    @Binding var offset: CGSize
    var xRange: ClosedRange<CGFloat> = -700...700
    var yRange: ClosedRange<CGFloat> = -560...560
    var onEnd: (() -> Void)? = nil
    @State private var startOffset: CGSize?

    func body(content: Content) -> some View {
        content
            .offset(offset)
            .simultaneousGesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        if startOffset == nil { startOffset = offset }
                        let start = startOffset ?? offset
                        let x = min(max(start.width + value.translation.width, xRange.lowerBound), xRange.upperBound)
                        let y = min(max(start.height + value.translation.height, yRange.lowerBound), yRange.upperBound)
                        offset = CGSize(width: x, height: y)
                    }
                    .onEnded { _ in startOffset = nil; onEnd?() }
            )
    }
}

private extension View {
    func trackerDraggable(offset: Binding<CGSize>, onEnd: (() -> Void)? = nil) -> some View {
        modifier(TrackerFreeDrag(offset: offset, onEnd: onEnd))
    }
}


/// Full deck list retrieved from MyDecks for the deck selected for the Tracker.
/// Also states the recognized mode/rank and the local-DB row written before battle.
private struct TrackerDeckListSheet: View {
    @Environment(\.dismiss) private var dismiss
    let deck: DeckSummary
    let record: TrackerStatRecord?

    private var sortedCards: [DeckCard] {
        deck.cards.sorted { ($0.cost, $0.name) < ($1.cost, $1.name) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Deck list · \(deck.deckName)").font(FSFont.ui(22, weight: .bold)).foregroundStyle(FS.accent)
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(.plain).foregroundStyle(FS.textDim)
            }
            Text("\(deck.heroClass) · \(deck.format) · \(deck.rankLabel) · \(deck.cards.count) types / \(deck.cards.reduce(0) { $0 + $1.count }) cards")
                .font(FSFont.ui(13, weight: .semibold)).foregroundStyle(TrackerColors.blue)
            if let record {
                Text("Recognized and synced to local DB before battle: \(record.mode) · \(record.rank) · \(record.wins)W / \(record.losses)L · \(record.winRateLabel)")
                    .font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.textBright)
            } else {
                Text("No local DB recognition record yet.").font(FSFont.ui(12)).foregroundStyle(FS.loss)
            }
            Divider().overlay(Color.white.opacity(0.15))
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 4) {
                    ForEach(sortedCards) { card in
                        HStack(spacing: 6) {
                            Text("\(card.cost)").font(FSFont.ui(12, weight: .bold)).monospacedDigit()
                                .foregroundStyle(TrackerColors.blue).frame(width: 20, alignment: .trailing)
                            Text(card.name).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.textBright).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("×\(card.count)").font(FSFont.ui(11, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textDim)
                        }.padding(.horizontal, 6).frame(height: 25)
                    }
                }
                .padding(.top, 4)
            }
            Text("Source: MyDecks decklist retrieved at deck selection; this same card list feeds the tracker's zone state.")
                .font(FSFont.ui(10)).foregroundStyle(FS.textDim)
        }
        .padding(18)
        .frame(width: 620, height: 600)
        .background(Color(hex: 0x0B0D24))
    }
}
