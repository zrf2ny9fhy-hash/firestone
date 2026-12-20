import SwiftUI

struct BattlegroundsYourStatsView: View {
    @EnvironmentObject private var backend: BattlegroundsYourStatsBackend
    @EnvironmentObject private var refLib: ReferenceLibraryBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                menu($backend.regionFilter, backend.regionOptions, 110)
                menu($backend.heroFilter, backend.heroOptions, 110)
                menu($backend.modeFilter, backend.modeOptions, 125)
                menu($backend.timeFilter, backend.timeOptions, 115)
                Spacer()
            }
.zIndex(100)
            if backend.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            statCard("Highest MMR", "\(backend.highestMmr)")
                            statCard("Matches", "\(backend.matches)")
                            statCard("Time played", backend.timePlayed)
                            sparkline.frame(maxWidth: .infinity, minHeight: 62)
                        }
                        playerTable
                    }.padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded(); await refLib.loadIfNeeded() }
    }

    private var sparkline: some View {
        Canvas { context, size in
            guard backend.trend.count > 1 else { return }
            let w = size.width, h = size.height
            var path = Path()
            let minV = backend.trend.min() ?? 0, maxV = backend.trend.max() ?? 1
            for (i, v) in backend.trend.enumerated() {
                let x = CGFloat(i) / CGFloat(backend.trend.count - 1) * w
                let y = h - CGFloat((v - minV) / max(1, maxV - minV)) * (h - 10) - 5
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(Color(hex: 0xc08bd0)), lineWidth: 1.5)
        }
        .frame(width: 220, height: 70)
        .background(FS.surface.opacity(0.32), in: RoundedRectangle(cornerRadius: 4))
    }

    private var playerTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Hero").frame(width: 290, alignment: .leading)
                Text("Placement").frame(width: 90, alignment: .trailing)
                Text("Games played").frame(width: 120, alignment: .trailing)
                Text("Net MMR").frame(width: 100, alignment: .trailing)
                Text("Placement Distribution").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 26)
            }
            .font(FSFont.ui(14)).foregroundStyle(FS.text).padding(.horizontal, 16).frame(height: 34)
            ForEach(backend.heroes) { hero in
                let meta = refLib.hero(named: hero.name)
                HStack(spacing: 0) {
                    HStack(spacing: 10) {
                        BGHeroPortraitView(image: meta.flatMap { BGHeroArtStore.heroImage(heroID: $0.id) },
                                           name: hero.name, health: meta?.health ?? 30, width: 42, height: 48)
                        Text(hero.name).font(FSFont.ui(16)).foregroundStyle(FS.textBright).lineLimit(1)
                    }.frame(width: 290, alignment: .leading)
                    Text(String(format: "%.2f", hero.avgPlacement)).monospacedDigit().frame(width: 90, alignment: .trailing)
                    Text("\(hero.games)").monospacedDigit().frame(width: 120, alignment: .trailing)
                    Text("\(hero.netMmr >= 0 ? "+" : "")\(hero.netMmr)").monospacedDigit().foregroundStyle(hero.netMmr >= 0 ? FS.win : FS.loss).frame(width: 100, alignment: .trailing)
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(Array(hero.distribution.enumerated()), id: \.offset) { index, value in
                            RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xb28ac6).opacity(0.85)).frame(width: 26, height: CGFloat(value) * 1.2)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 26).frame(height: 48, alignment: .bottom)
                }
                .padding(.horizontal, 16).frame(height: 53)
                .background(FS.surface.opacity(0.28), in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
                .padding(.bottom, 3)
            }
        }
    }

    private func statCard(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(FSFont.ui(22, weight: .bold)).monospacedDigit().foregroundStyle(FS.accent)
        }
        .frame(minWidth: 200, minHeight: 66)
        .background(FS.surface.opacity(0.32), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.65), lineWidth: 1))
    }

    private func menu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        FSFilterMenu(selection: selection, options: options, width: width)
    }
}
