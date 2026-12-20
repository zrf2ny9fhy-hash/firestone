import SwiftUI

struct ShellView: View {
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        ZStack(alignment: .bottom) {
            FS.background.ignoresSafeArea()
            HStack(spacing: 0) {
                NavigationRail()
                VStack(spacing: 0) {
                    TopTabs()
                    Rectangle().fill(FS.line).frame(height: 1)
                    pageBody
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            if let toast = store.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FS.textBright)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(FS.surfaceRaised, in: Capsule())
                    .overlay(Capsule().stroke(FS.accent.opacity(0.5), lineWidth: 1))
                    .padding(.bottom, 22)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: store.toast)
    }

    @ViewBuilder private var pageBody: some View {
        if store.section == .profile {
            ProfileView(tabID: store.activeTabID)
        } else if store.section == .constructed && store.activeTabID == "decks" {
            ConstructedDecksView()
        } else if store.section == .constructed && store.activeTabID == "meta-decks" {
            ConstructedMetaDecksView()
        } else if store.section == .constructed && store.activeTabID == "stats" {
            ConstructedStatsView()
        } else if store.section == .constructed && store.activeTabID == "ranking" {
            ConstructedRankingView()
        } else if store.section == .general {
            SettingsMockView()
        } else {
            ModulePlaceholderView(section: store.section, tab: store.activeTab)
        }
    }
}

private struct NavigationRail: View {
    @EnvironmentObject private var store: PrototypeStore
    @State private var hovered: AppSection?

    var body: some View {
        VStack(spacing: 0) {
            FSIcon(name: "firestone_logo_no_text", size: 42)
                .frame(width: 48, height: 48)
                .padding(.top, 14)
                .accessibilityLabel("Firestone")

            Rectangle().fill(FS.line).frame(width: 32, height: 1).padding(.vertical, 10)

            ForEach(Array(AppSection.rail.enumerated()), id: \.element.id) { index, section in
                railButton(section)
                if [5, 8, 10, 11].contains(index) {
                    Rectangle().fill(FS.line).frame(width: 46, height: 1).padding(.vertical, 5)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(width: 76)
        .background(FS.rail)
        .overlay(alignment: .trailing) { Rectangle().fill(FS.line).frame(width: 1) }
    }

    @ViewBuilder private func railButton(_ section: AppSection) -> some View {
        let selected = store.section == section
        Button {
            store.select(section: section)
        } label: {
            ZStack {
                if selected {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(FS.surfaceRaised)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(FS.accent).frame(width: 2, height: 28)
                        }
                }
                if let asset = section.iconAsset {
                    FSIcon(name: asset, size: 30)
                        .opacity(selected ? 1.0 : (hovered == section ? 0.95 : 0.72))
                } else if let symbol = section.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: section == .login ? 27 : 19, weight: .semibold))
                        .foregroundStyle(section == .login ? FS.accent.opacity(0.85) : FS.accent)
                        .opacity(selected ? 1 : 0.76)
                }
            }
            .frame(width: 54, height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(RailButtonStyle())
        .onHover { hovered = $0 ? section : (hovered == section ? nil : hovered) }
        .help(section.title)
        .accessibilityLabel(section.title)
    }
}

private struct RailButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1.0)
    }
}

private struct TopTabs: View {
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 24) {
                    ForEach(store.tabs) { tab in
                        let selected = tab.id == store.activeTabID
                        Button { store.selectTab(tab) } label: {
                            VStack(spacing: 7) {
                                Text(tab.title)
                                    .font(.system(size: 15, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? FS.textBright : FS.textDim)
                                    .lineLimit(1)
                                Rectangle()
                                    .fill(selected ? FS.accent : .clear)
                                    .frame(height: 2)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                        .help(tab.title)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Button { store.flash("分享 / 截图是模拟操作") } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(FS.text)
                }
                .buttonStyle(.plain)
                .help("分享")
                .accessibilityLabel("分享")
                Button { store.select(section: .general) } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(FS.text)
                }
                .buttonStyle(.plain)
                .help("设置")
                .accessibilityLabel("设置")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 10)
    }
}

private struct ProfileView: View {
    let tabID: String
    var body: some View {
        if tabID == "match-stats" {
            MatchStatsView()
        } else {
            XPGraphMockView()
        }
    }
}

private struct MatchStatsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    ModeCard(title: "排位", symbol: "shield.lefthalf.filled", winrate: "54.2%", matches: "2457 - 2077", tint: FS.accent, selected: true)
                    ModeCard(title: "竞技场", symbol: "trophy.fill", winrate: "62.8%", matches: "658 - 389", tint: Color(hex: 0xe6ad5d), selected: false)
                    ModeCard(title: "酒馆战棋", symbol: "crown.fill", winrate: "-", matches: "0 - 0", tint: Color(hex: 0xe6ad5d), foot: "0 次第一", selected: false)
                    ModeCard(title: "对决模式", symbol: "figure.fencing", winrate: "43.8%", matches: "231 - 296", tint: Color(hex: 0xd98484), selected: false)
                }

                VStack(spacing: 0) {
                    tableHeader
                    ForEach(Array(MockData.classRows.enumerated()), id: \.element.id) { index, row in
                        statsRow(row, dark: index % 2 == 0)
                    }
                }
                .background(FS.surface.opacity(0.42), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.line.opacity(0.7), lineWidth: 1))

                Text("仅 UI 原型 · 示例数据来自 Firestone 对局统计参考截图")
                    .font(.system(size: 11))
                    .foregroundStyle(FS.textDim)
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }

    private var tableHeader: some View {
        HStack(spacing: 0) {
            Text("职业").frame(width: 290, alignment: .leading)
            Text("胜率").frame(width: 140, alignment: .trailing)
            Text("总场次").frame(width: 180, alignment: .trailing)
            Text("胜场").frame(width: 120, alignment: .trailing)
            Text("败场").frame(width: 120, alignment: .trailing)
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(FS.text)
        .padding(.horizontal, 20).frame(height: 46)
    }

    private func statsRow(_ row: MatchClassRow, dark: Bool) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                Circle()
                    .fill(LinearGradient(colors: [FS.accent.opacity(0.9), FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 32, height: 32)
                    .overlay(Text(String(row.name.prefix(1))).font(.system(size: 14, weight: .bold)).foregroundStyle(FS.background))
                Text(row.name).font(.system(size: 16, weight: .medium)).foregroundStyle(FS.textBright)
            }
            .frame(width: 290, alignment: .leading)
            Text(row.winrate).foregroundStyle(row.good ? FS.win : FS.loss).frame(width: 140, alignment: .trailing)
            Text(row.matches).foregroundStyle(FS.textBright).frame(width: 180, alignment: .trailing)
            Text(row.wins).foregroundStyle(FS.win).frame(width: 120, alignment: .trailing)
            Text(row.losses).foregroundStyle(FS.loss).frame(width: 120, alignment: .trailing)
        }
        .font(.system(size: 15).monospacedDigit())
        .padding(.horizontal, 20).frame(height: 45)
        .background(dark ? FS.surface.opacity(0.62) : Color.clear)
    }
}

private struct ModeCard: View {
    let title: String
    let symbol: String
    let winrate: String
    let matches: String
    var tint: Color
    var foot: String? = nil
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 16, weight: .medium)).foregroundStyle(FS.accent)
                .frame(maxWidth: .infinity)
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(LinearGradient(colors: [FS.textBright, tint], startPoint: .top, endPoint: .bottom))
                .frame(height: 70).frame(maxWidth: .infinity)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("胜率").font(.system(size: 12)).foregroundStyle(FS.textDim)
                    Text(winrate).font(.system(size: 18, weight: .bold)).monospacedDigit()
                        .foregroundStyle(winrate == "-" ? FS.loss : (winrate.hasPrefix("5") || winrate.hasPrefix("6") ? FS.win : FS.loss))
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 5) {
                    Text("对局").font(.system(size: 12)).foregroundStyle(FS.textDim)
                    Text(matches).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(FS.text)
                    if let foot { Text(foot).font(.system(size: 12, weight: .semibold)).foregroundStyle(FS.win) }
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 185, alignment: .topLeading)
        .background(LinearGradient(colors: [FS.surfaceRaised.opacity(0.95), FS.surface.opacity(0.8)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? FS.accent.opacity(0.8) : FS.lineStrong.opacity(0.7), lineWidth: 1))
    }
}

private struct XPGraphMockView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("经验曲线").font(.system(size: 30, weight: .bold)).foregroundStyle(FS.textBright)
                Text("仅 UI 的占位页面。图表形状为模拟数据。")
                    .foregroundStyle(FS.textDim)
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach(Array([18.0, 28, 24, 37, 46, 43, 58, 63, 70, 72, 69, 80].enumerated()), id: \.offset) { index, value in
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 3).fill(FS.accent.opacity(0.8)).frame(height: CGFloat(value) * 2.4)
                            Text("\(index + 1)").font(.system(size: 10)).foregroundStyle(FS.textDim)
                        }
                    }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .center)
                .background(FS.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(24)
        }
    }
}

private struct ModulePlaceholderView: View {
    let section: AppSection
    let tab: PageTab

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text(section.title).font(.system(size: 32, weight: .bold)).foregroundStyle(FS.textBright)
                    Text("/").foregroundStyle(FS.textDim)
                    Text(tab.title).font(.system(size: 20, weight: .medium)).foregroundStyle(FS.accent)
                    Spacer()
                    Text("仅 UI · 模拟路由").font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(FS.surfaceRaised, in: Capsule()).foregroundStyle(FS.textDim)
                }
                Text(placeholderDescription)
                    .font(.system(size: 14)).foregroundStyle(FS.text).fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    filterPill("全部地区")
                    filterPill("最近 30 天")
                    filterPill("全部职业")
                    Spacer()
                }

                HStack(spacing: 14) {
                    Kpi(label: "样本", value: "1,248")
                    Kpi(label: "胜率", value: "54.2%")
                    Kpi(label: "最后更新", value: "今天")
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(tab.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(FS.textBright)
                        Spacer()
                        Button("刷新") { }.buttonStyle(.plain).foregroundStyle(FS.accent)
                    }
                    ForEach(0..<4) { i in
                        HStack {
                            Circle().fill(FS.accent.opacity(0.35)).frame(width: 24, height: 24)
                            Text("\(section.title) · \(tab.title) · 模拟行 \(i + 1)")
                                .foregroundStyle(FS.text)
                            Spacer()
                            Text(["62.4%", "57.1%", "51.8%", "46.3%"][i]).monospacedDigit()
                                .foregroundStyle(i < 2 ? FS.win : FS.loss)
                        }
                        .padding(.horizontal, 12).frame(height: 40)
                        .background(FS.surface.opacity(0.52), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(16)
                .background(FS.surface.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(FS.line.opacity(0.8), lineWidth: 1))
            }
            .padding(24)
        }
    }

    private var placeholderDescription: String {
        switch section {
        case .constructed: "来自 UI 参考图的套牌列表、统计与环境标签页。此页所有行和数字均为模拟数据。"
        case .battlegrounds: "酒馆战棋模块：按 16.12.8 参考图提供 9 个顶部标签页；源码枚举的其它个人/环境分类保留在路由表中。"
        case .arena: "竞技场场次、统计、职业梯队、卡牌统计与高胜场次，带筛选。"
        case .duels: "对决模式 标签页由 OCR 还原：我的场次、我的套牌、英雄、宝藏等。"
        case .tavernBrawl: "乱斗模式仅有一张参考截图，因此只提供环境页面。"
        case .mercenaries: "佣兵战纪进度与队伍页面。"
        case .replays: "对局回放列表 → 对局详情 → 回放 / 统计标签页。"
        case .achievements: "成就分类、列表与下钻。"
        case .collection: "卡牌、卡背、英雄皮肤、幸运币与卡包标签页。"
        case .communities: "图库没有参考截图；路由来自源码菜单，不声明像素一致。"
        case .streams: "直播列表卡片；观众数为模拟数据。"
        case .live: "实时浮层入口（仅 UI 预览）。"
        case .premium: "会员对决页面来自图库；旧页面标记为已弃用。"
        case .login: "账号 / 登录面板（模拟）。"
        case .general, .profile: ""
        }
    }

    private func filterPill(_ label: String) -> some View {
        Text(label).font(.system(size: 13)).foregroundStyle(FS.textBright)
            .padding(.horizontal, 12).frame(height: 30)
            .background(FS.surface, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(FS.line, lineWidth: 1))
    }

    private func Kpi(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 12)).foregroundStyle(FS.textDim)
            Text(value).font(.system(size: 24, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(FS.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.line, lineWidth: 1))
    }
}

private struct SettingsMockView: View {
    @State private var opacity = 0.94
    @State private var grouped = true
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("设置").font(.system(size: 32, weight: .bold)).foregroundStyle(FS.textBright)
                Text("仅 UI 的模拟控件，不会修改系统或游戏。")
                    .foregroundStyle(FS.textDim)
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("按区域分组", isOn: $grouped)
                    Toggle("显示未知卡牌", isOn: .constant(true))
                    HStack {
                        Text("浮层不透明度")
                        Slider(value: $opacity, in: 0.55...1.0).frame(width: 300)
                        Text("\(Int(opacity * 100))%").monospacedDigit().foregroundStyle(FS.accent)
                    }
                    HStack {
                        Text("语言").foregroundStyle(FS.text)
                        Spacer()
                        Text("简体中文（模拟）").foregroundStyle(FS.accent)
                    }
                    Button("恢复默认") { }.buttonStyle(.borderedProminent).tint(FS.accentDeep)
                }
                .padding(20).background(FS.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(FS.line, lineWidth: 1))
            }
            .padding(24)
        }
    }
}
