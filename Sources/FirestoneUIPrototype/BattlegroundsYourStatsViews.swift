import SwiftUI

struct BattlegroundsYourStatsView: View {
    @EnvironmentObject private var backend: BattlegroundsYourStatsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                menu($backend.regionFilter, backend.regionOptions, 110)
                menu($backend.heroFilter, backend.heroOptions, 110)
                menu($backend.modeFilter, backend.modeOptions, 125)
                menu($backend.timeFilter, backend.timeOptions, 115)
                Spacer()
            }
            if backend.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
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
        .task { await backend.loadIfNeeded() }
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
            .font(.system(size: 14)).foregroundStyle(FS.text).padding(.horizontal, 16).frame(height: 34)
            ForEach(backend.heroes) { hero in
                HStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x3e5576)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 42, height: 42)
                            .overlay(Text(String(hero.name.prefix(1))).font(.system(size: 18, weight: .bold)).foregroundStyle(FS.background))
                            .overlay(Circle().stroke(FS.accent.opacity(0.7), lineWidth: 1))
                        Text(hero.name).font(.system(size: 16)).foregroundStyle(FS.textBright).lineLimit(1)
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
            Text(label).font(.system(size: 15, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(FS.accent)
        }
        .frame(minWidth: 200, minHeight: 66)
        .background(FS.surface.opacity(0.32), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.65), lineWidth: 1))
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
