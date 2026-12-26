import SwiftUI

struct ArenaStatsView: View {
    @EnvironmentObject private var backend: ArenaStatsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.arenaType, options: backend.arenaOptions, width: 122)
                FSFilterMenu(selection: $backend.patchFilter, options: backend.patchOptions, width: 130)
                Toggle("使用职业图标", isOn: $backend.useClassIcons)
                    .toggleStyle(FirestoneSwitch(tint:BGInk.light)).font(FSFont.ui(13)).foregroundStyle(FS.text)
                Spacer()
                Toggle("按占比显示轮次和场次", isOn: $backend.showAsPercent)
                    .toggleStyle(.switch).tint(Color(hex: 0x841063)).controlSize(.small)
                    .font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            }.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            statCard("排行榜平均胜场", backend.leaderboardAverage.map { String(format: "%.2f", $0) } ?? "–", width: 120)
                            statCard("金币奖励", "–", width: 130)
                            statCard("奥术之尘奖励", "–", width: 130)
                            statCard("卡牌包奖励", "–", width: 130)
                            statCard("门票奖励", "–", width: 130)
                            statCard("对局时长", backend.total.timeText, width: 130)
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
        VStack(spacing: 4) {
            Text(title).font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(FSFont.ui(13, weight: .semibold)).foregroundStyle(FS.textDim)
        }
        .padding(.horizontal, 12).frame(width: width, height: 66)
        .background(FS.surface.opacity(0.25))
        .overlay(Rectangle().stroke(FS.accent.opacity(0.65), lineWidth: 1))
    }

    private var statsTable: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                rowLabel("职业", .heroClass, width: 154)
                rowLabel("轮次", .runs, width: 60)
                rowLabel("场均胜场", .winsPerRun, width: 93)
                rowLabel("场次", .gamesPlayed, width: 90)
                rowLabel("胜率", .winrate, width: 80)
                rowLabel("先手胜率", .winrateFirst, width: 93)
                rowLabel("后手胜率", .winrateCoin, width: 90)
                rowLabel("游戏时长", .timePlayed, width: 122)
            }
            .padding(.horizontal,10).padding(.vertical,8).frame(maxWidth:.infinity,alignment:.leading)

            ForEach(Array(backend.sortedRows.enumerated()),id:\.element.id) { i,row in
                statsRow(row).frame(maxWidth:.infinity,alignment:.leading)
                    .background(Color.white.opacity(i.isMultiple(of:2) ? 0.065 : 0.02))
            }
        }
    }

    private func count(_ n:Int,_ total:Int) -> String {
        guard backend.showAsPercent else { return String(n) }
        return total > 0 ? String(format:"%.1f%%",100*Double(n)/Double(total)) : "–"
    }

    private func statsRow(_ row: ArenaClassStats) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                ArenaClassArt(name:row.heroClass,icons:backend.useClassIcons)
                Text(arenaClassZh(row.heroClass)).font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1)
            }.frame(width: 154, alignment: .leading)
            Text(count(row.runs,backend.total.runs)).frame(width: 60, alignment: .trailing)
            Text(row.runs == 0 ? "–" : row.winsPerRunLabel).foregroundStyle(FS.win).frame(width: 93, alignment: .trailing)
            Text(count(row.gamesPlayed,backend.total.gamesPlayed)).frame(width: 90, alignment: .trailing)
            Text(row.winrateLabel).foregroundStyle(FS.win).frame(width: 80, alignment: .trailing)
            Text(row.firstLabel).foregroundStyle(FS.win).frame(width: 93, alignment: .trailing)
            Text(row.coinLabel).foregroundStyle(FS.win).frame(width: 90, alignment: .trailing)
            Text(row.timeText).foregroundStyle(FS.text).frame(width: 122, alignment: .trailing)
        }
        .font(FSFont.ui(14)).monospacedDigit()
        .padding(.horizontal, 10).frame(height: 40)
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.5)).frame(height: 1) }
    }

    private func rowLabel(_ title: String, _ key: ArenaStatsSort, width: CGFloat) -> some View {
        FSSortHeader(title: title, ascending: backend.sort == key ? backend.sortAscending : nil) { backend.sortBy(key) }
            .frame(width: width, alignment: key == .heroClass ? .leading : .trailing)
    }
}
