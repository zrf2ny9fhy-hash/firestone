import SwiftUI

struct ArenaStatsView: View {
    @EnvironmentObject private var backend: ArenaStatsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.arenaType, options: backend.arenaOptions, width: 150)
                FSFilterMenu(selection: $backend.patchFilter, options: backend.patchOptions, width: 130)
                Toggle("Use class icons", isOn: $backend.useClassIcons)
                    .toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(13)).foregroundStyle(FS.text)
                Spacer()
                Toggle("Show as %", isOn: $backend.showAsPercent)
                    .toggleStyle(.switch).tint(Color(hex: 0x841063)).controlSize(.small)
                    .font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            }.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            statCard("Leaderboard avg.", backend.leaderboardAverage.map { String(format: "%.2f", $0) } ?? "–", width: 120)
                            statCard("Gold rewards", "0 / –", width: 130)
                            statCard("Dust rewards", "0 / –", width: 130)
                            statCard("Pack rewards", "0 / –", width: 130)
                            statCard("Ticket rewards", "0 / –", width: 130)
                            statCard("Match time", "–", width: 130)
                        }
                        statsTable
                    }.padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func statCard(_ title: String, _ value: String, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(FSFont.ui(13, weight: .semibold)).foregroundStyle(FS.textDim)
        }
        .padding(.horizontal, 12).frame(width: width, height: 56, alignment: .leading)
        .background(FS.surface.opacity(0.25))
        .overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
    }

    private var statsTable: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                rowLabel("Class", .heroClass, width: 175)
                rowLabel("Runs", .runs, width: 60)
                rowLabel("Wins per run", .winsPerRun, width: 105)
                rowLabel("Games played", .gamesPlayed, width: 100)
                rowLabel("Winrate", .winrate, width: 80)
                rowLabel("Winrate first", .winrateFirst, width: 105)
                rowLabel("Winrate coin", .winrateCoin, width: 100)
                rowLabel("Time played", .timePlayed, width: 150)
            }
            .padding(.vertical, 8)

            ForEach(backend.sortedRows) { row in statsRow(row) }
        }
    }

    private func statsRow(_ row: ArenaClassStats) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if backend.useClassIcons, let crest = ClassCrestStore.image(row.heroClass) {
                    Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: 26, height: 26)
                } else {
                    Circle().fill(Color(hex: 0x6e5a78)).frame(width: 26, height: 26)
                        .overlay(Text(String(row.heroClass.prefix(1))).font(FSFont.ui(11, weight: .bold)).foregroundStyle(FS.background))
                }
                Text(row.heroClass).font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1)
            }.frame(width: 175, alignment: .leading)
            Text("\(row.runs)").frame(width: 60, alignment: .trailing)
            Text(row.winsPerRunLabel).foregroundStyle(FS.win).frame(width: 105, alignment: .trailing)
            Text("\(row.gamesPlayed)").frame(width: 100, alignment: .trailing)
            Text(row.winrateLabel).foregroundStyle(FS.win).frame(width: 80, alignment: .trailing)
            Text(row.firstLabel).foregroundStyle(FS.win).frame(width: 105, alignment: .trailing)
            Text(row.coinLabel).foregroundStyle(FS.win).frame(width: 100, alignment: .trailing)
            Text(row.timeText).foregroundStyle(FS.text).frame(width: 150, alignment: .trailing)
        }
        .font(FSFont.ui(14)).monospacedDigit()
        .padding(.horizontal, 10).frame(height: 40)
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.5)).frame(height: 1) }
    }

    private func rowLabel(_ title: String, _ key: ArenaStatsSort, width: CGFloat) -> some View {
        FSSortHeader(title: title, ascending: backend.sort == key ? backend.sortAscending : true) { backend.sortBy(key) }
            .frame(width: width, alignment: .leading)
    }
}
