import AppKit
import SwiftUI

struct DuelsHighWinsView: View {
    @EnvironmentObject private var backend: DuelsHighWinsBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        if let deck = backend.selectedDeck { detail(deck) }
        else { list }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                FSFilterMenu(selection: $backend.heroFilter, options: backend.heroOptions, width: 118)
                FSFilterMenu(selection: $backend.powerFilter, options: backend.powerOptions, width: 145)
                FSFilterMenu(selection: $backend.signatureFilter, options: backend.signatureOptions, width: 185)
                FSFilterMenu(selection: $backend.rankFilter, options: backend.rankOptions, width: 95)
                FSFilterMenu(selection: $backend.timeFilter, options: backend.timeOptions, width: 110)
                FSFilterMenu(selection: $backend.dustFilter, options: backend.dustOptions, width: 100)
                FSFilterMenu(selection: $backend.passivesFilter, options: backend.passivesOptions, width: 120)
                Spacer(minLength: 0)
            }
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                TextField("Search decks...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
            }.padding(.horizontal, 10).frame(width: 200, height: 30)
                .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(backend.dateGroup).font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 7).padding(.bottom, 4)
                        ForEach(backend.filteredDecks) { deck in row(deck) }
                        if backend.filteredDecks.isEmpty { Text("No high-win decks match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func row(_ deck: DuelsHighWinDeck) -> some View {
        HStack(spacing: 0) {
            ZStack {
                Image(systemName: "hexagon.fill").font(.system(size: 34)).foregroundStyle(FS.surfaceRaised)
                Text(verbatim: "\(deck.rating)").font(FSFont.ui(10, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
            }.frame(width: 55)
            HStack(spacing: 2) {
                Text(verbatim: "\(deck.wins)").foregroundStyle(FS.win)
                Text("-").foregroundStyle(FS.text)
                Text(verbatim: "\(deck.losses)").foregroundStyle(FS.loss)
            }.font(FSFont.ui(13, weight: .semibold)).monospacedDigit().frame(width: 52, alignment: .leading)
            HStack(spacing: 4) { ForEach(deck.heroClasses, id: \.self) { heroIcon($0, 25) } }.padding(.trailing, 10)
            HStack(spacing: -4) { heroIcon(deck.passive1, 24); heroIcon(deck.passive2, 24) }.padding(.trailing, 10)
            HStack(spacing: 4) { Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(FS.text); Text(verbatim: "\(deck.dust)").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.text) }
            Spacer(minLength: 6)
            Button("View details") { backend.open(deck) }.buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(FS.text).padding(.leading, 4)
        }
        .padding(.horizontal, 10).frame(height: 42)
        .background(FS.surface.opacity(0.32))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.4)).frame(height: 1) }
        .overlay(alignment: .leading) { Rectangle().fill(deck.rating % 2 == 0 ? FS.accent : FS.line).frame(width: 2) }
    }

    private func heroIcon(_ heroClass: String, _ size: CGFloat) -> some View {
        Group {
            if let img = HeroPortraitStore.image(heroClass) { Image(nsImage: img).resizable().scaledToFit().frame(width: size, height: size) }
            else { Circle().fill(FS.surfaceRaised).frame(width: size, height: size) }
        }
    }

    private func detail(_ deck: DuelsHighWinDeck) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Button { backend.closeDeck() } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.left"); Text("\(deck.score) \(deck.heroClass)") }
                    .font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
            }.buttonStyle(.plain)
            FSFilterMenu(selection: $backend.rankFilter, options: backend.rankOptions, width: 125)
            HStack(spacing: 16) {
                modeButton("Starter deck")
                modeButton("Final deck")
                Spacer()
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Button("Copy code") { copyDeck(deck) }.buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.accent).padding(.bottom, 3)
                    FSPageScroll {
                        VStack(spacing: 2) {
                            ForEach(backend.cards) { card in
                                HStack(spacing: 8) {
                                    Text(verbatim: "\(card.cost)").font(FSFont.ui(11, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                                        .frame(width: 24, height: 24).background(card.cost >= 3 ? FS.accent : Color(hex: 0x7098c7), in: RoundedRectangle(cornerRadius: 2))
                                    Text(card.name).font(FSFont.ui(12, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1)
                                    if card.star { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(FS.accent) }
                                    Spacer()
                                }.frame(height: 25).padding(.horizontal, 4).background(FS.surface.opacity(0.3))
                            }
                        }
                    }.frame(width: 275)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Run details").font(FSFont.ui(17, weight: .semibold)).foregroundStyle(FS.accent)
                        HStack(spacing: 4) { ForEach(deck.heroClasses, id: \.self) { heroIcon($0, 24) } }
                        Spacer()
                    }
                    ForEach(backend.matches) { match in
                        HStack(spacing: 6) {
                            Text(match.score).font(FSFont.ui(11, weight: .semibold)).frame(width: 38, height: 22)
                            heroIcon(deck.heroClass, 24)
                            Text("VS").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
                            heroIcon(match.opponentClass, 24)
                            Text(match.opponent).font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1)
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 8).frame(height: 30)
                            .background(LinearGradient(colors: [FS.surface.opacity(0.4), (match.isWin ? FS.win : FS.tabInactive).opacity(0.22)], startPoint: .leading, endPoint: .trailing))
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }

    private func copyDeck(_ deck: DuelsHighWinDeck) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("DUELS-HIGH-WIN-\(deck.id)", forType: .string)
        store.flash("High-win deck code copied to clipboard")
    }

    private func modeButton(_ title: String) -> some View {
        Button { } label: {
            HStack(spacing: 6) { Image(systemName: title == "Starter deck" ? "circle.inset.filled" : "circle").foregroundStyle(FS.accent); Text(title).font(FSFont.ui(12)).foregroundStyle(FS.text) }
        }.buttonStyle(.plain)
    }
}
