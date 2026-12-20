import SwiftUI

struct BattlegroundsCardsView: View {
    @EnvironmentObject private var backend: BattlegroundsCardsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                menu($backend.region, backend.regionOptions, 112)
                menu($backend.patch, backend.patchOptions, 120)
                menu($backend.cardType, backend.typeOptions, 100)
                menu($backend.turn, backend.turnOptions, 85)
                menu($backend.rank, backend.rankOptions, 100)
                Spacer()
            }
.zIndex(100)
            HStack(spacing: 8) {
                Text("Search card...").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                TextField("", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                    .padding(.horizontal, 9).frame(width: 210, height: 29)
                    .background(FS.background.opacity(0.35), in: RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.5), lineWidth: 1))
                Spacer()
                Text("Last updated Less than an hour ago - Total games 4,513,588").font(FSFont.ui(12)).foregroundStyle(FS.accent.opacity(0.75))
            }
            Text("How does this work?  Look at how individual cards perform in Battlegrounds games. This is UI-only mock data.")
                .font(FSFont.ui(13)).foregroundStyle(FS.textDim)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { cardTable }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private var cardTable: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 0) {
                    Text("Card").frame(width: 360, alignment: .leading)
                    FSSortHeader(title: "Impact", ascending: backend.sortAscending) { backend.toggleSort() }
                    Spacer()
                }.padding(.horizontal, 16).frame(height: 30)
                ForEach(backend.tiers, id: \.name) { group in
                    Text(group.name).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 1)
                    ForEach(group.cards) { card in
                        HStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x3c6a7d)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 43, height: 43)
                                    .overlay(Text(String(card.name.prefix(1))).font(FSFont.ui(17, weight: .bold)).foregroundStyle(FS.background))
                                    .overlay(Circle().stroke(FS.accent.opacity(0.65), lineWidth: 1))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.name).font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent)
                                    Text("\(card.games.formatted()) games").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                                }
                            }.frame(width: 360, alignment: .leading)
                            Text(card.impactLabel).font(FSFont.ui(18)).monospacedDigit().foregroundStyle(FS.win)
                            Spacer()
                        }
                        .padding(.horizontal, 16).frame(height: 70)
                        .background(FS.surface.opacity(0.32), in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
                    }
                }
                if backend.filteredCards.isEmpty { Text("No cards match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private func menu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        FSFilterMenu(selection: selection, options: options, width: width)
    }
}
