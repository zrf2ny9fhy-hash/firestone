import SwiftUI

struct ConstructedMetaDecksView: View {
    @EnvironmentObject private var backend: ConstructedMetaBackend
    @State private var selectedRow: MetaDeckRow?

    var body: some View {
        if let selectedRow {
            MetaDeckDetailView(row: selectedRow) { self.selectedRow = nil }
        } else {
            metaList
        }
    }

    private var metaList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                menu($backend.format, options: ["标准", "狂野", "幻变"], width: 90)
                menu($backend.patch, options: ["上个补丁", "最近 7 天", "最近 30 天"], width: 100)
                menu($backend.rank, options: ["前 2000 名传说", "前 500 名传说", "钻石"], width: 140)
                menu($backend.heroClass, options: ["全部职业", "战士", "法师", "潜行者"], width: 100)
                menu($backend.archetype, options: ["全部流派", "激怒战", "彩虹法师", "机械贼", "奥丁战"], width: 120)
                menu($backend.minGames, options: ["至少 200 场", "至少 1000 场", "至少 2000 场", "至少 3000 场"], width: 110)
                menu($backend.dust, options: ["全部尘量", "0 尘"], width: 90)
                Spacer()
                Toggle(isOn: $backend.conservativeWinrate) {
                    Text("保守胜率").font(.system(size: 13)).foregroundStyle(FS.textDim)
                }.toggleStyle(.switch).tint(FS.accentDeep)
            }

            if backend.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        HStack(spacing: 0) {
                            Text("职业").frame(width: 125, alignment: .leading)
                            Text("流派").frame(maxWidth: .infinity, alignment: .leading)
                            Text("尘量").frame(width: 80, alignment: .trailing)
                            Text("胜率").frame(width: 85, alignment: .trailing)
                            Text("场次").frame(width: 70, alignment: .trailing).padding(.trailing, 18)
                            Text("卡牌").frame(width: 130, alignment: .leading)
                        }
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(FS.textDim)
                        .padding(.horizontal, 16).frame(height: 34)

                        ForEach(backend.filteredRows) { row in
                            Button { selectedRow = row } label: { metaRow(row) }.buttonStyle(.plain)
                        }
                        if backend.filteredRows.isEmpty {
                            Text("没有符合筛选条件的环境套牌。").foregroundStyle(FS.textDim).padding(.top, 60)
                        }
                    }
                    .padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task {
            await backend.loadIfNeeded()
            if selectedRow == nil, let i = CommandLine.arguments.firstIndex(of: "--meta-id"),
               CommandLine.arguments.indices.contains(i + 1) {
                selectedRow = backend.rows.first { $0.id == CommandLine.arguments[i + 1] }
            }
        }
    }

    private func menu(_ selection: Binding<String>, options: [String], width: CGFloat) -> some View {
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

    private func metaRow(_ row: MetaDeckRow) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(LinearGradient(colors: [FS.accent, classColor(row.heroClass)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 45, height: 45)
                    .overlay(Text(String(row.heroClass.prefix(1))).font(.system(size: 17, weight: .bold)).foregroundStyle(FS.background))
                    .overlay(Circle().stroke(FS.accent.opacity(0.7), lineWidth: 2))
                Text(row.heroClass).font(.system(size: 12)).foregroundStyle(FS.text)
            }.frame(width: 125, alignment: .leading)
            Text(row.archetype).font(.system(size: 15)).foregroundStyle(FS.textBright).frame(maxWidth: .infinity, alignment: .leading)
            Text("\(row.cost)  ◈").font(.system(size: 14)).monospacedDigit().foregroundStyle(FS.text).frame(width: 80, alignment: .trailing)
            Text(row.winrateLabel).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent).frame(width: 85, alignment: .trailing)
            Text("\(row.games)").font(.system(size: 14)).monospacedDigit().foregroundStyle(FS.text).frame(width: 70, alignment: .trailing).padding(.trailing, 18)
            HStack(spacing: -8) {
                ForEach(0..<min(4, max(2, row.games / 800 + 1)), id: \.self) { index in
                    Circle().fill(LinearGradient(colors: [FS.accent.opacity(0.8), Color(hex: 0x2f6b7d)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 29, height: 29)
                        .overlay(Text("\(index + 1)").font(.system(size: 10, weight: .bold)).foregroundStyle(FS.background))
                        .overlay(Circle().stroke(FS.win.opacity(0.8), lineWidth: 1))
                }
            }.frame(width: 130, alignment: .leading)
        }
        .padding(.horizontal, 16).frame(height: 78)
        .background(FS.surface.opacity(0.36), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.45), lineWidth: 1))
    }

    private func classColor(_ heroClass: String) -> Color {
        switch heroClass {
        case "法师": Color(hex: 0x3a6fa8)
        case "潜行者": Color(hex: 0x53663a)
        case "战士": Color(hex: 0x7a4731)
        default: Color(hex: 0x624a4a)
        }
    }
}

private struct MetaDeckDetailView: View {
    let row: MetaDeckRow
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button(action: onBack) { Image(systemName: "chevron.left").font(.system(size: 22, weight: .semibold)).foregroundStyle(FS.accent) }.buttonStyle(.plain)
                    Text(row.archetype).font(.system(size: 25, weight: .semibold)).foregroundStyle(FS.accent)
                    Spacer()
                }
                HStack(spacing: 8) { miniFilter("上个补丁"); miniFilter("前 2000 名传说"); miniFilter("全部尘量"); Spacer() }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x3a6fa8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 70, height: 70)
                            .overlay(Text(String(row.heroClass.prefix(1))).font(.system(size: 28, weight: .bold)).foregroundStyle(FS.background))
                            .overlay(Circle().stroke(FS.accent, lineWidth: 2))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.archetype).font(.system(size: 25, weight: .medium)).foregroundStyle(FS.accent)
                            Text("类型  套牌列表      格式  \(row.detail.format)").font(.system(size: 12)).foregroundStyle(FS.text)
                            Text("场次  \(row.games)      胜率  \(row.winrateLabel)").font(.system(size: 12)).foregroundStyle(FS.text)
                        }
                        Spacer()
                        VStack(alignment:.leading, spacing: 8) {
                            Button("复制到《炉石传说》") {}.buttonStyle(.plain).foregroundStyle(FS.accent)
                            Button("在线查看") {}.buttonStyle(.plain).foregroundStyle(FS.accent)
                        }.font(.system(size: 13))
                    }
                }
                .padding(18).frame(maxWidth: 680, alignment: .leading)
                .background(FS.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(FS.accent.opacity(0.65), lineWidth: 1))

                HStack(spacing: 26) {
                    Text("卡牌").font(.system(size: 16, weight: .medium)).foregroundStyle(FS.accent)
                    lockedLabel("卡牌统计")
                    lockedLabel("对阵数据")
                }
                .padding(.top, 10)
                Rectangle().fill(FS.line).frame(height: 1)

                if row.detail.coreCards.isEmpty {
                    Text("这副环境套牌尚未录入模拟卡牌列表。").foregroundStyle(FS.textDim).padding(.vertical, 30)
                } else {
                    HStack(alignment: .top, spacing: 22) {
                        cardColumn("流派核心卡（\(row.detail.coreCards.count) 张）", cards: row.detail.coreCards)
                        cardColumn("移出卡牌（\(row.detail.removedCards.count) 张）", cards: row.detail.removedCards, tint: Color(hex: 0x6e4c8e))
                        cardColumn("加入卡牌（\(row.detail.addedCards.count) 张）", cards: row.detail.addedCards, tint: FS.accent)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 24)
        }
    }

    private func miniFilter(_ label: String) -> some View {
        HStack(spacing: 12) { Text(label).font(.system(size: 12)); Image(systemName: "triangle.fill").font(.system(size: 6)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent) }
            .foregroundStyle(FS.textBright).padding(.horizontal, 10).frame(height: 28)
            .background(FS.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.lineStrong, lineWidth: 1))
    }

    private func lockedLabel(_ label: String) -> some View {
        HStack(spacing: 5) { Image(systemName: "lock.fill").foregroundStyle(FS.accent); Text(label).foregroundStyle(FS.textDim) }.font(.system(size: 15))
    }

    private func cardColumn(_ title: String, cards: [MetaCardEntry], tint: Color = FS.surfaceRaised) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14)).foregroundStyle(FS.accent.opacity(0.8))
            ForEach(cards) { card in
                HStack(spacing: 6) {
                    Text("\(card.cost)").font(.system(size: 12, weight: .bold)).monospacedDigit().frame(width: 22, alignment: .trailing).foregroundStyle(FS.accent)
                    Text(card.name).font(.system(size: 13)).foregroundStyle(FS.textBright).lineLimit(1)
                    Spacer()
                    if card.isLegendary { Text("★").foregroundStyle(FS.accent) }
                    Text("×\(card.count)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent)
                }
                .padding(.horizontal, 6).frame(height: 27)
                .background(tint.opacity(0.45), in: RoundedRectangle(cornerRadius: 2))
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.line.opacity(0.6), lineWidth: 1))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
