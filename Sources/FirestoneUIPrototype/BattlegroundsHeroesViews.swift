import SwiftUI

struct BattlegroundsHeroesView: View {
    @EnvironmentObject private var backend: BattlegroundsHeroesBackend
    @State private var selectedHero: BGHero?

    var body: some View {
        if let selectedHero {
            BGHeroDetailView(hero: selectedHero) { self.selectedHero = nil }
        } else {
            heroesPage
        }
    }

    private var heroesPage: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                menu($backend.rankFilter, backend.rankOptions, 130)
                menu($backend.anomalyFilter, backend.anomalyOptions, 130)
                menu($backend.tribeFilter, backend.tribeOptions, 125)
                menu($backend.patchFilter, backend.patchOptions, 115)
                menu($backend.tierFilter, backend.tierOptions, 110)
                Spacer()
                Toggle("True rank", isOn: $backend.trueRank).toggleStyle(.switch).tint(FS.accentDeep).controlSize(.small)
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { heroList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task {
            await backend.loadIfNeeded()
            if selectedHero == nil, let i = CommandLine.arguments.firstIndex(of: "--bg-hero-id"),
               CommandLine.arguments.indices.contains(i + 1) {
                selectedHero = backend.heroes.first { $0.id == CommandLine.arguments[i + 1] }
            }
        }
    }

    private var heroList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Hero").frame(width: 290, alignment: .leading)
                    Text("Avg. Placement").frame(width: 120, alignment: .trailing)
                    Text("Placement Distribution").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Best tribes").frame(width: 160, alignment: .leading)
                }
                .font(.system(size: 14)).foregroundStyle(FS.text).padding(.horizontal, 16).frame(height: 32)

                ForEach(backend.tiers, id: \.name) { group in
                    Text(group.name).font(.system(size: 20, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 2)
                    ForEach(group.heroes) { hero in
                        Button { selectedHero = hero } label: { heroRow(hero) }.buttonStyle(.plain)
                    }
                }
                if backend.filteredHeroes.isEmpty {
                    Text("No heroes match these filters.").foregroundStyle(FS.textDim).padding(.top, 60)
                }
            }.padding(.bottom, 20)
        }
    }

    private func heroRow(_ hero: BGHero) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x384a77)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 50, height: 50)
                    .overlay(Text(String(hero.name.prefix(1))).font(.system(size: 21, weight: .bold)).foregroundStyle(FS.background))
                    .overlay(Circle().stroke(FS.accent.opacity(0.8), lineWidth: 2))
                VStack(alignment: .leading, spacing: 2) {
                    Text(hero.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(FS.accent)
                    Text("\(hero.gamesLabel) games").font(.system(size: 12)).foregroundStyle(FS.textDim)
                }
            }.frame(width: 290, alignment: .leading)
            VStack(alignment: .trailing, spacing: 1) {
                Text(hero.avgLabel).font(.system(size: 17)).monospacedDigit().foregroundStyle(FS.textBright)
                Text("—").font(.system(size: 11)).foregroundStyle(FS.textDim)
            }.frame(width: 120, alignment: .trailing)
            placementBars(hero.distribution).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(hero.bestTribes, id: \.self) { tribe in
                    Circle().fill(tribeColor(tribe)).frame(width: 28, height: 28)
                        .overlay(Text(String(tribe.prefix(1))).font(.system(size: 10, weight: .bold)).foregroundStyle(FS.background))
                        .overlay(Circle().stroke(FS.accent.opacity(0.6), lineWidth: 1))
                        .help(tribe)
                }
            }.frame(width: 160, alignment: .leading)
        }
        .padding(.horizontal, 16).frame(height: 78)
        .background(FS.surface.opacity(0.32), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
    }

    private func placementBars(_ distribution: [Double]) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(distribution.enumerated()), id: \.offset) { index, value in
                VStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xbc9ccf).opacity(0.85)).frame(width: 26, height: CGFloat(value) * 1.6)
                    Text("\(index + 1)").font(.system(size: 8)).foregroundStyle(FS.textDim)
                }
            }
        }.frame(height: 56, alignment: .bottom)
    }

    private func tribeColor(_ tribe: String) -> Color {
        switch tribe {
        case "Beasts": Color(hex: 0x789548)
        case "Dragons": Color(hex: 0xbc5e3f)
        case "Mechs": Color(hex: 0x6e8e9f)
        case "Murlocs": Color(hex: 0x4f8f6b)
        case "Undead": Color(hex: 0x6f6e8f)
        case "Demons": Color(hex: 0x8a4b58)
        case "Elementals": Color(hex: 0x3f86a3)
        case "Naga": Color(hex: 0x3e7960)
        case "Pirates": Color(hex: 0x8a6e43)
        case "Quilboar": Color(hex: 0x8d6655)
        default: FS.accent
        }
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

private struct BGHeroDetailView: View {
    let hero: BGHero
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Button(action: onBack) { Image(systemName: "chevron.left").font(.system(size: 21, weight: .semibold)).foregroundStyle(FS.accent) }.buttonStyle(.plain)
                    Text(hero.name).font(.system(size: 25, weight: .semibold)).foregroundStyle(FS.accent)
                    Spacer()
                    Text("UI-only mock detail").font(.system(size: 11)).foregroundStyle(FS.textDim)
                }
                HStack(spacing: 8) {
                    chip("All ranks"); chip("All anomalies"); chip("All tribes"); chip("Past 30 days"); Spacer()
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("General stats").font(.system(size: 22, weight: .medium)).foregroundStyle(FS.accent)
                    HStack(spacing: 28) {
                        generalMetric("Games played", "\(hero.gamesLabel)")
                        generalMetric("Avg. position", hero.avgLabel)
                        generalMetric("Top 1", String(format: "%.1f%%", hero.top1Rate))
                        generalMetric("Top 4", String(format: "%.1f%%", hero.top4Rate))
                        generalMetric("Avg. net MMR", "\(hero.netMmr >= 0 ? "+" : "")\(hero.netMmr)")
                    }
                }
                .padding(20).frame(maxWidth: 900, alignment: .leading)
                .background(FS.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.accent.opacity(0.6), lineWidth: 1))

                HStack(spacing: 24) {
                    Text("Strategies").font(.system(size: 15)).foregroundStyle(FS.textDim)
                    Text("Combat winrate").font(.system(size: 15, weight: .medium)).foregroundStyle(FS.accent)
                    Text("Warband stats").font(.system(size: 15)).foregroundStyle(FS.textDim)
                    Text("Last warbands").font(.system(size: 15)).foregroundStyle(FS.textDim)
                }
                Rectangle().fill(FS.line).frame(height: 1)
                Text("Combat winrate by turn · UI-only mock chart")
                    .font(.system(size: 15)).foregroundStyle(FS.textDim)
                    .frame(maxWidth: .infinity, minHeight: 300)
                    .background(FS.surface.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
                Text("Placement distribution · \(hero.distribution.map { String(format: "%.0f", $0) }.joined(separator: " / "))")
                    .font(.system(size: 15)).foregroundStyle(FS.textDim)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .background(FS.surface.opacity(0.25), in: RoundedRectangle(cornerRadius: 4))
            }.padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 30)
        }
    }

    private func chip(_ label: String) -> some View {
        HStack(spacing: 10) { Text(label).font(.system(size: 13)); Image(systemName: "triangle.fill").font(.system(size: 6)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent) }
            .foregroundStyle(FS.textBright).padding(.horizontal, 10).frame(height: 28)
            .background(FS.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.lineStrong, lineWidth: 1))
    }

    private func generalMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12)).foregroundStyle(FS.textDim)
            Text(value).font(.system(size: 21, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent)
        }
    }
}
