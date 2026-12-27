import SwiftUI

struct ConstructedStatsView: View {
    @EnvironmentObject private var backend: ConstructedStatsBackend
    @ObservedObject private var hub = IndependentStats.shared
    @State private var showOpening = false
    @State private var region = "所有地区"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    filterMenu($region, ["所有地区", "中国", "亚太", "欧洲", "美洲"], 196)
                    filterMenu($backend.format, ["所有模式", "标准模式", "狂野模式", "幻变模式"], 196)
                    filterMenu($backend.time, ["所有时段的数据", "过去30天", "过去7天"], 228)
                    filterMenu($backend.rank, ["所有分段", "青铜", "白银", "黄金", "白金", "钻石", "传说", "无排名", "未知"], 150)
                    Spacer()
                    modeButton(.overview, symbol: "eye.fill", help: "Overview")
                    modeButton(.matchups, symbol: "figure.fencing", help: "Matchups")
                }.zIndex(3)
                HStack(spacing: 10) {
                    filterMenu($backend.deck, backend.deckOptions, 196)
                    Button(hub.uses(.constructed) ? "Firestone · 起手留牌" : "独立统计 · 起手留牌") { showOpening = true }.buttonStyle(.plain).foregroundStyle(FS.accent)
                    Spacer()
                }.zIndex(2)
            }.zIndex(100)

            if backend.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if backend.mode == .overview {
                overview
            } else {
                matchups
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .sheet(isPresented:$showOpening) {
            VStack {
                HStack { Text("天梯起手留牌").font(.headline); Spacer(); Button("完成") { showOpening = false }.keyboardShortcut(.cancelAction) }
                if hub.uses(.constructed) { FirestoneOpeningTable() } else { SharedCardTable(arena:false) }
            }.padding(20).frame(width:850,height:580).background(FS.background)
        }
        .task { await backend.loadIfNeeded() }
    }

    private func filterMenu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        FSFilterMenu(selection: selection, options: options, width: width)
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
        FSPageScroll {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    metric("对战场数", "\(backend.totalGames)")
                    metric("游戏时长", backend.totalGames == 0 ? "0 秒" : backend.totalTime)
                    metric("胜局回合数", backend.turnsToWin > 0 ? String(format: "%.1f", backend.turnsToWin) : "-")
                }
                HStack(spacing: 12) {
                    metric("败局回合数", backend.turnsToLose > 0 ? String(format: "%.1f", backend.turnsToLose) : "-")
                    metric("胜率", backend.totalGames > 0 ? String(format: "%.1f%%", backend.winrate) : "-%")
                    metric("先手胜率", backend.totalGames > 0 ? String(format: "%.1f%%", backend.winrateFirst) : "-%")
                }
                HStack(spacing: 12) {
                    metric("后手胜率", backend.totalGames > 0 ? String(format: "%.1f%%", backend.winrateCoin) : "-%")
                    Spacer(minLength: 0)
                }
                HStack(alignment: .top, spacing: 55) {
                    ClassPieView(title: "己方职业明细", slices: backend.playerBreakdown)
                    ClassPieView(title: "对手职业明细", slices: backend.opponentBreakdown)
                }
                .padding(.top, 14)
            }
            .padding(.bottom, 30)
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(label).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright)
            Text(value).font(FSFont.ui(17, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent)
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

            FSPageScroll([.horizontal, .vertical]) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Text("").frame(width: 155)
                        ForEach(backend.classes) { cls in
                            Text(shortLabel(cls.label)).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.accent)
                                .frame(width: 74, height: 34)
                                .background(FS.surface.opacity(0.55))
                        }
                        Text("Total").frame(width: 90, height: 34).font(FSFont.ui(12)).foregroundStyle(FS.text)
                    }
                    ForEach(Array(backend.classes.enumerated()), id: \.element.id) { row, cls in
                        HStack(spacing: 0) {
                            Text(shortLabel(cls.label)).font(FSFont.ui(11, weight: .bold)).foregroundStyle(FS.accent)
                                .frame(width: 34, height: 42)
                            Text(cls.label).font(FSFont.ui(12)).foregroundStyle(FS.textBright).lineLimit(1).frame(width: 121, alignment: .leading)
                            ForEach(Array(backend.classes.enumerated()), id: \.element.id) { column, _ in
                                let record = backend.record(row: row, column: column)
                                let label = backend.cellLabel(record)
                                Text(label).font(FSFont.ui(12)).monospacedDigit()
                                    .foregroundStyle(recordColor(record, label: label))
                                    .frame(width: 74, height: 42)
                                    .background(FS.surface.opacity(0.28))
                                    .overlay(Rectangle().stroke(FS.line.opacity(0.35), lineWidth: 0.5))
                            }
                            let total = backend.rowTotal(row)
                            Text("\(total.wins) - \(total.losses)").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(total.wins >= total.losses ? FS.win : FS.loss)
                                .frame(width: 90, height: 42).background(FS.surface.opacity(0.45))
                        }
                    }
                    HStack(spacing: 0) {
                        Text("Total").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.text)
                            .frame(width: 155, height: 36, alignment: .leading)
                        ForEach(Array(backend.classes.enumerated()), id: \.element.id) { column, _ in
                            let total = backend.columnTotal(column)
                            Text("\(total.wins) - \(total.losses)").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(total.wins >= total.losses ? FS.win : FS.loss).frame(width: 74, height: 36)
                        }
                        let total = backend.grandTotal
                        Text("\(total.wins) - \(total.losses)").font(FSFont.ui(12, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright).frame(width: 90, height: 36)
                    }.background(FS.surface.opacity(0.55))
                }
                .padding(.bottom, 20)
            }
        }
    }

    private func toggle(_ label: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(label).font(FSFont.ui(13)).foregroundStyle(FS.textDim) }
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
            Text(title).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
            PieChart(slices: slices).frame(width: 300, height: 300)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 5) {
                ForEach(slices) { slice in
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: slice.colorHex)).frame(width: 13, height: 13)
                        Text(slice.label).font(FSFont.ui(12)).foregroundStyle(FS.text)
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

private struct FirestoneOpeningTable:View {
    @ObservedObject var model = LiveOverlay.shared
    @ObservedObject var feed = FirestoneMulliganBackend.shared
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Firestone · 传说 · 最近补丁 · "+(model.selected?.name ?? "请先在炉石中选择套牌")).foregroundStyle(FS.accent)
            if feed.loading { ProgressView() }
            else if !model.openingRequest.isEmpty && feed.applies(to:model.selected) {
                Text("\(feed.archetype) · \(feed.games) 场 · 影响为换牌后在手胜率相对套牌类型胜率的差值")
                ScrollView {
                    ForEach((model.selected?.cards.keys.map { $0 } ?? []).sorted(),id:\.self) { id in
                        HStack {
                            Text(OfficialCardCatalog.shared.name(id) ?? id)
                            Spacer()
                            if let rate = feed.rates[id] {
                                Text("起手 \(rate.games) 次")
                                Text(String(format:"留牌 %.1f%%",rate.kept)).frame(width:115)
                                Text(rate.impact.map { String(format:"%+.1f 个百分点",$0) } ?? "—").frame(width:115)
                            } else { Text("无样本") }
                        }.padding(8).background(FS.surface)
                    }
                }
            } else if let source = model.independentOpening, let deck = model.selected {
                Text((feed.loadError ?? "暂无匹配数据") + " · 备用来源 " + source.label)
                ScrollView {
                    ForEach(deck.cards.keys.sorted(),id:\.self) { id in
                        HStack {
                            Text(OfficialCardCatalog.shared.name(id) ?? id)
                            Spacer()
                            if let rate = source.opening(id) {
                                Text(String(format:"起手 %d 次 · 留牌 %.1f%%",rate.games,rate.kept))
                            } else { Text("暂无样本") }
                        }.padding(8).background(FS.surface)
                    }
                }
            } else { Text(model.openingRequest.isEmpty ? "请选中标准或狂野套牌并恢复默认留牌筛选" : feed.loadError ?? "没有匹配的套牌数据") }
            Spacer()
        }.frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(FS.text)
        .task(id:model.openingRequest) { await model.loadOpeningStats() }
    }
}
