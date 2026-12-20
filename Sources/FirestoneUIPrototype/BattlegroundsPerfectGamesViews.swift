import SwiftUI

struct BattlegroundsPerfectGamesView: View {
    @EnvironmentObject private var backend: BattlegroundsPerfectGamesBackend
    @EnvironmentObject private var store: PrototypeStore
    @EnvironmentObject private var refLib: ReferenceLibraryBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                menu($backend.heroFilter, backend.heroOptions, 110)
                menu($backend.rankFilter, backend.rankFilterOptions, 110)
                menu($backend.anomalyFilter, backend.anomalyOptions, 128)
                menu($backend.tribeFilter, backend.tribeOptions, 110)
                Spacer()
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { gameList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded(); await refLib.loadIfNeeded() }
    }

    private var gameList: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(backend.dateGroups, id: \.date) { group in
                    Text(group.date).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 4)
                    ForEach(group.games) { game in gameRow(game) }
                }
                if backend.filteredGames.isEmpty { Text("No perfect games match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private func gameRow(_ game: BGPerfectGame) -> some View {
        let meta = refLib.hero(named: game.heroName)
        return HStack(spacing: 12) {
            Text("\(game.rating)").font(FSFont.ui(15, weight: .bold)).monospacedDigit().foregroundStyle(FS.accent).frame(width: 48, alignment: .leading)
            BGHeroPortraitView(image: meta.flatMap { BGHeroArtStore.heroImage(heroID: $0.id) },
                               name: game.heroName, health: meta?.health ?? 30, width: 38, height: 44)
            Text("Perfect!").font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright).frame(width: 75, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(Array(game.lineup.enumerated()), id: \.offset) { index, tribe in
                    BGTribeBadge(tribe: tribe, size: 34)
                }
            }
            Spacer(minLength: 8)
            Text(game.duration).font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.textDim).frame(width: 78, alignment: .trailing)
            Button("Stats") { store.flash("Stats preview for \(game.heroName) — UI-only mock") }
                .buttonStyle(.bordered).controlSize(.small)
            Button("Watch") { store.flash("Replay playback is not wired in this UI-only mock") }
                .buttonStyle(.borderedProminent).tint(FS.accentDeep).controlSize(.small)
        }
        .padding(.horizontal, 12).frame(height: 62)
        .background(FS.surface.opacity(0.36), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
    }

    private func menu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        FSFilterMenu(selection: selection, options: options, width: width)
    }
}
