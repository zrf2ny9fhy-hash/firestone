import AppKit
import SwiftUI

struct DuelsRunsView: View {
    @EnvironmentObject private var backend: DuelsPersonalBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        if let deck = backend.selectedDeck { DuelsDeckDetailView(deck: deck) }
        else { runsList }
    }

    private var runsList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.runHeroFilter, options: backend.heroOptions, width: 140)
                FSFilterMenu(selection: $backend.runMode, options: backend.modeOptions, width: 150)
                FSFilterMenu(selection: $backend.runRank, options: backend.rankOptions, width: 130)
                FSFilterMenu(selection: $backend.runTime, options: backend.timeOptions, width: 135)
                Spacer()
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(backend.runDateGroups, id: \.date) { group in
                            Text(group.date).font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 10).padding(.bottom, 4)
                            ForEach(group.runs) { run in runBlock(run) }
                        }
                        if backend.filteredRuns.isEmpty { Text("No Duels runs match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    @ViewBuilder
    private func runBlock(_ run: DuelsRunRecord) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(FS.line).frame(width: 2)
            ZStack {
                Image(systemName: "hexagon.fill").font(.system(size: 34)).foregroundStyle(FS.surfaceRaised)
                Text(verbatim: "\(run.rating)").font(FSFont.ui(11, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
            }.frame(width: 54)
            HStack(spacing: 3) {
                Text(verbatim: "\(run.wins)").foregroundStyle(FS.win)
                Text("-").foregroundStyle(FS.text)
                Text(verbatim: "\(run.losses)").foregroundStyle(FS.loss)
            }.font(FSFont.ui(14, weight: .semibold)).monospacedDigit().frame(width: 54, alignment: .leading)
            heroIcon(run.heroClass, size: 30)
            Text(run.heroClass).font(FSFont.ui(14)).foregroundStyle(FS.text).padding(.leading, 8)
            Spacer()
            Button("View deck") { backend.openDeck(backend.decks.first { $0.heroClass == run.heroClass } ?? backend.decks[0]) }
                .buttonStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            Image(systemName: "rectangle.stack.fill").font(.system(size: 14)).foregroundStyle(FS.text).frame(width: 30, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.text.opacity(0.7), lineWidth: 1))
                .padding(.leading, 8)
            Rectangle().fill(FS.line).frame(width: 1, height: 24).padding(.horizontal, 12)
            Button(backend.expandedRunIDs.contains(run.id) ? "Minimize view" : "View run") { backend.toggleRun(run.id) }
                .buttonStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            Image(systemName: backend.expandedRunIDs.contains(run.id) ? "chevron.up" : "chevron.down").foregroundStyle(FS.text).padding(.leading, 4)
        }
        .padding(.horizontal, 10).frame(height: 48).background(FS.surface.opacity(0.32))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.5)).frame(height: 1) }
        if backend.expandedRunIDs.contains(run.id) {
            if run.matches.isEmpty {
                Text("No match timeline stored for this mock run.").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 17).padding(.vertical, 8)
            } else {
                ForEach(run.matches) { match in matchRow(run: run, match: match) }
            }
        }
    }

    private func matchRow(run: DuelsRunRecord, match: DuelsRunMatch) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(match.isWin ? FS.win : FS.loss).frame(width: 4)
            Text(match.score).font(FSFont.ui(12, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright)
                .frame(width: 48, height: 28).background(FS.background.opacity(0.5)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
                .padding(.leading, 14)
            heroIcon(run.heroClass, size: 30).padding(.leading, 14)
            Text("VS").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.horizontal, 10)
            heroIcon(match.opponentClass, size: 30)
            Text(match.opponent).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright).padding(.leading, 9)
            Spacer()
            Button("Watch") { store.flash("Duels replay playback is mock-only") }.buttonStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
                .padding(.trailing, 10)
            Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(FS.textBright).frame(width: 26, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.text.opacity(0.6), lineWidth: 1))
        }
        .padding(.trailing, 10).frame(height: 43)
        .background(LinearGradient(colors: [FS.surface.opacity(0.45), (match.isWin ? FS.win : FS.tabInactive).opacity(0.2)], startPoint: .leading, endPoint: .trailing))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.35)).frame(height: 1) }
    }

    private func heroIcon(_ heroClass: String, size: CGFloat) -> some View {
        Group {
            if let img = HeroPortraitStore.image(heroClass) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            } else {
                Circle().fill(FS.surfaceRaised).frame(width: size, height: size)
            }
        }
    }
}

struct DuelsDecksView: View {
    @EnvironmentObject private var backend: DuelsPersonalBackend

    var body: some View {
        if let deck = backend.selectedDeck { DuelsDeckDetailView(deck: deck) }
        else { decksGrid }
    }

    private var decksGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.deckHeroFilter, options: backend.deckHeroOptions, width: 122)
                FSFilterMenu(selection: $backend.deckMode, options: backend.modeOptions, width: 118)
                FSFilterMenu(selection: $backend.deckRank, options: backend.rankOptions, width: 112)
                FSFilterMenu(selection: $backend.deckTime, options: backend.timeOptions, width: 125)
                FSFilterMenu(selection: $backend.deckSort, options: backend.deckSortOptions, width: 120)
                Spacer()
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 5), spacing: 14) {
                        ForEach(backend.filteredDecks) { deck in deckCard(deck) }
                    }
                    if backend.filteredDecks.isEmpty { Text("No Duels decks match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func deckCard(_ deck: DuelsDeckRecord) -> some View {
        Button { backend.openDeck(deck) } label: {
            VStack(spacing: 7) {
                Text(deck.title).font(FSFont.ui(16, weight: .semibold)).foregroundStyle(FS.accent).lineLimit(1).minimumScaleFactor(0.75)
                Group {
                    if let img = HeroPortraitStore.image(deck.heroClass) {
                        Image(nsImage: img).resizable().interpolation(.high).scaledToFit().frame(width: 96, height: 96)
                    } else { Circle().fill(FS.surfaceRaised).frame(width: 96, height: 96) }
                }
                Text("Number of runs \(deck.numberOfRuns)").font(FSFont.ui(12)).foregroundStyle(FS.text)
                Text("Avg. wins per run \(String(format: "%.1f", deck.avgWins))").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.accent)
            }
            .padding(.vertical, 12).padding(.horizontal, 8).frame(maxWidth: .infinity)
            .background(FS.surface.opacity(0.42))
            .overlay(Rectangle().stroke(FS.line.opacity(0.5), lineWidth: 1))
        }.buttonStyle(.plain)
    }
}

struct DuelsDeckDetailView: View {
    let deck: DuelsDeckRecord
    @EnvironmentObject private var backend: DuelsPersonalBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { backend.closeDeck() } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.left"); Text(deck.title) }
                    .font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
            }.buttonStyle(.plain)
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.deckMode, options: backend.modeOptions, width: 130)
                FSFilterMenu(selection: $backend.deckRank, options: backend.rankOptions, width: 125)
                FSFilterMenu(selection: $backend.deckTime, options: backend.timeOptions, width: 130)
                Spacer()
            }
            HStack(spacing: 18) {
                deckModeButton("Starter deck")
                deckModeButton("Final deck")
                Text("All runs with \"\(deck.title)\"").font(FSFont.ui(13)).foregroundStyle(FS.text)
                Spacer()
            }
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Button("Copy code") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("DUELS-MOCK-\(deck.id)", forType: .string)
                        store.flash("Duels deck code copied to clipboard")
                    }.buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.accent)
                    FSPageScroll {
                        VStack(spacing: 2) {
                            ForEach(backend.deckCards) { card in
                                HStack(spacing: 8) {
                                    Text(verbatim: "\(card.cost)").font(FSFont.ui(12, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                                        .frame(width: 26, height: 26).background(card.cost >= 7 ? FS.accent : Color(hex: 0x7098c7), in: RoundedRectangle(cornerRadius: 2))
                                    Text(card.name).font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1)
                                    if card.star { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(FS.accent) }
                                    Spacer()
                                }.frame(height: 27).padding(.horizontal, 4).background(FS.surface.opacity(0.3))
                            }
                        }
                    }
                }.frame(width: 320)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Oct 29, 2023").font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent)
                    HStack(spacing: 10) {
                        ZStack { Image(systemName: "hexagon.fill").font(.system(size: 34)).foregroundStyle(FS.surfaceRaised); Text("2069").font(FSFont.ui(11, weight: .bold)).foregroundStyle(FS.textBright) }
                        HStack(spacing: 2) { Text("2").foregroundStyle(FS.win); Text("-"); Text("2").foregroundStyle(FS.loss) }.font(FSFont.ui(15, weight: .semibold))
                        if let img = HeroPortraitStore.image(deck.heroClass) { Image(nsImage: img).resizable().scaledToFit().frame(width: 30, height: 30) }
                        Spacer()
                        Text("Minimize view ⌃").font(FSFont.ui(14)).foregroundStyle(FS.textBright)
                    }.padding(.horizontal, 10).frame(height: 46).background(FS.surface.opacity(0.45))
                    if let run = backend.runs.first(where: { $0.id == "run2069" }) {
                        ForEach(run.matches) { match in
                            HStack(spacing: 8) {
                                Text(match.score).font(FSFont.ui(12, weight: .semibold)).frame(width: 38, height: 26).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
                                if let img = HeroPortraitStore.image(run.heroClass) { Image(nsImage: img).resizable().scaledToFit().frame(width: 28, height: 28) }
                                Text("VS").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                                if let img = HeroPortraitStore.image(match.opponentClass) { Image(nsImage: img).resizable().scaledToFit().frame(width: 28, height: 28) }
                                Text(match.opponent).font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.textBright)
                                Spacer()
                                Text("Watch").font(FSFont.ui(13)).foregroundStyle(FS.text).padding(.trailing, 10)
                                Image(systemName: "play.fill").font(.system(size: 8)).frame(width: 24, height: 22).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
                            }.padding(.horizontal, 8).frame(height: 38)
                                .background(LinearGradient(colors: [FS.surface.opacity(0.4), (match.isWin ? FS.win : FS.tabInactive).opacity(0.22)], startPoint: .leading, endPoint: .trailing))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }

    private func deckModeButton(_ title: String) -> some View {
        Button { backend.deckListMode = title } label: {
            HStack(spacing: 6) {
                Image(systemName: backend.deckListMode == title ? "circle.inset.filled" : "circle").foregroundStyle(FS.accent)
                Text(title).font(FSFont.ui(13)).foregroundStyle(FS.text)
            }
        }.buttonStyle(.plain)
    }
}
