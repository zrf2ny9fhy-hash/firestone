import SwiftUI

struct ConstructedStatsView: View {
    @EnvironmentObject private var backend: ConstructedStatsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                filterMenu($backend.format, ["All formats", "Standard", "Wild", "Twist"], 100)
                filterMenu($backend.time, ["All time", "Past 7 days", "Past 30 days"], 115)
                filterMenu($backend.rank, ["All ranks", "Diamond", "Legend"], 105)
                filterMenu($backend.deck, ["All decks", "Rainbow Mage", "Enrage Warrior"], 100)
                Image(systemName: "questionmark.circle").foregroundStyle(FS.accent.opacity(0.8)).font(.system(size: 17))
                Spacer()
                modeButton(.overview, symbol: "eye.fill", help: "Overview")
                modeButton(.matchups, symbol: "figure.fencing", help: "Matchups")
            }

            if backend.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if backend.mode == .overview {
                overview
            } else {
                matchups
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func filterMenu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        Menu {
            ForEach(options, id: \.self) { option in Button(option) { selection.wrappedValue = option } }
        } label: {
            HStack(spacing: 12) {
                Text(selection.wrappedValue).font(.system(size: 13)).foregroundStyle(FS.textBright).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "triangle.fill").font(.system(size: 6)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent)
            }
            .padding(.horizontal, 10).frame(width: width, height: 30)
            .background(FS.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.lineStrong, lineWidth: 1))
        }.menuStyle(.borderlessButton).fixedSize()
    }

    private func modeButton(_ mode: ConstructedStatsMode, symbol: String, help: String) -> some View {
        Button { backend.mode = mode } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(backend.mode == mode ? FS.accent : FS.textDim)
                .frame(width: 30, height: 30)
                .background(backend.mode == mode ? FS.surfaceRaised : .clear, in: RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    metric("Total games played", "\(backend.totalGames)")
                    metric("Total time played", backend.totalTime)
                    metric("Turns to win", String(format: "%.1f", backend.turnsToWin))
                    metric("Turns to lose", String(format: "%.1f", backend.turnsToLose))
                }
                HStack(spacing: 12) {
                    metric("Winrate", String(format: "%.1f%%", backend.winrate))
                    metric("Winrate (first)", String(format: "%.1f%%", backend.winrateFirst))
                    metric("Winrate (coin)", String(format: "%.1f%%", backend.winrateCoin))
                    Spacer(minLength: 0)
                }
                HStack(alignment: .top, spacing: 55) {
                    ClassPieView(title: "Player class breakdown", slices: backend.playerBreakdown)
                    ClassPieView(title: "Opponent class breakdown", slices: backend.opponentBreakdown)
                }
                .padding(.top, 14)
            }
            .padding(.bottom, 30)
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(label).font(.system(size: 15, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent)
        }
        .frame(maxWidth: .infinity, minHeight: 55)
        .background(FS.surface.opacity(0.35), in: RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.accent.opacity(0.65), lineWidth: 1))
    }

    private var matchups: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 30) {
                toggle("Show as %", $backend.showAsPercent)
                toggle("Going first only", $backend.goingFirstOnly)
                toggle("Coin only", $backend.coinOnly)
                Spacer()
            }.padding(.horizontal, 60).padding(.top, 3)

            ScrollView([.horizontal, .vertical]) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("").frame(width: 155)
                        ForEach(backend.classes) { cls in
                            Text(shortLabel(cls.label)).font(.system(size: 11, weight: .semibold)).foregroundStyle(FS.accent)
                                .frame(width: 74, height: 34)
                                .background(FS.surface.opacity(0.55))
                        }
                        Text("Total").frame(width: 90, height: 34).font(.system(size: 12)).foregroundStyle(FS.text)
                    }
                    ForEach(Array(backend.classes.enumerated()), id: \.element.id) { row, cls in
                        HStack(spacing: 0) {
                            Text(shortLabel(cls.label)).font(.system(size: 11, weight: .bold)).foregroundStyle(FS.accent)
                                .frame(width: 34, height: 42)
                            Text(cls.label).font(.system(size: 12)).foregroundStyle(FS.textBright).lineLimit(1).frame(width: 121, alignment: .leading)
                            ForEach(Array(backend.classes.enumerated()), id: \.element.id) { column, _ in
                                let record = backend.record(row: row, column: column)
                                let label = backend.cellLabel(record)
                                Text(label).font(.system(size: 12)).monospacedDigit()
                                    .foregroundStyle(recordColor(record, label: label))
                                    .frame(width: 74, height: 42)
                                    .background(FS.surface.opacity(0.28))
                                    .overlay(Rectangle().stroke(FS.line.opacity(0.35), lineWidth: 0.5))
                            }
                            let total = backend.rowTotal(row)
                            Text("\(total.wins) - \(total.losses)").font(.system(size: 12)).monospacedDigit().foregroundStyle(total.wins >= total.losses ? FS.win : FS.loss)
                                .frame(width: 90, height: 42).background(FS.surface.opacity(0.45))
                        }
                    }
                    HStack(spacing: 0) {
                        Text("Total").font(.system(size: 12, weight: .semibold)).foregroundStyle(FS.text)
                            .frame(width: 155, height: 36, alignment: .leading)
                        ForEach(Array(backend.classes.enumerated()), id: \.element.id) { column, _ in
                            let total = backend.columnTotal(column)
                            Text("\(total.wins) - \(total.losses)").font(.system(size: 12)).monospacedDigit().foregroundStyle(total.wins >= total.losses ? FS.win : FS.loss).frame(width: 74, height: 36)
                        }
                        let total = backend.grandTotal
                        Text("\(total.wins) - \(total.losses)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright).frame(width: 90, height: 36)
                    }.background(FS.surface.opacity(0.55))
                }
                .padding(.bottom, 20)
            }
        }
    }

    private func toggle(_ label: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(label).font(.system(size: 13)).foregroundStyle(FS.textDim) }
            .toggleStyle(.switch).tint(FS.accentDeep).controlSize(.small).fixedSize()
    }

    private func shortLabel(_ label: String) -> String {
        switch label {
        case "Death Knight": "DK"
        case "Druid": "Dr"
        case "Hunter": "Hu"
        case "Mage": "Ma"
        case "Paladin": "Pa"
        case "Priest": "Pr"
        case "Rogue": "Ro"
        case "Shaman": "Sh"
        case "Warlock": "Lo"
        case "Warrior": "Wa"
        case "Demon Hunter": "DH"
        default: String(label.prefix(2))
        }
    }

    private func recordColor(_ record: MatchupRecord?, label: String) -> Color {
        guard let record, record.games > 0 else { return FS.textDim }
        if backend.showAsPercent { return record.winrate >= 50 ? FS.accent : FS.loss }
        return record.wins >= record.losses ? FS.win : FS.loss
    }
}

private struct ClassPieView: View {
    let title: String
    let slices: [ClassBreakdownSlice]

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 20, weight: .medium)).foregroundStyle(FS.accent)
            PieChart(slices: slices).frame(width: 300, height: 300)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 5) {
                ForEach(slices) { slice in
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: slice.colorHex)).frame(width: 13, height: 13)
                        Text(slice.label).font(.system(size: 12)).foregroundStyle(FS.text)
                    }
                }
            }.frame(width: 300, alignment: .leading)
        }
    }
}

private struct PieChart: View {
    let slices: [ClassBreakdownSlice]

    var body: some View {
        Canvas { context, size in
            let total = slices.reduce(0) { $0 + $1.value }
            guard total > 0 else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * 0.47
            var start = Angle.degrees(-90)
            for slice in slices {
                let end = Angle.degrees(start.degrees + slice.value / total * 360)
                var path = Path()
                path.move(to: center)
                path.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
                path.closeSubpath()
                context.fill(path, with: .color(Color(hex: slice.colorHex)))
                start = end
            }
        }
    }
}
