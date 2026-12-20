import SwiftUI

struct ArenaStatsView: View {
    @EnvironmentObject private var backend: ArenaStatsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.timeFilter, options: backend.timeOptions, width: 160)
                Spacer()
                Toggle("Show as %", isOn: $backend.showAsPercent).toggleStyle(.switch).tint(Color(hex: 0x841063)).controlSize(.small)
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Leaderboard average").font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.textBright)
                            Text(String(format: "%.3f", backend.leaderboardAverage)).font(FSFont.ui(16, weight: .semibold)).foregroundStyle(FS.accent)
                        }
                        .padding(.horizontal, 14).frame(width: 190, height: 64, alignment: .leading)
                        .background(FS.surface.opacity(0.35))
                        .overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))

                        statsTable
                    }.padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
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

            ForEach(backend.sortedRows) { row in
                statsRow(row, isTotal: false)
            }
            statsRow(backend.total, isTotal: true)
        }
    }

    private func statsRow(_ row: ArenaClassStats, isTotal: Bool) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if !isTotal {
                    Circle().fill(Color(hex: 0x6e5a78)).frame(width: 26, height: 26)
                        .overlay(Text(String(row.heroClass.prefix(1))).font(FSFont.ui(11, weight: .bold)).foregroundStyle(FS.background))
                }
                Text(row.heroClass).font(FSFont.ui(14, weight: isTotal ? .semibold : .medium)).foregroundStyle(FS.textBright).lineLimit(1)
            }.frame(width: 175, alignment: .leading)
            Text("\(row.runs)").frame(width: 60, alignment: .trailing)
            Text(row.winsPerRunLabel).foregroundStyle(FS.win).frame(width: 105, alignment: .trailing)
            Text("\(row.gamesPlayed)").frame(width: 100, alignment: .trailing)
            Text(row.winrateLabel).foregroundStyle(FS.win).frame(width: 80, alignment: .trailing)
            Text(row.firstLabel).foregroundStyle(FS.win).frame(width: 105, alignment: .trailing)
            Text(row.coinLabel).foregroundStyle(FS.win).frame(width: 100, alignment: .trailing)
            Text(row.timeLabel).foregroundStyle(FS.text).frame(width: 150, alignment: .trailing)
        }
        .font(FSFont.ui(14)).monospacedDigit()
        .padding(.horizontal, 10).frame(height: 40)
        .background(isTotal ? FS.background.opacity(0.5) : (row.id == "s1" ? FS.surface.opacity(0.55) : (row.id == "s4" || row.id == "s8" ? FS.surface.opacity(0.22) : Color.clear)))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.5)).frame(height: 1) }
    }

    private func rowLabel(_ title: String, _ key: ArenaStatsSort, width: CGFloat) -> some View {
        FSSortHeader(title: title, ascending: backend.sort == key ? backend.sortAscending : true) { backend.sortBy(key) }
            .frame(width: width, alignment: .leading)
    }
}
