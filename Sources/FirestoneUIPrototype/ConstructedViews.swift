import AppKit
import SwiftUI

struct ConstructedDecksView: View {
    @EnvironmentObject private var backend: ConstructedBackend
    @State private var selectedDeck: DeckSummary?
    @State private var region = "所有地区"
    @State private var heroClass = "所有职业"
    @State private var sortBy = "按最近使用排序"
    @State private var replayFilter = "所有回放"
    @AppStorage("decks.useClassIcons") private var useClassIcons = false

    var body: some View {
        if let selectedDeck {
            DeckDetailView(deck: backend.decks.first(where:{ $0.id == selectedDeck.id }) ?? selectedDeck) { self.selectedDeck = nil }
        } else {
            decksPage
        }
    }

    private var decksPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            filters.zIndex(100)
            if backend.isLoading {
                VStack(spacing: 10) { ProgressView(); Text("正在加载套牌…").foregroundStyle(FS.textDim) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = backend.loadError {
                VStack(spacing: 10) {
                    Text(error).foregroundStyle(FS.loss)
                    Button("重试") { Task { await backend.reload() } }.tint(FS.accentDeep)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shownDecks.isEmpty {
                ModeEmptyState(arena:false,subtitle:"开始传统对战天梯以开启记录，或调整筛选条件",deck:true)
            } else {
                FSPageScroll {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135, maximum: 155), spacing: 10)], alignment:.leading, spacing: 10) {
                        ForEach(shownDecks) { deck in
                            Button { selectedDeck = deck } label: { DeckSummaryCard(deck: deck, useClassIcon: useClassIcons) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .task {
            await backend.loadIfNeeded()
            if selectedDeck == nil, let i = CommandLine.arguments.firstIndex(of: "--deck-id"),
               CommandLine.arguments.indices.contains(i + 1) {
                selectedDeck = backend.decks.first { $0.id == CommandLine.arguments[i + 1] }
            }
        }
    }

    private var shownDecks: [DeckSummary] {
        applyMyDeckFilters(backend.filteredDecks, heroClass: heroClass, sortBy: sortBy, replayFilter: replayFilter)
    }

    private var filters: some View {
        GeometryReader { geo in
            let u = min(170,(geo.size.width-48)/5)
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:12) {
                    FSFilterMenu(selection:$region, options:["所有地区"],width:u)
                        .disabled(true).help("本机对局未提供服务器地区")
                    FSFilterMenu(selection:$backend.formatFilter,options:backend.formatOptions,width:u)
                    FSFilterMenu(selection:$backend.timeFilter,options:backend.timeOptions,width:u)
                    FSFilterMenu(selection:$backend.rankFilter,options:backend.rankOptions,width:u)
                    FSFilterMenu(selection:$sortBy,options:["按最近使用排序","按胜率排序","按对局数排序"],width:u)
                }.zIndex(3)
                HStack(spacing:12) {
                    HStack(spacing:6) {
                        Image(systemName:"magnifyingglass")
                        TextField("搜索套牌…",text:$backend.query).textFieldStyle(.plain)
                        if !backend.query.isEmpty {
                            Button { backend.query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal,9).frame(width:u,height:30)
                     .background(Color.white.opacity(0.08)).border(FS.lineStrong)
                    FSFilterMenu(selection:$heroClass,options:["所有职业","死亡骑士","恶魔猎手","德鲁伊","猎人","法师","圣骑士","牧师","潜行者","萨满祭司","术士","战士"],width:u)
                    Toggle("使用职业图标",isOn:$useClassIcons).toggleStyle(FirestoneSwitch(tint:FS.text))
                    Menu {
                        Picker("回放",selection:$replayFilter) {
                            ForEach(["所有回放","有回放","无回放"],id:\.self) { Text($0).tag($0) }
                        }
                    } label: { Image(systemName:"line.3.horizontal.decrease.circle").foregroundStyle(replayFilter == "所有回放" ? FS.text : FS.accent) }
                      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(replayFilter)
                }.font(FSFont.ui(13)).foregroundStyle(FS.text).zIndex(2)
            }
        }.frame(height:70).zIndex(100)
    }
}

private struct DeckSummaryCard: View {
    @EnvironmentObject private var backend: ConstructedBackend
    let deck: DeckSummary
    var useClassIcon = false

    var body: some View {
        VStack(spacing: 2) {
            Text(deck.deckName)
                .font(FSFont.ui(15, weight: .semibold)).foregroundStyle(FS.accent)
                .lineLimit(2).minimumScaleFactor(0.75).frame(height:34)
            Group {
                if useClassIcon, let crest = ClassCrestStore.image(deck.heroClass) {
                    Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: 96, height: 96)
                } else if let portrait = HeroPortraitStore.image(deck.heroClass) {
                    Image(nsImage: portrait).resizable().interpolation(.high).scaledToFit()
                        .frame(width: 96, height: 96)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 30)
                            .fill(LinearGradient(colors: [classTint(deck.heroClass), FS.surfaceRaised, FS.background], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 96, height: 96)
                            .overlay(RoundedRectangle(cornerRadius: 30).stroke(FS.accent.opacity(0.55), lineWidth: 2))
                        Image(systemName: classSymbol(deck.heroClass))
                            .font(FSFont.ui(34, weight: .semibold))
                            .foregroundStyle(FS.textBright.opacity(0.9))
                    }
                }
            }
            .padding(.top, 2)
            let stats = backend.statTotals(for: deck)
            Text(stats.map { "\($0.games) 场对局" } ?? "暂无对局").font(FSFont.ui(12)).foregroundStyle(FS.text)
            Text("胜率 " + (stats?.winRateLabel ?? "—")).font(FSFont.ui(12)).foregroundStyle((stats?.winRate ?? 0) >= 50 ? FS.win : FS.loss)
            Text(deck.format+" · "+deck.rankLabel).font(FSFont.ui(11)).foregroundStyle(FS.text)
            Text("最近使用 " + deck.usedLabel).lineLimit(1).minimumScaleFactor(0.7).font(FSFont.ui(11)).foregroundStyle(FS.textDim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12).padding(.horizontal, 8)
        .background(FS.surface.opacity(0.36), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(FS.line.opacity(0.45), lineWidth: 1))
    }

    private func classTint(_ heroClass: String) -> Color {
        switch heroClass {
        case "Mage": Color(hex: 0x3a6fa8)
        case "Warlock": Color(hex: 0x69365f)
        case "Druid": Color(hex: 0x605222)
        case "Priest": Color(hex: 0x777b8a)
        case "Death Knight": Color(hex: 0x3a5665)
        case "Paladin": Color(hex: 0x7f612d)
        case "Shaman": Color(hex: 0x2c6170)
        case "Warrior": Color(hex: 0x7a4731)
        case "Hunter": Color(hex: 0x3c6936)
        default: Color(hex: 0x624a4a)
        }
    }

    private func classSymbol(_ heroClass: String) -> String {
        switch heroClass {
        case "Mage": "flame.fill"
        case "Warlock": "eye.fill"
        case "Druid": "leaf.fill"
        case "Priest": "cross.fill"
        case "Death Knight": "snowflake"
        case "Paladin": "sun.max.fill"
        case "Shaman": "bolt.fill"
        case "Warrior": "shield.fill"
        case "Hunter": "scope"
        default: "circle.hexagongrid.fill"
        }
    }
}

private struct DeckMatchupSample: Identifiable {
    let name: String
    let total: Int
    let win: String
    let play: String
    let coin: String
    var id: String { name }
}

private struct DeckDetailView: View {
    @EnvironmentObject private var backend: ConstructedBackend
    let deck: DeckSummary
    let onBack: () -> Void
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    @EnvironmentObject private var store: PrototypeStore
    @State private var timeFilter = "All time"
    @State private var rankFilter = "All ranks"
    @State private var showAsPercent = false
    @State private var useClassIcons = false
    @State private var hoveredCard: RefCard?
    @State private var pinnedCard: RefCard?

    @ObservedObject private var history = LocalHistory.shared
    @State private var openReplay: DeckReplay?
    private var games:[LocalGame] {
        history.games.filter { $0.matches(format:backend.formatFilter,time:timeFilter,rank:rankFilter,deckID:deck.id) }
    }
    private var deckMatchupSamples:[DeckMatchupSample] {
        func percent(_ rows:[LocalGame]) -> String {
            let t = rows.totals
            return t.games == 0 ? "–" : String(format:"%.0f%%",t.winRate)
        }
        return Dictionary(grouping:games,by:{$0.opponent}).map { name, group in
            DeckMatchupSample(name:name,total:group.count,win:percent(group),play:percent(group.filter { $0.first == true }),
                              coin:percent(group.filter { $0.first == false }))
        }.sorted { $0.name < $1.name }
    }
    private var best:[String] {
        deckMatchupSamples.filter { $0.win != "–" }.sorted {
            (Int($0.win.dropLast()) ?? 0) > (Int($1.win.dropLast()) ?? 0)
        }.prefix(3).map(\.name)
    }
    private var breakdownRows: [DeckMatchupSample] { deckMatchupSamples.filter { $0.total > 0 } }
    private var manaCurve:[Int] {
        var bins = Array(repeating:0,count:8)
        for c in deck.cards { bins[min(7,max(0,c.cost))] += c.count }
        return bins
    }

    var body: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 10) {
                header
                HStack(spacing: 8) {
                    FSFilterMenu(selection: $timeFilter, options: ["All time", "Past 7 days", "Past 30 days"], width: 124)
                    FSFilterMenu(selection: $rankFilter, options: LocalGame.ranks, width: 124)
                    Image(systemName: "questionmark.circle").font(.system(size: 15)).foregroundStyle(FS.accent)
                    Spacer()
                }
.zIndex(100)
                HStack(alignment: .top, spacing: 14) {
                    leftColumn
                    rightColumn.frame(width: 300)
                }
                bottomBar
            }
            .padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 24)
        }
        .overlay {
            if pinnedCard != nil {
                Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture {
                    pinnedCard = nil
                    hoveredCard = nil
                }
            }
        }
        .task {
            await refLib.loadIfNeeded()
            while !refLib.isLoaded { try? await Task.sleep(nanoseconds: 50_000_000) }
            if let i = CommandLine.arguments.firstIndex(of: "--hover-deck-card"), CommandLine.arguments.indices.contains(i + 1) {
                pinnedCard = refLib.card(named: CommandLine.arguments[i + 1])
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left").font(.system(size: 22, weight: .semibold)).foregroundStyle(FS.accent)
            }.buttonStyle(.plain).help("Back to My Decks")
            Text(deck.deckName).font(FSFont.ui(27, weight: .semibold)).foregroundStyle(FS.accent)
            Text(deck.heroClass + " · " + deck.format + " · " + deck.rankLabel).font(FSFont.ui(13)).foregroundStyle(FS.textDim)
            Spacer()
        }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                statBox("Total time played", "\(games.reduce(0){ $0+($1.duration ?? 0) } / 60) min")
                statBox("Turns to win", games.averageTurns(true))
                statBox("Turns to lose", games.averageTurns(false))
            }
            HStack(alignment: .top, spacing: 12) {
                opponentBreakdown.frame(width: 252)
                winrateMatrix
                deckListPanel.frame(width: 246)
            }
        }
    }

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            overallPanel
            replaysPanel
        }
    }

    private func statBox(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(FSFont.ui(12, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(FSFont.ui(17, weight: .bold)).monospacedDigit().foregroundStyle(FS.accent)
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 55, alignment: .leading)
        .background(FS.surface.opacity(0.34), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.65), lineWidth: 1))
    }

    private func classTint(_ name: String) -> Color {
        switch name {
        case "Death Knight": Color(hex: 0x66B7D4)
        case "Druid": Color(hex: 0xA3816A)
        case "Hunter": Color(hex: 0x7FA63D)
        case "Mage": Color(hex: 0x3E8DFC)
        case "Paladin": Color(hex: 0xF0B63C)
        case "Priest": Color(hex: 0xD8D7EE)
        case "Rogue": Color(hex: 0x8B7E6B)
        case "Shaman": Color(hex: 0x4E6DC2)
        case "Warlock": Color(hex: 0x8B44B7)
        case "Warrior": Color(hex: 0xC74B40)
        case "Demon Hunter": Color(hex: 0x448C67)
        default: FS.accent
        }
    }

    private func classCrest(_ name: String, size: CGFloat) -> some View {
        Group {
            if let img = ClassCrestStore.image(name) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            } else {
                Circle().fill(classTint(name)).frame(width: size, height: size)
            }
        }
    }

    private func percentColor(_ s: String) -> Color {
        guard s.hasSuffix("%"), let value = Double(s.dropLast()) else { return FS.textDim }
        return value >= 50 ? FS.win : FS.loss
    }

    private var opponentBreakdown: some View {
        VStack(spacing: 8) {
            Text("Opponent class\nbreakdown").font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent).multilineTextAlignment(.center)
            DonutChart(values: breakdownRows.map { Double($0.total) }, colors: breakdownRows.map { classTint($0.name) })
                .frame(width: 182, height: 182)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 4) {
                ForEach(breakdownRows) { row in
                    HStack(spacing: 5) {
                        Circle().fill(classTint(row.name)).frame(width: 10, height: 10)
                        Text(row.name).font(FSFont.ui(11)).foregroundStyle(FS.text).lineLimit(1)
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    private var winrateMatrix: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: 28)
                Text("Total matches").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Win%").frame(width: 42, alignment: .trailing)
                Text("Win% Play").frame(width: 56, alignment: .trailing)
                Text("Win% Coin").frame(width: 58, alignment: .trailing)
            }.font(FSFont.ui(10)).foregroundStyle(FS.textDim)
            .frame(height: 22)
            ForEach(Array(deckMatchupSamples.enumerated()), id: \.element.id) { index, row in
                HStack(spacing: 0) {
                    classCrest(row.name, size: 21).frame(width: 28, alignment: .leading)
                    Text(showAsPercent ? String(format:"%.0f%%",Double(row.total)*100/Double(max(1,games.count))) : String(row.total)).frame(maxWidth: .infinity, alignment: .trailing)
                    Text(row.win).foregroundStyle(percentColor(row.win)).frame(width: 42, alignment: .trailing)
                    Text(row.play).foregroundStyle(percentColor(row.play)).frame(width: 56, alignment: .trailing)
                    Text(row.coin).foregroundStyle(percentColor(row.coin)).frame(width: 58, alignment: .trailing)
                }
                .font(FSFont.ui(11).monospacedDigit())
                .padding(.horizontal, 4).frame(height: 26)
                .background(index % 2 == 0 ? FS.surface.opacity(0.38) : FS.surface.opacity(0.14))
            }
            HStack(spacing: 0) {
                Text("Total").frame(width: 28, alignment: .leading)
                Text("14").frame(maxWidth: .infinity, alignment: .trailing)
                Text("57%").frame(width: 42, alignment: .trailing)
                Text("57%").frame(width: 56, alignment: .trailing)
                Text("57%").frame(width: 58, alignment: .trailing)
            }.font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.textBright)
            .padding(.horizontal, 4).frame(height: 26)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var deckListPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Spacer()
                Button {
                    guard deck.id.hasPrefix("live-"), !deck.id.hasPrefix("live-unassigned-") else { store.flash("暂无套牌代码"); return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(deck.id.dropFirst(5)),forType:.string)
                    store.flash("已复制套牌代码")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                        Text("Copy deck code")
                    }.font(FSFont.ui(11)).foregroundStyle(FS.accent)
                }.buttonStyle(.plain)
            }.frame(height: 20)
            if deck.cards.isEmpty {
                Text("No card list recorded.")
                    .font(FSFont.ui(13)).foregroundStyle(FS.textDim)
                    .padding(.vertical, 20)
            } else {
                // Show the whole deck at once: no inner ScrollView. 18 unique rows (30 cards)
                // = 18*26 + 17 spacing + 8 padding = 493pt, so all rows are visible.
                VStack(spacing: 1) {
                    ForEach(deck.cards) { card in
                        let ref = refLib.card(named: card.name)
                        FirestoneDeckCardRow(artID: FirestoneDeckArt.cardID(for: card.name, in: refLib),
                                             cost: card.cost, name: card.name, count: card.count,
                                             isLegendary: card.isLegendary, rarity: card.rarity, height: 26, highlighted: pinnedCard?.id == ref?.id, onHoverChange: { inside in
                            guard pinnedCard == nil else { return }
                            if inside { hoveredCard = ref }
                            else if hoveredCard?.id == ref?.id { hoveredCard = nil }
                        })
                        .onTapGesture {
                            guard let ref else { return }
                            if pinnedCard?.id == ref.id { pinnedCard = nil; hoveredCard = nil }
                            else { pinnedCard = ref; hoveredCard = ref }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
        }
        .overlay(alignment: .topLeading) {
            if let preview = pinnedCard ?? hoveredCard {
                HearthstoneCardRender(cardID: preview.id, size: "512x").frame(width: 260)
                    .padding(.top, deckPreviewTop(for: preview))
                    .offset(x: -280)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .shadow(radius: 20)
                    .zIndex(100)
            }
        }
        .zIndex(50)
    }

    private func deckPreviewTop(for card: RefCard) -> CGFloat {
        guard let index = deck.cards.firstIndex(where: { $0.name.caseInsensitiveCompare(card.name) == .orderedSame }) else { return 0 }
        let center = 28 + CGFloat(index) * 27 + 13
        return center - (260 * 776 / 512) / 2
    }

    private var overallPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Overall stats").font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.accent.opacity(0.65))
            HStack(alignment: .top, spacing: 8) {
                if let hero = HeroPortraitStore.image(deck.heroClass) {
                    Image(nsImage: hero).resizable().scaledToFill().frame(width: 58, height: 70)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.accent.opacity(0.6), lineWidth: 1))
                } else {
                    classCrest(deck.heroClass, size: 56)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(deck.deckName).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.accent)
                    HStack(spacing: 5) {
                        Image(systemName: "play.rectangle")
                        Text("Watch\nreplays").font(FSFont.ui(10)).lineSpacing(-2)
                    }.foregroundStyle(FS.text)
                }
                Spacer(minLength: 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Best against").font(FSFont.ui(11)).foregroundStyle(FS.accent)
                    HStack(spacing: 3) {
                        ForEach(best, id: \.self) { name in classCrest(name, size: 22) }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 16) {
                VStack(spacing: 2) {
                    Image(systemName: "crown.fill").foregroundStyle(FS.accent)
                    Text(String(format: "%.1f%%", games.totals.winRate)).font(FSFont.ui(22, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
                    Text("winrate").font(FSFont.ui(10)).foregroundStyle(FS.textDim)
                }
                VStack(spacing: 2) {
                    Image(systemName: "star.fill").foregroundStyle(FS.accent)
                    Text("\(games.count)").font(FSFont.ui(22, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
                    Text("games").font(FSFont.ui(10)).foregroundStyle(FS.textDim)
                }
                manaCurveChart.frame(maxWidth: .infinity)
            }.padding(.top, 3)
        }
        .padding(12)
        .background(FS.surface.opacity(0.44), in: RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.line.opacity(0.6), lineWidth: 1))
    }

    private var manaCurveChart: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(0..<8, id: \.self) { cost in
                let v = manaCurve[cost]
                VStack(spacing: 2) {
                    Text("\(v)").font(FSFont.ui(10, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright)
                    RoundedRectangle(cornerRadius: 1).fill(LinearGradient(colors: [FS.accent.opacity(0.9), FS.accent.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 7, height: CGFloat(max(2, v)) * 4.0)
                    Text(cost == 7 ? "7+" : "\(cost)").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
                }
            }
        }
    }

    private var replaysPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(games.count) replays").font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.accent)
                Spacer()
                Text("Use class icons").font(FSFont.ui(11)).foregroundStyle(FS.text)
                Toggle("", isOn: $useClassIcons).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            HStack(spacing: 3) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(games.map(\.replay).enumerated()), id: \.element.id) { index, replay in
                            Button { openReplay = replay } label: { replayRow(replay, index:index) }.buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(height: 228)
                FirestoneScrollLane(thumbFraction: 0.30)
            }.frame(height: 228)
        }
        .sheet(item:$openReplay) { replay in
            if let game = history.games.first(where:{ $0.id == replay.id }) {
                VStack(alignment:.leading) {
                    HStack { Text(game.deck.deckName + " · " + replay.date); Spacer(); Button("关闭") { openReplay = nil } }
                    ScrollView { LocalReplayView(game:game) }
                }.padding().frame(width:620,height:540).background(FS.background)
            }
        }
    }

    private func replayRow(_ replay: DeckReplay, index: Int) -> some View {
        let opp = replay.opponent
        let won = replay.result == "Win"
        return HStack(spacing: 5) {
            Rectangle().fill(won ? FS.win : FS.loss).frame(width: 2, height: 29)
            VStack(spacing: 0) {
                Image(systemName: won ? "crown.fill" : "xmark").font(.system(size: 8)).foregroundStyle(won ? FS.accent : FS.textDim)
                Text("\(replay.turn)").font(FSFont.ui(11, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
            }.frame(width: 22)
            if useClassIcons { classCrest(deck.heroClass, size: 21) } else { smallHero(deck.heroClass, size: 21) }
            Text("VS").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
            if useClassIcons { classCrest(opp, size: 21) } else { smallHero(opp, size: 21) }
            Text(replay.opponent).font(FSFont.ui(11)).foregroundStyle(FS.textBright).lineLimit(1)
            Spacer(minLength: 1)
            Circle().fill(FS.accent).frame(width: 15, height: 15).overlay(Image(systemName: "circle.fill").font(.system(size: 5)).foregroundStyle(FS.background))
            Image(systemName: "play.rectangle").font(.system(size: 14)).foregroundStyle(FS.textBright)
        }
        .padding(.horizontal, 2).frame(height: 32)
        .background(LinearGradient(colors: [FS.surface.opacity(0.42), (won ? FS.win : FS.loss).opacity(0.16)], startPoint: .leading, endPoint: .trailing))
    }

    private func smallHero(_ cls: String, size: CGFloat) -> some View {
        Group {
            if let img = HeroPortraitStore.image(cls) { Image(nsImage: img).resizable().scaledToFit().frame(width: size, height: size) }
            else { classCrest(cls, size: size) }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            Spacer()
            HStack(spacing: 6) {
                Text("Show as %").font(FSFont.ui(12)).foregroundStyle(FS.text)
                Toggle("", isOn: $showAsPercent).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            Button("Reset filters") { timeFilter = "All time"; rankFilter = "All ranks" }
                .buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.textBright)
                .padding(.horizontal, 20).frame(height: 30)
                .background(FS.surface.opacity(0.35)).overlay(Rectangle().stroke(FS.line.opacity(0.8), lineWidth: 1))
            Button("Back to decks") { onBack() }
                .buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.loss)
                .padding(.horizontal, 20).frame(height: 30)
                .background(FS.surface.opacity(0.35)).overlay(Rectangle().stroke(FS.loss.opacity(0.8), lineWidth: 1))
        }
        .padding(.top, 4)
    }
}

private struct FirestoneScrollLane: View {
    var thumbFraction: CGFloat = 0.30

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Rectangle().fill(Color(hex: 0x3f2444)).frame(width: 4)
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xb53191))
                    .frame(width: 5, height: max(18, geo.size.height * thumbFraction))
                    .padding(.top, 2)
            }
            .frame(width: 6, alignment: .center)
        }
        .frame(width: 6)
    }
}

private struct DonutChart: View {
    let values: [Double]
    let colors: [Color]

    var body: some View {
        Canvas { context, size in
            let total = values.reduce(0, +)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * 0.43
            guard total > 0 else { return }
            var start = Angle.degrees(-90)
            for i in values.indices {
                let end = Angle.degrees(start.degrees + values[i] / total * 360)
                var path = Path()
                path.move(to: center)
                path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
                path.closeSubpath()
                context.fill(path, with: .color(colors[i % colors.count]))
                start = end
            }
            let hole = Path(ellipseIn: CGRect(x: center.x - radius * 0.52, y: center.y - radius * 0.52,
                                              width: radius * 1.04, height: radius * 1.04))
            context.fill(hole, with: .color(FS.background))
        }
    }
}


enum HeroPortraitStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL?) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" && url.deletingLastPathComponent().lastPathComponent == "HeroPortraits" {
                result[url.deletingPathExtension().lastPathComponent.lowercased()] = url
            }
        }
        collect(from: Bundle.main.resourceURL)
        FSResources.roots.forEach { collect(from: $0) }
        return result
    }()

    static let frame: NSImage? = {
        guard let url = index["hero-frame"] else { return nil }
        return NSImage(contentsOf: url)
    }()

    static func image(_ heroClass: String) -> NSImage? {
        let key = heroClass.lowercased().replacingOccurrences(of: " ", with: "-")
        guard let url = index[key] else { return nil }
        return NSImage(contentsOf: url)
    }
}


/// The persistent replay sidebar on the right of Firestone's constructed pages.
struct ConstructedReplaySidebar: View {
    @EnvironmentObject private var backend:ReplaysBackend
    @EnvironmentObject private var store:PrototypeStore
    @State private var hovered:String?

    var body:some View {
        TimelineView(.everyMinute) { _ in
            weeklyList(backend.recentConstructed())
        }
        .padding(12).font(FSFont.ui(13)).foregroundStyle(FS.text)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Color(hex:0x40253E).opacity(0.65))
    }

    private func weeklyList(_ games:[ReplayRecord]) -> some View {
        let groups = Dictionary(grouping:games) { Calendar.current.startOfDay(for:$0.playedAt) }
        return VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Text("最近一周回放").font(FSFont.ui(16,weight:.semibold))
                Text("\(games.count) 场").monospacedDigit().foregroundStyle(FS.accent)
                Spacer()
                Toggle("使用职业图标",isOn:$backend.useClassIcons).toggleStyle(FirestoneSwitch(tint:FS.text))
            }
            if games.isEmpty {
                Text("最近 7 天暂无构筑回放").foregroundStyle(FS.textDim).padding(.top,4)
                Spacer(minLength:0)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:4) {
                        ForEach(groups.keys.sorted(by:>),id:\.self) { day in
                            let records = groups[day] ?? []
                            HStack(spacing:8) {
                                Text(day,format:.dateTime.month().day().locale(Locale(identifier:"zh_CN")))
                                Rectangle().fill(FS.line.opacity(0.55)).frame(height:1)
                                Text("\(records.count) 场")
                            }.font(FSFont.ui(12,weight:.medium)).foregroundStyle(FS.textDim)
                             .padding(.vertical,4)
                            ForEach(records) { record in replayButton(record) }
                        }
                    }.padding(.trailing,8)
                }
            }
        }
    }

    private func replayButton(_ record:ReplayRecord) -> some View {
        Button {
            backend.watch(record)
            store.select(section:.replays)
        } label: {
            HStack(spacing:0) {
                Rectangle().fill(record.outcome.color).frame(width:3)
                ReplayMatchup(record:record,useClassIcons:backend.useClassIcons,compact:true)
                Text(record.playedAt,format:.dateTime.hour().minute().locale(Locale(identifier:"zh_CN")))
                    .monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(FS.text).padding(.trailing,10)
            }.frame(height:43).contentShape(Rectangle())
              .background(LinearGradient(colors:[record.outcome.color.opacity(0.22),.clear],startPoint:.leading,endPoint:.trailing))
              .background(Color.white.opacity(hovered == record.id ? 0.075 : 0))
        }.buttonStyle(.plain).onHover { hovered = $0 ? record.id : nil }
         .help("查看回放 · "+record.playedAt.formatted(date:.numeric,time:.shortened)+" · "+record.rankText)
    }
}
