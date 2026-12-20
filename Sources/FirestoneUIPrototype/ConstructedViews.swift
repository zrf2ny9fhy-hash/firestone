import AppKit
import SwiftUI

struct ConstructedDecksView: View {
    @EnvironmentObject private var backend: ConstructedBackend
    @State private var selectedDeck: DeckSummary?

    var body: some View {
        if let selectedDeck {
            DeckDetailView(deck: selectedDeck) { self.selectedDeck = nil }
        } else {
            decksPage
        }
    }

    private var decksPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            filters
            if backend.isLoading {
                VStack(spacing: 10) { ProgressView(); Text("Loading decks…").foregroundStyle(FS.textDim) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = backend.loadError {
                VStack(spacing: 10) {
                    Text(error).foregroundStyle(FS.loss)
                    Button("Retry") { Task { await backend.reload() } }.tint(FS.accentDeep)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if backend.filteredDecks.isEmpty && !backend.decks.isEmpty {
                VStack(spacing: 10) {
                    Text("No decks match these filters.").font(FSFont.ui(20, weight: .semibold)).foregroundStyle(FS.textBright)
                    Button("Clear filters") { backend.clearFilters() }
                        .buttonStyle(.borderedProminent).tint(FS.accentDeep)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FSPageScroll {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 14)], spacing: 14) {
                        ForEach(backend.filteredDecks) { deck in
                            Button { selectedDeck = deck } label: { DeckSummaryCard(deck: deck) }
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

    private var filters: some View {
        HStack(spacing: 10) {
            filterMenu(selection: $backend.formatFilter, options: backend.formatOptions)
            filterMenu(selection: $backend.timeFilter, options: backend.timeOptions)
            filterMenu(selection: $backend.rankFilter, options: backend.rankOptions)
            TextField("Search deck...", text: $backend.query)
                .textFieldStyle(.plain)
                .font(FSFont.ui(14))
                .foregroundStyle(FS.textBright)
                .padding(.horizontal, 12).frame(height: 32)
                .background(FS.background.opacity(0.4), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(FS.accent.opacity(0.45), lineWidth: 1))
                .frame(maxWidth: 230)
            Text("\(backend.filteredDecks.count) decks").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            Spacer()
        }
    }

    private func filterMenu(selection: Binding<String>, options: [String]) -> some View {
        FSFilterMenu(selection: selection, options: options, width: 155)
    }
}

private struct DeckSummaryCard: View {
    let deck: DeckSummary

    var body: some View {
        VStack(spacing: 5) {
            Text(deck.deckName)
                .font(FSFont.ui(15, weight: .semibold)).foregroundStyle(FS.accent)
                .lineLimit(1).minimumScaleFactor(0.75)
            Group {
                if let portrait = HeroPortraitStore.image(deck.heroClass) {
                    ZStack {
                        Image(nsImage: portrait).resizable().interpolation(.high).scaledToFill()
                            .frame(width: 96, height: 96)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 45, bottomLeadingRadius: 4, bottomTrailingRadius: 4, topTrailingRadius: 45))
                        if let frame = HeroPortraitStore.frame {
                            Image(nsImage: frame).resizable().interpolation(.high).frame(width: 96, height: 96)
                        }
                    }.frame(width: 96, height: 96)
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
            Text("\(deck.totalGames) games").font(FSFont.ui(12)).foregroundStyle(FS.text)
            Text(deck.winRateLabel + " winrate").font(FSFont.ui(12)).foregroundStyle(deck.winRate >= 50 ? FS.win : FS.loss)
            Text("Used: " + deck.usedLabel).font(FSFont.ui(11)).foregroundStyle(FS.textDim)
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

private struct DeckDetailView: View {
    let deck: DeckSummary
    let onBack: () -> Void

    var body: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left").font(.system(size: 22, weight: .semibold)).foregroundStyle(FS.accent)
                    }.buttonStyle(.plain).help("Back to My Decks")
                    Text(deck.deckName).font(FSFont.ui(25, weight: .semibold)).foregroundStyle(FS.accent)
                    Text(deck.heroClass).font(FSFont.ui(13)).foregroundStyle(FS.textDim)
                    Spacer()
                    Text("UI-only mock detail").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                }

                HStack(spacing: 10) {
                    smallFilter("All time")
                    smallFilter("All ranks")
                    Spacer()
                }

                HStack(spacing: 12) {
                    statBox("Total time played", "1 hours 50 min")
                    statBox("Turns to win", "8.1")
                    statBox("Turns to lose", "7.5")
                }

                HStack(alignment: .top, spacing: 18) {
                    classBreakdown
                    VStack(alignment: .leading, spacing: 12) {
                        overall
                        deckList
                    }.frame(width: 380)
                }

                if !deck.replays.isEmpty {
                    replayList
                }
            }
            .padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 30)
        }
    }

    private func smallFilter(_ label: String) -> some View {
        HStack(spacing: 18) {
            Text(label).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            Image(systemName: "triangle.fill").font(.system(size: 7)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent)
        }
        .padding(.horizontal, 12).frame(height: 30)
        .background(FS.surface, in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(FS.lineStrong, lineWidth: 1))
    }

    private func statBox(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(label).font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(FSFont.ui(18, weight: .bold)).monospacedDigit().foregroundStyle(FS.accent)
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(FS.surface.opacity(0.34), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.65), lineWidth: 1))
    }

    private var classBreakdown: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Opponent class breakdown").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
            HStack(alignment: .center, spacing: 18) {
                DonutChart(values: MockData.classRows.compactMap { Double($0.matches.replacingOccurrences(of: ",", with: "")) ?? 0 },
                           colors: [FS.accent, FS.accent.opacity(0.75), FS.accent.opacity(0.55), Color(hex: 0x3c6f94), Color(hex: 0x7e5e3f), Color(hex: 0x6e4c8e), Color(hex: 0x7a3a3a)])
                    .frame(width: 235, height: 235)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(MockData.classRows.prefix(7)) { row in
                        HStack {
                            Text(row.name).font(FSFont.ui(12)).foregroundStyle(FS.text).frame(width: 115, alignment: .leading)
                            Text(row.winrate).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(row.good ? FS.win : FS.loss)
                        }
                    }
                }
            }
            VStack(spacing: 0) {
                HStack {
                    Text("Class").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Total matches").frame(width: 90, alignment: .trailing)
                    Text("Win%").frame(width: 62, alignment: .trailing)
                    Text("Wins").frame(width: 52, alignment: .trailing)
                    Text("Losses").frame(width: 58, alignment: .trailing)
                }.font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.textDim)
                ForEach(MockData.classRows.prefix(6)) { row in
                    HStack {
                        Text(row.name).frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.matches).frame(width: 90, alignment: .trailing)
                        Text(row.winrate).foregroundStyle(row.good ? FS.win : FS.loss).frame(width: 62, alignment: .trailing)
                        Text(row.wins).foregroundStyle(FS.win).frame(width: 52, alignment: .trailing)
                        Text(row.losses).foregroundStyle(FS.loss).frame(width: 58, alignment: .trailing)
                    }.font(FSFont.ui(13)).foregroundStyle(FS.text)
                        .padding(.vertical, 4)
                }
            }
            .padding(12).background(FS.surface.opacity(0.35), in: RoundedRectangle(cornerRadius: 5))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var overall: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Overall stats").font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent)
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(deck.winRateLabel).font(FSFont.ui(32, weight: .bold)).foregroundStyle(deck.winRate >= 50 ? FS.win : FS.loss)
                    Text("winrate").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(deck.totalGames)").font(FSFont.ui(28, weight: .bold)).foregroundStyle(FS.textBright)
                    Text("games").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                }
                Spacer()
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(FS.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(FS.line, lineWidth: 1))
    }

    private var deckList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Deck list").font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent)
                Spacer()
                if !deck.cards.isEmpty {
                    Button("Copy deck code") {}.buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.accent)
                }
            }
            if deck.cards.isEmpty {
                Text("No mock card list has been authored for this deck yet.")
                    .font(FSFont.ui(13)).foregroundStyle(FS.textDim)
                    .padding(.vertical, 20)
            } else {
                ForEach(deck.cards) { card in
                    HStack(spacing: 7) {
                        Text("\(card.cost)").font(FSFont.ui(12, weight: .bold)).monospacedDigit()
                            .frame(width: 20, height: 20).background(FS.accent.opacity(0.28), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(FS.accent)
                        Text(card.name).font(FSFont.ui(12)).foregroundStyle(FS.textBright).lineLimit(1)
                        Spacer()
                        Text("×\(card.count)").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.accent)
                    }
                }
            }
        }
        .padding(14).background(FS.surface.opacity(0.38), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(FS.line, lineWidth: 1))
    }

    private var replayList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Last \(deck.replays.count) replays").font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent)
                Spacer()
            }
            ForEach(deck.replays.prefix(4)) { replay in
                HStack(spacing: 10) {
                    Image(systemName: replay.result == "Win" ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(replay.result == "Win" ? FS.win : FS.loss)
                    Text(replay.opponent).foregroundStyle(FS.textBright)
                    Spacer()
                    Text(replay.result).foregroundStyle(replay.result == "Win" ? FS.win : FS.loss)
                    Text("Turn \(replay.turn)").foregroundStyle(FS.textDim)
                    Text(replay.date).foregroundStyle(FS.textDim)
                }.font(FSFont.ui(12)).padding(.vertical, 4)
            }
        }
        .padding(14).background(FS.surface.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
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


private enum HeroPortraitStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL?) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" && url.deletingLastPathComponent().lastPathComponent == "HeroPortraits" {
                result[url.deletingPathExtension().lastPathComponent.lowercased()] = url
            }
        }
        collect(from: Bundle.main.resourceURL)
        collect(from: Bundle.module.resourceURL)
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
