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
                        .padding(.top, 8)
                }
            }
            if let toast = store.toast {
                Text(toast)
                    .font(FSFont.ui(13, weight: .semibold))
                    .foregroundStyle(FS.textBright)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(FS.surfaceRaised, in: Capsule())
                    .overlay(Capsule().stroke(FS.accent.opacity(0.5), lineWidth: 1))
                    .padding(.bottom, 22)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: store.toast)
        .font(FSFont.ui(13))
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
        } else if store.section == .battlegrounds && store.activeTabID == "personal-heroes" {
            BattlegroundsHeroesView()
        } else if store.section == .battlegrounds && store.activeTabID == "meta-quests" {
            BattlegroundsQuestsView()
        } else if store.section == .battlegrounds && store.activeTabID == "your-stats" {
            BattlegroundsYourStatsView()
        } else if store.section == .battlegrounds && store.activeTabID == "personal-rating" {
            BattlegroundsRatingView()
        } else if store.section == .battlegrounds && store.activeTabID == "meta-cards" {
            BattlegroundsCardsView()
        } else if store.section == .battlegrounds && store.activeTabID == "perfect-games" {
            BattlegroundsPerfectGamesView()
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
        } else if store.section == .replays && store.activeTabID == "match-details" {
            ReplayMatchDetailsView()
        } else if store.section == .achievements && store.activeTabID == "categories" {
            AchievementsCategoriesView()
        } else if store.section == .achievements && store.activeTabID == "list" {
            AchievementsListView()
        } else if store.section == .tavernBrawl && store.activeTabID == "meta" {
            TavernBrawlMetaView()
        } else if store.section == .streams && store.activeTabID == "live-streams" {
            LiveStreamsView()
        } else if store.section == .mercenaries && store.activeTabID == "personal-hero-stats" {
            MercenariesProgressionView()
        } else if store.section == .mercenaries && store.activeTabID == "my-teams" {
            MercenariesTeamsView()
        } else if store.section == .battlegrounds && store.activeTabID == "simulator" {
            BattlegroundsSimulatorView()
        } else if store.section == .duels && store.activeTabID == "leaderboard" {
            DuelsLeaderboardView()
        } else if store.section == .duels && store.activeTabID == "heroes" {
            DuelsHeroesView()
        } else if store.section == .duels && store.activeTabID == "runs" {
            DuelsRunsView()
        } else if store.section == .duels && store.activeTabID == "decks" {
            DuelsDecksView()
        } else if store.section == .duels && store.activeTabID == "treasures" {
            DuelsTreasuresView()
        } else if store.section == .duels && store.activeTabID == "high-wins" {
            DuelsHighWinsView()
        } else if store.section == .duels && store.activeTabID == "buckets" {
            DuelsBucketsView()
        } else if store.section == .duels && store.activeTabID == "deckbuilder" {
            DuelsDeckbuilderView()
        } else if store.section == .collection && store.activeTabID == "cards" {
            CollectionCardsView()
        } else if store.section == .collection && store.activeTabID == "card-backs" {
            CollectionCardBacksView()
        } else if store.section == .collection && store.activeTabID == "coins" {
            CollectionCoinsView()
        } else if store.section == .collection && store.activeTabID == "portraits" {
            CollectionPortraitsView()
        } else if store.section == .collection && store.activeTabID == "packs" {
            CollectionPacksView()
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
        } else if store.section == .battlegrounds && store.activeTabID == "records-broken" {
            BattlegroundsRecordsBrokenView()
        } else if store.section == .battlegrounds && store.activeTabID == "leaderboard" {
            BattlegroundsLeaderboardView()
        } else if store.section == .communities && store.activeTabID == "my-communities" {
            CommunitiesMyView()
        } else if store.section == .communities && store.activeTabID == "manage" {
            CommunitiesManageView()
        } else if store.section == .premium && store.activeTabID == "duels" {
            PremiumDuelsView()
        } else if store.section == .login && store.activeTabID == "account" {
            LoginAccountView()
        } else if store.section == .live && store.activeTabID == "overview" {
            LiveOverviewView()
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
            HStack(spacing: 4) {
                Button { store.flash("Share / screenshot is a mock action") } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(FSFont.ui(16, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(FS.text)
                }
                .buttonStyle(.plain)
                .help("Share")
                .accessibilityLabel("Share")
                Button { store.select(section: .general) } label: {
                    Image(systemName: "gearshape")
                        .font(FSFont.ui(18, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(FS.text)
                }
                .buttonStyle(.plain)
                .help("Settings")
                .accessibilityLabel("Settings")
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
    @State private var sortColumn: SortColumn? = nil
    @State private var sortAscending = true

    private enum SortColumn: String { case name, winrate, totalMatches, wins, losses }

    private var sortedRows: [MatchClassRow] {
        guard let sortColumn else { return MockData.classRows }
        let numeric: (String) -> Double = { Double($0.replacingOccurrences(of: "%", with: "")) ?? 0 }
        let ordered: [MatchClassRow]
        switch sortColumn {
        case .name: ordered = MockData.classRows.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .winrate: ordered = MockData.classRows.sorted { numeric($0.winrate) < numeric($1.winrate) }
        case .totalMatches: ordered = MockData.classRows.sorted { numeric($0.matches) < numeric($1.matches) }
        case .wins: ordered = MockData.classRows.sorted { numeric($0.wins) < numeric($1.wins) }
        case .losses: ordered = MockData.classRows.sorted { numeric($0.losses) < numeric($1.losses) }
        }
        return sortAscending ? ordered : Array(ordered.reversed())
    }

    private func sortBy(_ column: SortColumn) {
        if sortColumn == column { sortAscending.toggle() }
        else { sortColumn = column; sortAscending = true }
    }

    private func ascendingFor(_ column: SortColumn) -> Bool {
        sortColumn == column ? sortAscending : true
    }

    var body: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    ModeCard(title: "Ranked", symbol: "shield.lefthalf.filled", winrate: "54.2%", matches: "2457 - 2077", tint: FS.accent, selected: true)
                    ModeCard(title: "Arena", symbol: "trophy.fill", winrate: "62.8%", matches: "658 - 389", tint: Color(hex: 0xe6ad5d), selected: false)
                    ModeCard(title: "Battlegrounds", symbol: "crown.fill", winrate: "-", matches: "0 - 0", tint: Color(hex: 0xe6ad5d), foot: "0 Top 1", selected: false)
                    ModeCard(title: "Duels", symbol: "figure.fencing", winrate: "43.8%", matches: "231 - 296", tint: Color(hex: 0xd98484), selected: false)
                }

                VStack(spacing: 0) {
                    tableHeader
                    ForEach(Array(sortedRows.enumerated()), id: \.element.id) { index, row in
                        statsRow(row, dark: index % 2 == 0)
                    }
                }
                .background(FS.surface.opacity(0.42), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.line.opacity(0.7), lineWidth: 1))

                Text("UI-only prototype · sample data from the Firestone Match stats reference screenshot")
                    .font(FSFont.ui(11))
                    .foregroundStyle(FS.textDim)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 28)
        .onAppear {
            let args = CommandLine.arguments
            if let i = args.firstIndex(of: "--profile-sort"), args.indices.contains(i + 1),
               let column = SortColumn(rawValue: args[i + 1]) {
                sortColumn = column
                sortAscending = !args.contains("--profile-sort-desc")
            }
        }
    }
    }

    private var tableHeader: some View {
        HStack(spacing: 0) {
            FSSortHeader(title: "Name", ascending: ascendingFor(.name), fontSize: 15) { sortBy(.name) }
                .frame(width: 290, alignment: .leading)
            FSSortHeader(title: "Winrate", ascending: ascendingFor(.winrate), fontSize: 15) { sortBy(.winrate) }
                .frame(width: 140, alignment: .trailing)
            FSSortHeader(title: "Total matches", ascending: ascendingFor(.totalMatches), fontSize: 15) { sortBy(.totalMatches) }
                .frame(width: 180, alignment: .trailing)
            FSSortHeader(title: "Wins", ascending: ascendingFor(.wins), fontSize: 15) { sortBy(.wins) }
                .frame(width: 120, alignment: .trailing)
            FSSortHeader(title: "Losses", ascending: ascendingFor(.losses), fontSize: 15) { sortBy(.losses) }
                .frame(width: 120, alignment: .trailing)
        }
        .padding(.horizontal, 20).frame(height: 46)
    }

    private func statsRow(_ row: MatchClassRow, dark: Bool) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                Circle()
                    .fill(LinearGradient(colors: [FS.accent.opacity(0.9), FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 32, height: 32)
                    .overlay(Text(String(row.name.prefix(1))).font(FSFont.ui(14, weight: .bold)).foregroundStyle(FS.background))
                Text(row.name).font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.textBright)
            }
            .frame(width: 290, alignment: .leading)
            Text(row.winrate).foregroundStyle(row.good ? FS.win : FS.loss).frame(width: 140, alignment: .trailing)
            Text(row.matches).foregroundStyle(FS.textBright).frame(width: 180, alignment: .trailing)
            Text(row.wins).foregroundStyle(FS.win).frame(width: 120, alignment: .trailing)
            Text(row.losses).foregroundStyle(FS.loss).frame(width: 120, alignment: .trailing)
        }
        .font(FSFont.ui(15).monospacedDigit())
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
            Text(title).font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.accent)
                .frame(maxWidth: .infinity)
            Image(systemName: symbol)
                .font(FSFont.ui(44, weight: .medium))
                .foregroundStyle(LinearGradient(colors: [FS.textBright, tint], startPoint: .top, endPoint: .bottom))
                .frame(height: 70).frame(maxWidth: .infinity)
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Winrate").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                    Text(winrate).font(FSFont.ui(18, weight: .bold)).monospacedDigit()
                        .foregroundStyle(winrate == "-" ? FS.loss : (winrate.hasPrefix("5") || winrate.hasPrefix("6") ? FS.win : FS.loss))
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 5) {
                    Text("Matches").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                    Text(matches).font(FSFont.ui(14, weight: .semibold)).monospacedDigit().foregroundStyle(FS.text)
                    if let foot { Text(foot).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.win) }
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
                Text("XP Graph").font(FSFont.ui(30, weight: .bold)).foregroundStyle(FS.textBright)
                Text("A UI-only placeholder route. The chart shape is mock data.")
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

private struct ModulePlaceholderView: View {
    let section: AppSection
    let tab: PageTab

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text(section.title).font(FSFont.ui(32, weight: .bold)).foregroundStyle(FS.textBright)
                    Text("/").foregroundStyle(FS.textDim)
                    Text(tab.title).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                    Spacer()
                    Text("UI-only mock route").font(FSFont.ui(11, weight: .semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(FS.surfaceRaised, in: Capsule()).foregroundStyle(FS.textDim)
                }
                Text(placeholderDescription)
                    .font(FSFont.ui(14)).foregroundStyle(FS.text).fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    filterPill("All regions")
                    filterPill("Last 30 days")
                    filterPill("All classes")
                    Spacer()
                }

                HStack(spacing: 14) {
                    Kpi(label: "Samples", value: "1,248")
                    Kpi(label: "Winrate", value: "54.2%")
                    Kpi(label: "Last updated", value: "Today")
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(tab.title).font(FSFont.ui(17, weight: .semibold)).foregroundStyle(FS.textBright)
                        Spacer()
                        Button("Refresh") { }.buttonStyle(.plain).foregroundStyle(FS.accent)
                    }
                    ForEach(0..<4) { i in
                        HStack {
                            Circle().fill(FS.accent.opacity(0.35)).frame(width: 24, height: 24)
                            Text("\(section.title) · \(tab.title) mock row \(i + 1)")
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
        case .constructed: "Deck list, stats and meta tabs from the UI reference. All rows and numbers on this screen are mock state."
        case .battlegrounds: "Battlegrounds module shell with the 9 tabs shown in the 16.12.8 reference; the source enum's other personal/meta categories stay in the route map."
        case .arena: "Arena runs, stats, tier list, card stats and high-win runs, with filters."
        case .duels: "Duels tabs reconstructed from OCR: My runs, My decks, Heroes, Treasures and more."
        case .tavernBrawl: "Single Meta page from the one Tavern Brawl reference screenshot."
        case .mercenaries: "Mercenaries progression and team pages."
        case .replays: "Replay list → match details → replay / stats tabs."
        case .achievements: "Achievement categories, list and drill-down."
        case .collection: "Cards, card backs, portraits, coins and packs tabs."
        case .communities: "No gallery reference; route exists from source menu. No pixel-parity claim."
        case .streams: "Live streams cards; counts are mock."
        case .live: "Live overlay entry (UI-only preview)."
        case .premium: "Premium Duels layout from the gallery; legacy page kept as deprecated."
        case .login: "Account / login sheet mock."
        case .general, .profile: ""
        }
    }

    private func filterPill(_ label: String) -> some View {
        Text(label).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
            .padding(.horizontal, 12).frame(height: 30)
            .background(FS.surface, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(FS.line, lineWidth: 1))
    }

    private func Kpi(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            Text(value).font(FSFont.ui(24, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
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
                Text("Settings").font(FSFont.ui(32, weight: .bold)).foregroundStyle(FS.textBright)
                Text("UI-only mock controls. Nothing here changes the system or the game.")
                    .foregroundStyle(FS.textDim)
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Group by zone", isOn: $grouped)
                    Toggle("Show unknown cards", isOn: .constant(true))
                    HStack {
                        Text("Overlay opacity")
                        Slider(value: $opacity, in: 0.55...1.0).frame(width: 300)
                        Text("\(Int(opacity * 100))%").monospacedDigit().foregroundStyle(FS.accent)
                    }
                    HStack {
                        Text("Language").foregroundStyle(FS.text)
                        Spacer()
                        Text("English (mock)").foregroundStyle(FS.accent)
                    }
                    Button("Reset defaults") { }.buttonStyle(.borderedProminent).tint(FS.accentDeep)
                }
                .padding(20).background(FS.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(FS.line, lineWidth: 1))
            }
            .padding(24)
        }
    }
}
