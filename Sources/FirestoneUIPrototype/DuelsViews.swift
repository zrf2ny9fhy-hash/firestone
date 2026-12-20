import SwiftUI

struct DuelsLeaderboardView: View {
    @EnvironmentObject private var backend: DuelsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.leaderboardPool, options: backend.poolOptions, width: 130)
                FSFilterMenu(selection: $backend.leaderboardRank, options: backend.rankOptions, width: 130)
                Spacer()
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            Text("Rank").frame(width: 90, alignment: .leading)
                            Text("Rating").frame(width: 170, alignment: .leading)
                            Text("Name").frame(maxWidth: .infinity, alignment: .leading)
                            Text("Region").frame(width: 150, alignment: .trailing)
                        }
                        .font(FSFont.ui(17)).foregroundStyle(FS.text).padding(.horizontal, 12).frame(height: 40)

                        ForEach(backend.displayedLeaderboard) { row in
                            HStack(spacing: 0) {
                                Text(verbatim: "\(row.rank)").font(FSFont.ui(16, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(row.rank <= 3 ? FS.accent : FS.textBright).frame(width: 90, alignment: .leading)
                                Text(verbatim: "\(row.rating)").font(FSFont.ui(16)).monospacedDigit().foregroundStyle(FS.textBright).frame(width: 170, alignment: .leading)
                                Text(row.name).font(FSFont.ui(16, weight: row.rank <= 3 ? .semibold : .regular)).foregroundStyle(row.rank <= 3 ? FS.accent : FS.textBright)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(row.region).font(FSFont.ui(15)).foregroundStyle(FS.text).frame(width: 150, alignment: .trailing)
                            }
                            .padding(.horizontal, 12).frame(height: 44)
                            .background(row.rank <= 3 ? FS.accent.opacity(0.13) : (row.rank % 2 == 0 ? FS.surface.opacity(0.30) : Color.clear))
                            .overlay(alignment: .leading) { Rectangle().fill(row.rank <= 3 ? FS.accent : FS.line).frame(width: row.rank <= 3 ? 3 : 1) }
                        }
                    }.padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }
}

struct DuelsHeroesView: View {
    @EnvironmentObject private var backend: DuelsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.heroSort, options: backend.heroSortOptions, width: 96)
                FSFilterMenu(selection: $backend.heroFilter, options: backend.heroOptions, width: 150)
                FSFilterMenu(selection: $backend.modeFilter, options: backend.modeOptions, width: 125)
                FSFilterMenu(selection: $backend.heroRank, options: backend.rankOptions, width: 115)
                FSFilterMenu(selection: $backend.timeFilter, options: backend.timeOptions, width: 125)
                Spacer()
            }
.zIndex(100)
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.winrateMetric, options: backend.metricOptions, width: 150)
                Spacer()
                Toggle("Hide low data", isOn: $backend.hideLowData).toggleStyle(.switch).tint(FS.lineStrong).controlSize(.small)
                    .font(FSFont.ui(13)).foregroundStyle(FS.text)
            }
.zIndex(100)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    Text("Card").frame(width: 360, alignment: .leading)
                    Text("Winrate").frame(width: 160, alignment: .leading)
                    Text("Placement Distribution").frame(width: 380, alignment: .leading)
                }.font(FSFont.ui(14)).foregroundStyle(FS.text).padding(.horizontal, 12).frame(height: 28)
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(backend.tiers, id: \.name) { tier in
                            Text(tier.name).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8)
                            ForEach(tier.rows) { row in heroRow(row) }
                        }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func heroRow(_ row: DuelsHeroStatRow) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(LinearGradient(colors: [FS.accent, FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 36, height: 36)
                    .overlay(Text(String(row.name.prefix(1))).font(FSFont.ui(14, weight: .bold)).foregroundStyle(FS.background))
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent).lineLimit(1)
                    Text(row.runsLabel).font(FSFont.ui(12)).foregroundStyle(FS.textDim).monospacedDigit()
                }
            }.frame(width: 360, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.winrate).font(FSFont.ui(17)).monospacedDigit().foregroundStyle(FS.textBright)
                if let secondary = row.secondary { Text("(\(secondary))").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.text) }
            }.frame(width: 160, alignment: .leading)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(row.histogram.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 2) {
                        Rectangle().fill(Color(hex: 0xb37bb7)).frame(width: 13, height: CGFloat(value) * 3.5)
                        Text(verbatim: "\(index)").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
                    }
                }
            }.frame(width: 380, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(height: 60)
        .background(row.tier == "Tier A" ? FS.surface.opacity(0.30) : FS.surface.opacity(0.20))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.4)).frame(height: 1) }
    }
}

struct DuelsTreasuresView: View {
    @EnvironmentObject private var backend: DuelsTreasuresBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.heroFilter, options: backend.heroOptions, width: 135)
                FSFilterMenu(selection: $backend.powerFilter, options: backend.powerOptions, width: 150)
                FSFilterMenu(selection: $backend.signatureFilter, options: backend.signatureOptions, width: 195)
                FSFilterMenu(selection: $backend.modeFilter, options: backend.modeOptions, width: 115)
                FSFilterMenu(selection: $backend.poolFilter, options: backend.poolOptions, width: 140)
                Spacer()
            }
.zIndex(100)
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.rankFilter, options: backend.rankOptions, width: 120)
                FSFilterMenu(selection: $backend.timeFilter, options: backend.timeOptions, width: 125)
                FSFilterMenu(selection: $backend.winrateMetric, options: backend.metricOptions, width: 140)
                Spacer()
                Toggle("Hide low data", isOn: $backend.hideLowData).toggleStyle(.switch).tint(FS.lineStrong).controlSize(.small)
                    .font(FSFont.ui(13)).foregroundStyle(FS.text)
            }
.zIndex(100)
            HStack(spacing: 0) {
                Text("Card").frame(width: 360, alignment: .leading)
                Text("Winrate").frame(width: 160, alignment: .leading)
                Text("Placement Distribution").frame(width: 380, alignment: .leading)
            }.font(FSFont.ui(14)).foregroundStyle(FS.text).padding(.horizontal, 12).frame(height: 28)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(backend.tiers, id: \.name) { tier in
                            Text(tier.name).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8)
                            ForEach(tier.rows) { row in treasureRow(row) }
                        }
                        if backend.tiers.isEmpty { Text("No treasures match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func treasureRow(_ row: DuelsTreasureStatRow) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(LinearGradient(colors: [FS.accent, FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 36, height: 36)
                    .overlay(Image(systemName: row.symbol).font(.system(size: 15)).foregroundStyle(FS.background))
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent).lineLimit(1)
                    Text(verbatim: "\(row.runs.formatted()) runs").font(FSFont.ui(12)).foregroundStyle(FS.textDim).monospacedDigit()
                }
            }.frame(width: 360, alignment: .leading)
            Text(row.winrate).font(FSFont.ui(17)).monospacedDigit().foregroundStyle(FS.textBright).frame(width: 160, alignment: .leading)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(row.histogram.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 2) {
                        Rectangle().fill(Color(hex: 0xb37bb7)).frame(width: 13, height: CGFloat(value) * 3.5)
                        Text(verbatim: "\(index)").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
                    }
                }
            }.frame(width: 380, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(height: 60)
        .background(FS.surface.opacity(0.30))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.4)).frame(height: 1) }
    }
}
