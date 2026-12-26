import SwiftUI

struct ShellView: View {
    @EnvironmentObject private var store: PrototypeStore

    @EnvironmentObject private var library:ReferenceLibraryBackend
    @EnvironmentObject private var meta:ConstructedMetaBackend
    @EnvironmentObject private var replays:ReplaysBackend
    @ObservedObject private var prefs = SettingsCenterBackend.shared

    var body: some View {
        GeometryReader { geo in
            let designWidth: CGFloat = max(1512, geo.size.width)
            let scale = min(1, geo.size.width / 1512)
            let designHeight = geo.size.height / max(scale, 0.01)
            Group {
                if store.section == .general {
                    SettingsCenterView(close:{ store.back() })
                } else {
                    content
                }
            }
            .frame(width: designWidth, height: designHeight, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
        }
        .onAppear {
            configureWindowOnLaunch()
            let lib = library, decks = meta, history = replays
            store.openSettings = { SettingsWindow.show(lib,decks,history) }
            SettingsWindow.onLaunch()
        }
        .onChange(of:prefs.flag("closeToTray",false)) { enabled in
            if let window = NSApp.windows.first(where:{ $0.title == "Firestone" }) {
                FirestoneTray.shared.configure(enabled, window:window)
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didTerminateApplicationNotification)) { event in
            guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == "unity.Blizzard Entertainment.Hearthstone",
                  prefs.flag("showSessionRecapOnExit",false) else { return }
            store.select(section:.replays)
            NSApp.windows.first(where:{ $0.title == "Firestone" })?.makeKeyAndOrderFront(nil)
        }
    }

    private var content: some View {
        ZStack(alignment: .bottom) {
            FS.background.ignoresSafeArea()
            if store.section == .arena || (store.section == .constructed && ["decks","stats","ranking"].contains(store.activeTabID)) { ModeArtwork(arena:true) }
            HStack(spacing: 0) {
                NavigationRail()
                VStack(spacing: 0) {
                    TopTabs()
                    Rectangle().fill(FS.line).frame(height: 1)
                    mainPageBody
                        .background(GeometryReader { geo in
                            if CommandLine.arguments.contains("--mode-check") {
                                let route = store.section.id + "/" + store.activeTabID
                                Color.clear.onAppear { SettingsCheck.mounted[route] = geo.size }
                                    .onChange(of:geo.size) { SettingsCheck.mounted[route] = $0 }.id(route)
                            }
                        })
                        .scrollIndicators(store.section == .battlegrounds ? .hidden : .automatic)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.top, 8)
                }
            }
            if prefs.flag("setAllNotifications"), let toast = store.toast {
                Text(toast)
                    .font(FSFont.ui(13, weight: .semibold))
                    .foregroundStyle(FS.textBright)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(FS.surfaceRaised, in: Capsule())
                    .overlay(Capsule().stroke(FS.accent.opacity(0.5), lineWidth: 1))
                    .scaleEffect(prefs.factor("notificationsScale"),anchor:toastCorner == .topLeading || toastCorner == .bottomLeading ? .leading : .trailing)
                    .padding(22)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:toastCorner)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: store.toast)
        .font(FSFont.ui(13))
    }

    private var toastCorner:Alignment {
        switch prefs.choices["notificationsPosition"] {
        case "右上": return .topTrailing
        case "左上": return .topLeading
        case "左下": return .bottomLeading
        default: return .bottomTrailing
        }
    }
    private func configureWindowOnLaunch() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let w = NSApp.windows.first(where: { $0.title == "Firestone" }) else { return }
            // SwiftUI seeds minSize from the restored window size (e.g. 980×712) at launch,
            // which prevents shrinking further. Reset both minimums so the scaled layout can
            // be resized down freely (the whole page scales proportionally with width).
            FirestoneTray.shared.configure(prefs.flag("closeToTray",false), window:w)
            w.minSize = NSSize(width: 480, height: 360)
            w.contentMinSize = NSSize(width: 480, height: 360)
        }
    }

    @ViewBuilder private var mainPageBody: some View {
        if store.section == .constructed && ["decks", "stats", "ranking"].contains(store.activeTabID) {
            ZStack(alignment: .trailing) {
                pageBody.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.trailing, 420)
                ConstructedReplaySidebar().frame(width: 420).frame(maxHeight: .infinity)
            }
        } else {
            pageBody
        }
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
        } else if store.section == .constructed && store.activeTabID == "deckbuilder" {
            ConstructedDeckbuilderView()
        } else if store.section == .constructed && store.activeTabID == "card-library" {
            ConstructedCardLibraryView()
        } else if store.section == .constructed && store.activeTabID == "tracker" {
            ConstructedTrackerView()
        } else if store.section == .battlegrounds && !["hero-library","meta-trinkets","minion-library"].contains(store.activeTabID) {
            BGWorkspace(tab:store.activeTabID).id(store.activeTabID)
        } else if store.section == .arena && store.activeTabID == "arena-runs" {
            ArenaRunsView()
        } else if store.section == .arena && store.activeTabID == "arena-stats" {
            ArenaStatsView()
        } else if store.section == .arena && store.activeTabID == "class-tier-list" {
            ArenaTierListView()
        } else if store.section == .arena && store.activeTabID == "card-stats" {
            ArenaCardStatsView()
        } else if store.section == .arena && store.activeTabID == "arena-high-wins-runs" {
            ArenaHighWinsView()
        } else if store.section == .replays && store.activeTabID == "list" {
            ReplaysListView()
        } else if store.section == .achievements {
            AccountProgressView(section:"achievements",title:"成就")
        } else if store.section == .tavernBrawl {
            TavernBrawlMetaView()
        } else if store.section == .mercenaries {
            MercenariesProgressionView()
        } else if store.section == .streams && store.activeTabID == "live-streams" {
            LiveStreamsView()
        } else if store.section == .collection {
            AccountProgressView(section:store.activeTabID,title:store.tabs.first { $0.id == store.activeTabID }?.title ?? "收藏")
                .id(store.activeTabID)
        } else if store.section == .arena && store.activeTabID == "card-library" {
            ReferenceCardLibraryView()
        } else if store.section == .battlegrounds && store.activeTabID == "hero-library" {
            ReferenceHeroLibraryView()
        } else if store.section == .battlegrounds && store.activeTabID == "meta-trinkets" {
            ReferenceTrinketLibraryView()
        } else if store.section == .battlegrounds && store.activeTabID == "minion-library" {
            ReferenceMinionLibraryView()
        } else if store.section == .constructed && store.activeTabID == "meta-archetypes" {
            ConstructedMetaArchetypesLockedView()
        } else if store.section == .communities && store.activeTabID == "my-communities" {
            CommunitiesMyView()
        } else if store.section == .communities && store.activeTabID == "manage" {
            CommunitiesManageView()
        } else if store.section == .premium && store.activeTabID == "duels" {
            VStack(spacing:16) {
                Text("高级会员").font(FSFont.ui(21)).foregroundStyle(FS.accent)
                Text("此版本尚未接入原版会员购买和权益验证。").foregroundStyle(FS.text)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if store.section == .login && store.activeTabID == "account" {
            VStack(spacing:16) {
                Text("账号与数据").font(FSFont.ui(21)).foregroundStyle(FS.accent)
                Text("当前使用本机战绩和独立的 Cloudflare 同步。尚未接入原版账号登录。").foregroundStyle(FS.text)
                Button("管理云端战绩") { CloudHistory.shared.show(library) }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if store.section == .live && store.activeTabID == "overview" {
            MatchSimulationView()
        } else if store.section == .general {
            SettingsCenterView(close:{ store.back() })
        } else {
            EmptyView()
        }
    }
}

private struct NavigationRail: View {
    @EnvironmentObject private var store: PrototypeStore
    @State private var hovered: AppSection?

    var body: some View {
        GeometryReader { size in
            ScrollView(.vertical,showsIndicators:false) {
                VStack(spacing: 0) {
                    FSIcon(name: "firestone_logo_no_text", size: 42)
                        .frame(width: 48, height: 48)
                        .padding(.top, 14)
                        .accessibilityLabel("Firestone")

                    Rectangle().fill(FS.line).frame(width: 32, height: 1).padding(.vertical, 10)

                    ForEach(Array(AppSection.rail.enumerated()), id: \.element.id) { index, section in
                        if section == .premium { Spacer(minLength: 0) }
                        railButton(section)
                        if [4, 7, 10, 11].contains(index) {
                            Rectangle().fill(FS.line).frame(width: 46, height: 1).padding(.vertical, 5)
                        }
                    }
                }
                .frame(minHeight:size.size.height)
            }
        }
        .frame(width: 68)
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
                    Rectangle()
                        .fill(FS.surfaceRaised.opacity(0.62))
                        .overlay(alignment: .trailing) {
                            Rectangle().fill(FS.accent).frame(width: 2, height: 50)
                        }
                }
                if let asset = section.iconAsset {
                    FSIcon(name: asset, size: 30)
                        .opacity(selected ? 1.0 : (hovered == section ? 0.95 : 0.72))
                } else if let symbol = section.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: section == .login ? 29 : 22, weight: .semibold))
                        .foregroundStyle(section == .login ? FS.accent.opacity(0.85) : FS.accent)
                        .opacity(selected ? 1 : 0.76)
                }
            }
            .frame(width: 68, height: 48)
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
    @ObservedObject private var prefs = SettingsCenterBackend.shared
    var body: some View {
        VStack(spacing: 3) {
            FirestoneToolbar { store.select(section: .general) }
            tabs
        }
    }

    private var tabs: some View {
        HStack(alignment: .bottom, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 24) {
                    ForEach(store.section == .replays ? [] : store.tabs) { tab in
                        let selected = tab.id == store.activeTabID
                        Button { store.selectTab(tab) } label: {
                            VStack(spacing: 7) {
                                HStack(spacing: 4) {
                                    if tab.locked {
                                        Image(systemName: "lock.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(FS.accent)
                                    }
                                    Text(tab.title)
                                        .font(FSFont.ui(15, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? FS.accent : FS.tabInactive)
                                        .lineLimit(1)
                                }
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
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }
}

// A real row in the content area. A negative offset can put the controls in
// the macOS window drag region even though their glyphs remain visible.
struct FirestoneToolbar: View {
    let settings: () -> Void
    @ObservedObject private var prefs = SettingsCenterBackend.shared
    @State private var active: Tool?
    @State private var message = ""

    enum Tool: String, CaseIterable {
        case share = "分享", bug = "报告问题", gear = "设置", help = "帮助", discord = "Discord", site = "官网"
        var address: String {
            switch self {
            case .share: return "https://github.com/zrf2ny9fhy-hash/firestone/releases/latest"
            case .bug: return "https://github.com/zrf2ny9fhy-hash/firestone/issues/new"
            case .help: return "https://github.com/zrf2ny9fhy-hash/firestone#readme"
            case .discord: return "https://discord.gg/vKeB3gnKTy"
            case .site: return "https://www.firestoneapp.com"
            case .gear: return ""
            }
        }
        var action: String {
            switch self {
            case .share: return "查看最新版"
            case .bug: return "打开 GitHub 反馈页"
            case .help: return "查看使用说明"
            case .discord: return "打开社区邀请"
            case .site: return "打开 Firestone 官网"
            case .gear: return rawValue
            }
        }
    }
    @ViewBuilder private func glyph(_ tool: Tool) -> some View {
        switch tool {
        case .share: ShareNetworkGlyph().frame(width:22,height:22)
        case .bug: Image(systemName:"ladybug.fill")
        case .gear: Image(systemName:"gearshape")
        case .help: Text("?").font(FSFont.ui(21,weight:.semibold))
        case .discord: DiscordGlyph().frame(width:21,height:21)
        case .site: Image(systemName:"globe")
        }
    }

    var body:some View {
        HStack(spacing:7) {
            Spacer()
            Button {
                if let window = NSApp.currentEvent?.window, window.title == "Firestone" {
                    window.miniaturize(nil)
                } else if let window = NSApp.windows.first(where:{ $0.title == "Firestone" && $0.isVisible && !($0 is NSPanel) }) {
                    window.miniaturize(nil)
                } else { SettingsShortcut.toggleMain() }
            } label: {
                Text("显示/隐藏  " + SettingsShortcut.display("mainShortcut"))
                    .id(prefs.choices["mainShortcut"])
                    .font(FSFont.ui(13)).foregroundStyle(FS.tabInactive)
                    .padding(.horizontal,10).frame(height:31).contentShape(Rectangle())
            }.help("显示/隐藏主窗口")
            ForEach(Tool.allCases,id:\.self) { tool in
                Button {
                    if tool == .gear { active = nil; settings() }
                    else { message = ""; active = tool }
                } label: {
                    glyph(tool).font(.system(size:18,weight:.semibold))
                        .foregroundStyle(active == tool ? FS.accent : FS.text)
                        .frame(width:31,height:31).contentShape(Rectangle())
                }
                .accessibilityLabel(tool.rawValue).help(tool.rawValue)
                .popover(isPresented:Binding(get:{ active == tool }, set:{ if !$0 && active == tool { active = nil } }),arrowEdge:.bottom) {
                    panel(tool)
                }
            }
        }.buttonStyle(.plain).padding(.trailing,12).padding(.top,1)
    }

    @ViewBuilder private func panel(_ tool:Tool) -> some View {
        if let url = URL(string:tool.address) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(tool.rawValue).font(.headline)
                    Spacer()
                    Button { active = nil } label: { Image(systemName:"xmark") }.buttonStyle(.plain).help("关闭")
                }
                switch tool {
                case .help:
                    HStack { Text("打开设置"); Spacer(); Text("⌘ ,") }
                    HStack { Text("主窗口"); Spacer(); Text(SettingsShortcut.display("mainShortcut")) }
                    HStack { Text("全部浮窗"); Spacer(); Text(SettingsShortcut.display("hudShortcut")) }
                    Text("按住 ⌥ 拖动浮窗，双击可还原位置。")
                case .bug:
                    Text("在 GitHub 填写复现步骤。不会自动上传战绩、日志或截图。")
                case .share:
                    ShareLink(item:url) { Label("系统分享…",systemImage:"square.and.arrow.up") }
                case .discord: Text("Firestone 玩家社区")
                case .site: Text("Firestone 官方网站")
                case .gear: EmptyView()
                }
                Text(tool.address).textSelection(.enabled).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(tool.action) {
                        if NSWorkspace.shared.open(url) { active = nil }
                        else { message = "无法打开浏览器，请复制链接。" }
                    }
                    Button("复制链接") {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        message = pb.setString(tool.address,forType:.string) ? "链接已复制" : "复制失败"
                    }
                }.buttonStyle(.bordered)
                if !message.isEmpty { Text(message) }
            }.padding(16).frame(width:310).fixedSize(horizontal:false,vertical:true)
        }
    }
}

private struct ProfileView: View {
    let tabID: String
    var body: some View {
        if tabID == "match-stats" {
            MatchStatsView()
        } else {
            EmptyView()
        }
    }
}

private enum ProfileSortColumn: String { case name, winrate, totalMatches, wins, losses }

private struct MatchStatsView: View {
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    @StateObject private var profile = ProfileMatchStatsBackend()
    @State private var sortColumn: ProfileSortColumn? = nil
    @State private var sortAscending = true
    // Firestone profile-match-stats-columns.scss: 275 / 100 / 150 / 100 / 100 at 1.5x screenshot scale.
    private let nameWidth: CGFloat = 410
    private let winrateWidth: CGFloat = 150
    private let totalWidth: CGFloat = 225
    private let winsWidth: CGFloat = 150
    private let lossesWidth: CGFloat = 150

    private var sortedRows: [ProfileStatRow] {
        let rows = profile.active.rows
        guard let sortColumn else { return rows }
        let ordered: [ProfileStatRow]
        switch sortColumn {
        case .name: ordered = rows.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .winrate: ordered = rows.sorted { numeric($0.winrate) < numeric($1.winrate) }
        case .totalMatches: ordered = rows.sorted { numeric($0.matches) < numeric($1.matches) }
        case .wins: ordered = rows.sorted { numeric($0.primary) < numeric($1.primary) }
        case .losses: ordered = rows.sorted { numeric($0.secondary) < numeric($1.secondary) }
        }
        return sortAscending ? ordered : Array(ordered.reversed())
    }

    private func numeric(_ value: String) -> Double {
        let cleaned = value.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        return Double(cleaned) ?? -1
    }

    private func sortBy(_ column: ProfileSortColumn) {
        if sortColumn == column { sortAscending.toggle() }
        else { sortColumn = column; sortAscending = true }
    }

    private func ascendingFor(_ column: ProfileSortColumn) -> Bool {
        sortColumn == column ? sortAscending : true
    }

    private var pageBackground: Color { MatchStatsPalette.arenaBackground }

    var body: some View {
        ZStack {
            pageBackground
            FSPageScroll {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 13) {
                        ForEach(profile.modes.filter { $0.id != .duels }) { mode in
                            Button {
                                profile.selectMode(mode.id)
                                sortColumn = nil
                                sortAscending = true
                            } label: {
                                ModeCard(mode: mode.id, title: mode.title, symbol: mode.symbol,
                                         winrate: profile.displayWinrate(for: mode.id),
                                         matches: profile.displayMatches(for: mode.id),
                                         tint: tint(for: mode.id),
                                         foot: profile.displayFoot(for: mode.id),
                                         selected: profile.selectedMode == mode.id)
                            }.buttonStyle(.plain)
                        }
                    }.frame(maxWidth: 660).frame(maxWidth: .infinity, alignment: .center)

                    VStack(spacing: 5) {
                        tableHeader
                        ForEach(Array(sortedRows.enumerated()), id: \.element.id) { _, row in
                            statsRow(row)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
        .task { await refLib.loadIfNeeded() }
        .onAppear {
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--profile-mode"), args.indices.contains(i + 1),
               let m = ProfileMode(rawValue: args[i + 1]) { profile.selectMode(m) }
            if let i = args.firstIndex(of: "--profile-sort"), args.indices.contains(i + 1),
               let column = ProfileSortColumn(rawValue: args[i + 1]) {
                sortColumn = column
                sortAscending = !args.contains("--profile-sort-desc")
            }
        }
    }

    private func tint(for mode: ProfileMode) -> Color {
        switch mode {
        case .ranked: FS.accent
        case .arena: Color(hex: 0xe6ad5d)
        case .battlegrounds: Color(hex: 0xe6ad5d)
        case .duels: Color(hex: 0xd98484)
        }
    }

    private var tableHeader: some View {
        HStack(spacing: 0) {
            FSSortHeader(title: "Name", ascending: ascendingFor(.name), fontSize: 14) { sortBy(.name) }
                .frame(width: nameWidth, alignment: .center)
            FSSortHeader(title: "Winrate", ascending: ascendingFor(.winrate), fontSize: 14) { sortBy(.winrate) }
                .frame(width: winrateWidth, alignment: .center)
            FSSortHeader(title: "Total matches", ascending: ascendingFor(.totalMatches), fontSize: 14) { sortBy(.totalMatches) }
                .frame(width: totalWidth, alignment: .center)
            FSSortHeader(title: profile.active.primaryLabel, ascending: ascendingFor(.wins), fontSize: 14) { sortBy(.wins) }
                .frame(width: winsWidth, alignment: .center)
            FSSortHeader(title: profile.active.secondaryLabel, ascending: ascendingFor(.losses), fontSize: 14) { sortBy(.losses) }
                .frame(width: lossesWidth, alignment: .center)
        }
        .frame(height: 40)
    }

    private func roundHeroImage(_ art: NSImage) -> some View {
        Image(nsImage: art).resizable().interpolation(.high).scaledToFill()
            .frame(width: 32, height: 32).clipShape(Circle())
            .overlay(Circle().stroke(FS.accent.opacity(0.5), lineWidth: 1))
    }

    @ViewBuilder private func statsRowIcon(_ row: ProfileStatRow) -> some View {
        if profile.selectedMode == .battlegrounds, let art = BGHeroArtStore.heroImage(heroID: row.id) {
            roundHeroImage(art)
        } else if profile.selectedMode == .duels, let art = MatchStatsHeroArt.image(named: row.name) {
            roundHeroImage(art)
        } else if let crest = ClassCrestStore.image(row.name) {
            Image(nsImage: crest).resizable().interpolation(.high).scaledToFit()
                .frame(width: 32, height: 32).clipShape(Circle())
        } else {
            Circle().fill(LinearGradient(colors: [FS.accent.opacity(0.9), FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 32, height: 32)
                .overlay(Text(String(row.name.prefix(1))).font(FSFont.ui(14, weight: .bold)).foregroundStyle(FS.background))
        }
    }

    private func statsRow(_ row: ProfileStatRow) -> some View {
        let isBG = profile.selectedMode == .battlegrounds
        let winrateColor: Color = row.winrate == "-" ? MatchStatsPalette.loss : (row.good ? MatchStatsPalette.win : MatchStatsPalette.loss)
        let displayName = isBG ? refLib.bgName(row.id) : row.name
        return HStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(displayName).font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1)
                    .minimumScaleFactor(0.72)
                statsRowIcon(row)
            }
            // Center the whole name+icon group in the column (header Name is also centered).
            .frame(width: nameWidth, alignment: .center)
            Text(row.winrate).foregroundStyle(winrateColor).frame(width: winrateWidth, alignment: .center)
            Text(row.matches).foregroundStyle(FS.textBright).frame(width: totalWidth, alignment: .center)
            Text(row.primary).foregroundStyle(isBG ? MatchStatsPalette.top1 : MatchStatsPalette.win).frame(width: winsWidth, alignment: .center)
            Text(row.secondary).foregroundStyle(isBG ? MatchStatsPalette.win : MatchStatsPalette.loss).frame(width: lossesWidth, alignment: .center)
        }
        .font(FSFont.ui(14).monospacedDigit())
        .frame(height: 40)
        .background(Color.white.opacity(0.08))
    }
}

private struct ModeCard: View {
    let mode: ProfileMode
    let title: String
    let symbol: String
    let winrate: String
    let matches: String
    var tint: Color
    var foot: String? = nil
    let selected: Bool

    private var winLossParts: [String] { matches.components(separatedBy: " - ") }

    private var winrateColor: Color {
        guard winrate != "-", let value = Double(winrate.replacingOccurrences(of: "%", with: "")) else { return MatchStatsPalette.loss }
        return value >= 50 ? MatchStatsPalette.win : MatchStatsPalette.loss
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title).font(FSFont.ui(16, weight: .semibold)).foregroundStyle(FS.accent)
                .frame(maxWidth: .infinity)
            Group {
                if mode == .battlegrounds { BGCrown(duos:false,width:88).frame(height:82) }
                else if mode == .arena { ArenaEmblem(underground:false,size:82) }
                else if let icon = MatchStatsModeIconStore.image(mode) {
                    Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(height: 82)
                } else {
                    Image(systemName: symbol).font(FSFont.ui(44, weight: .medium)).foregroundStyle(tint).frame(height: 82)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Winrate").font(FSFont.ui(12)).foregroundStyle(FS.text)
                    Text(winrate).font(FSFont.ui(14, weight: .bold)).monospacedDigit().foregroundStyle(winrateColor)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Matches").font(FSFont.ui(12)).foregroundStyle(FS.text)
                    HStack(spacing: 0) {
                        if winLossParts.count >= 2 {
                            Text(winLossParts[0]).foregroundStyle(MatchStatsPalette.win)
                            Text(" - ").foregroundStyle(FS.text)
                            Text(winLossParts[1]).foregroundStyle(MatchStatsPalette.loss)
                        } else {
                            Text(matches).foregroundStyle(FS.textBright)
                        }
                    }
                    .font(FSFont.ui(14, weight: .semibold)).monospacedDigit()
                    if let foot { Text(foot).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(MatchStatsPalette.top1) }
                }
            }
        }
        .padding(20).frame(maxWidth: .infinity, minHeight: 228, alignment: .top)
        .background(Color.white.opacity(selected ? 0.12 : 0.08), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(selected ? FS.accent : Color.white.opacity(0.16), lineWidth: 1))
    }
}

private struct XPGraphMockView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("XP Graph").font(FSFont.ui(30, weight: .bold)).foregroundStyle(FS.textBright)
                Text("Season XP progress by level · sample data")
                    .foregroundStyle(FS.textDim)
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach(Array([18.0, 28, 24, 37, 46, 43, 58, 63, 70, 72, 69, 80].enumerated()), id: \.offset) { index, value in
                        VStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 3).fill(FS.accent.opacity(0.8)).frame(height: CGFloat(value) * 2.4)
                            Text("\(index + 1)").font(FSFont.ui(10)).foregroundStyle(FS.textDim)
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

private struct ShareNetworkGlyph: View {
    var body: some View {
        Canvas { context, size in
            let pts = [CGPoint(x: size.width * 0.78, y: size.height * 0.22),
                       CGPoint(x: size.width * 0.22, y: size.height * 0.50),
                       CGPoint(x: size.width * 0.78, y: size.height * 0.78)]
            for (i, j) in [(0, 1), (0, 2)] {
                var p = Path(); p.move(to: pts[i]); p.addLine(to: pts[j])
                context.stroke(p, with: .color(FS.text), lineWidth: 2)
            }
            for p in pts {
                context.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(FS.text))
            }
        }
    }
}

private struct DiscordGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(FS.text)
            HStack(spacing: 5) {
                Circle().fill(FS.background).frame(width: 4, height: 5)
                Circle().fill(FS.background).frame(width: 4, height: 5)
            }.offset(y: -1)
            Path { p in
                p.move(to: CGPoint(x: 7, y: 18)); p.addLine(to: CGPoint(x: 4, y: 22)); p.addLine(to: CGPoint(x: 11, y: 20))
            }.fill(FS.text)
        }
    }
}
