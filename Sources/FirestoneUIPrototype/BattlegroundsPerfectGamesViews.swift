import SwiftUI

struct BattlegroundsPerfectGamesView: View {
    @EnvironmentObject private var backend: BattlegroundsPerfectGamesBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                menu($backend.heroFilter, backend.heroOptions, 110)
                menu($backend.rankFilter, backend.rankFilterOptions, 110)
                menu($backend.anomalyFilter, backend.anomalyOptions, 128)
                menu($backend.tribeFilter, backend.tribeOptions, 110)
                Spacer()
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { gameList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private var gameList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(backend.dateGroups, id: \.date) { group in
                    Text(group.date).font(.system(size: 18, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 4)
                    ForEach(group.games) { game in gameRow(game) }
                }
                if backend.filteredGames.isEmpty { Text("No perfect games match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private func gameRow(_ game: BGPerfectGame) -> some View {
        HStack(spacing: 12) {
            Text("\(game.rating)").font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(FS.accent).frame(width: 48, alignment: .leading)
            Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x38507a)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 38, height: 38)
                .overlay(Text(String(game.heroName.prefix(1))).font(.system(size: 15, weight: .bold)).foregroundStyle(FS.background))
            Text("Perfect!").font(.system(size: 15, weight: .medium)).foregroundStyle(FS.textBright).frame(width: 75, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(Array(game.lineup.enumerated()), id: \.offset) { index, tribe in
                    Circle().fill(index % 2 == 0 ? Color(hex: 0x405e4c) : Color(hex: 0x4d4370))
                        .frame(width: 34, height: 34)
                        .overlay(Text(String(tribe.prefix(1))).font(.system(size: 11, weight: .bold)).foregroundStyle(FS.background))
                        .overlay(Circle().stroke(FS.accent.opacity(0.45), lineWidth: 1))
                        .help(tribe)
                }
            }
            Spacer(minLength: 8)
            Text(game.duration).font(.system(size: 12)).monospacedDigit().foregroundStyle(FS.textDim).frame(width: 78, alignment: .trailing)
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
        Menu {
            ForEach(options, id: \.self) { option in Button(option) { selection.wrappedValue = option } }
        } label: {
            HStack(spacing: 10) {
                Text(selection.wrappedValue).font(.system(size: 13)).foregroundStyle(FS.textBright).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "triangle.fill").font(.system(size: 6)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent)
            }
            .padding(.horizontal, 10).frame(width: width, height: 30)
            .background(FS.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.lineStrong, lineWidth: 1))
        }.menuStyle(.borderlessButton).fixedSize()
    }
}
