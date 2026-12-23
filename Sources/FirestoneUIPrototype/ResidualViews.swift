import SwiftUI

struct ConstructedMetaArchetypesLockedView: View {
    @EnvironmentObject private var backend: ConstructedMetaBackend
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    @State private var sortAscending = false

    private static let heroClassPairs: [(String, String)] = [
        ("Paladin", "圣骑士"), ("Druid", "德鲁伊"), ("Demon Hunter", "恶魔猎手"), ("Warrior", "战士"),
        ("Warlock", "术士"), ("Death Knight", "死亡骑士"), ("Mage", "法师"), ("Rogue", "潜行者"),
        ("Priest", "牧师"), ("Hunter", "猎人"), ("Shaman", "萨满祭司")
    ]
    private var heroClassFilterOptions: [MetaMultiFilterOption] {
        Self.heroClassPairs.map { en, zh in MetaMultiFilterOption(id: en, label: zh, icon: ClassCrestStore.image(en)) }
    }
    private var archetypeFilterOptions: [MetaMultiFilterOption] {
        backend.archetypeOptions.filter { $0 != "所有类型" }.map { a in
            let cls = backend.rows.first(where: { $0.archetype == a })?.heroClass ?? ""
            return MetaMultiFilterOption(id: a, label: a, icon: ClassCrestStore.image(cls))
        }
    }

    struct Agg: Identifiable {
        let id: String
        let heroClass: String
        let games: Int
        let winrate: Double
        let cards: [MetaCardEntry]
    }

    private var aggregates: [Agg] {
        let groups = Dictionary(grouping: backend.filteredRows, by: \.archetype)
        return groups.map { name, rows in
            let games = rows.reduce(0) { $0 + $1.games }
            let wr = games > 0 ? rows.reduce(0.0) { $0 + $1.winrate * Double($1.games) } / Double(games) : 0
            return Agg(id: name, heroClass: rows.first?.heroClass ?? "", games: games, winrate: wr,
                       cards: rows.first?.detail.coreCards ?? [])
        }.sorted { sortAscending ? $0.winrate < $1.winrate : $0.winrate > $1.winrate }
    }

    private func classView(_ heroClass: String, size: CGFloat) -> some View {
        Group {
            if let crest = ClassCrestStore.image(heroClass) {
                Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            } else {
                Circle().fill(FS.accent).frame(width: size, height: size)
                    .overlay(Text(String(heroClass.prefix(1))).foregroundStyle(FS.background))
            }
        }
    }

    private func artID(_ card: MetaCardEntry) -> String {
        refLib.card(named: card.name)?.id
            ?? (card.id.contains("-") ? String(card.id[card.id.index(after: card.id.firstIndex(of: "-")!)...]) : card.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    FSFilterMenu(selection: $backend.format, options: backend.formatOptions, width: 196)
                    FSFilterMenu(selection: $backend.patch, options: backend.patchOptions, width: 170)
                    FSFilterMenu(selection: $backend.rank, options: backend.rankOptions, width: 150)
                    MetaMultiFilterMenu(selection: $backend.heroClasses, options: heroClassFilterOptions, width: 180, menuWidth: 180, emptyLabel: "所有职业")
                    MetaMultiFilterMenu(selection: $backend.archetypes, options: archetypeFilterOptions, width: 170, menuWidth: 360, emptyLabel: "所有类型")
                    FSFilterMenu(selection: $backend.minGames, options: backend.minGamesOptions, width: 150)
                }.zIndex(3)
                HStack(spacing: 10) {
                    FSFilterMenu(selection: $backend.dust, options: backend.dustOptions, width: 170)
                    Text("选择卡牌").font(FSFont.ui(13)).foregroundStyle(FS.tabInactive)
                        .padding(.horizontal, 10).frame(width: 150, height: 30, alignment: .leading)
                        .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(FS.lineStrong, lineWidth: 1))
                    Spacer()
                    Toggle(isOn: $backend.conservativeWinrate) { Text("保守胜率估计").font(FSFont.ui(13)).foregroundStyle(FS.textDim) }
                        .toggleStyle(.switch).tint(FS.accentDeep)
                }.zIndex(2)
                HStack { Spacer(); Text(backend.sourceLabel).font(FSFont.ui(11)).foregroundStyle(FS.textDim) }
            }.zIndex(100)

            ScrollView {
                VStack(spacing: 6) {
                    HStack(spacing: 0) {
                        Button { sortAscending.toggle() } label: {
                            HStack(spacing:3) { Text("职业"); Text("↕").font(.system(size:9)) }
                        }.buttonStyle(.plain).frame(width: 95, alignment: .leading)
                        Text("套牌类型").frame(maxWidth: .infinity, alignment: .leading)
                        Button { sortAscending.toggle() } label: {
                            HStack(spacing:3) { Text("胜率"); Text("↕").font(.system(size:9)) }
                        }.buttonStyle(.plain).frame(width: 130, alignment: .trailing)
                        Text("对局").frame(width: 110, alignment: .trailing)
                        Text("核心卡").frame(width: 380, alignment: .leading)
                    }.font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.textDim).padding(.horizontal, 16).frame(height: 34)

                    ForEach(aggregates) { a in
                        HStack(spacing: 0) {
                            classView(a.heroClass, size: 45).frame(width: 95, alignment: .leading)
                            Text(a.id).font(FSFont.ui(15)).foregroundStyle(FS.textBright).frame(maxWidth: .infinity, alignment: .leading)
                            Text(String(format: "%.1f%%", a.winrate)).font(FSFont.ui(14, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent).frame(width: 130, alignment: .trailing)
                            Text("\(a.games)").font(FSFont.ui(14)).monospacedDigit().foregroundStyle(FS.text).frame(width: 110, alignment: .trailing)
                            HStack(spacing: -8) {
                                ForEach(Array(a.cards.prefix(10))) { card in
                                    CardArtView(cardID: artID(card), height: 32).frame(width: 32, height: 32)
                                        .clipShape(Circle()).overlay(Circle().stroke(FS.win.opacity(0.8), lineWidth: 1))
                                }
                            }.frame(width: 380, alignment: .leading)
                        }.padding(.horizontal, 16).frame(height: 78)
                        .background(FS.surface.opacity(0.36), in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.45), lineWidth: 1))
                    }
                    if aggregates.isEmpty { Text("没有符合过滤条件的环境套牌类型。").foregroundStyle(FS.textDim).padding(.top, 60) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }
}

private let bgRecords: [(String, String, String, String)] = [
    ("flame.fill", "Most wins in one game", "14", "Sneeds Old Shredder"),
    ("bolt.fill", "Highest win streak", "8", "Murloc Holmes"),
    ("circle.hexagongrid.fill", "Most triples in one game", "11", "Sir Finley Mrrgglton"),
    ("crown.fill", "Most first-place finishes", "27", "The Lich King"),
    ("person.3.fill", "Most minions in the tavern", "7", "Nozick"),
    ("clock.fill", "Longest game", "32:14", "The Great Akazamzarak")
]

struct BattlegroundsRecordsBrokenView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Records Broken").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                Text("Personal Battlegrounds records · sample dataset").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            }
            Text("No gallery screenshot exists for this tab. Values below are mock records.").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
            FSPageScroll {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(Array(bgRecords.enumerated()), id: \.offset) { _, record in
                        HStack(spacing: 14) {
                            Image(systemName: record.0).font(.system(size: 22)).foregroundStyle(FS.accent).frame(width: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.1).font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.textBright)
                                Text(record.3).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                            }
                            Spacer()
                            Text(record.2).font(FSFont.ui(28, weight: .bold)).foregroundStyle(FS.accent)
                        }.padding(.horizontal, 14).frame(height: 86).background(FS.surface.opacity(0.4))
                            .overlay(Rectangle().stroke(FS.line.opacity(0.6), lineWidth: 1))
                    }
                }.padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }
}

private let bgLeaderboardRows: [(String, Int, String, Int)] = [
    ("Zalae", 13420, "Ragnaros the Firelord", 1), ("killerqueen", 13190, "The Lich King", 2),
    ("Ninaisnoob", 12875, "Edwin VanCleef", 3), ("Slysssa", 12640, "Galakrond", 4),
    ("Bofur", 12595, "Trade Prince Gallywix", 5), ("Sintolol", 12440, "Illidan Stormrage", 6),
    ("Dawid", 12210, "Queen Wagtoggle", 7), ("D0nkey", 12075, "Sindragosa", 8),
    ("PapaJason", 11920, "Shudderwock", 9), ("Tobias", 11805, "The Rat King", 10),
    ("Vlps", 11640, "A. F. Kay", 11), ("Cantrip", 11495, "George the Fallen", 12)
]

struct BattlegroundsLeaderboardView: View {
    @State private var region = "Americas"
    let regions = ["Americas", "Europe", "Asia"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Battlegrounds Leaderboards").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                Text("Top 200 · mock sample").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                Spacer()
                FSFilterMenu(selection: $region, options: regions, width: 130)
            }
.zIndex(100)
            Text("No gallery screenshot exists for this tab. Names and ratings are mock.").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
            FSPageScroll {
                VStack(spacing: 2) {
                    ForEach(Array(bgLeaderboardRows.enumerated()), id: \.offset) { index, row in
                        HStack(spacing: 12) {
                            Text(verbatim: "\(index + 1)").font(FSFont.ui(17, weight: .bold)).foregroundStyle(index < 3 ? FS.accent : FS.textDim).frame(width: 34, alignment: .trailing)
                            Circle().fill(index < 3 ? FS.accent.opacity(0.8) : FS.surfaceRaised).frame(width: 28, height: 28)
                                .overlay(Text(String(row.0.prefix(1))).font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.background))
                            Text(row.0).font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.textBright).frame(width: 180, alignment: .leading)
                            Text(row.2).font(FSFont.ui(13)).foregroundStyle(FS.textDim)
                            Spacer()
                            Text(verbatim: "\(row.1)").font(FSFont.ui(17, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent)
                        }.padding(.horizontal, 14).frame(height: 43).background(FS.surface.opacity(index < 3 ? 0.55 : 0.27))
                    }
                }.padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }
}

struct CommunitiesMyView: View {
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.3.fill").font(.system(size: 44)).foregroundStyle(FS.accent.opacity(0.8))
            Text("My Communities").font(FSFont.ui(24, weight: .medium)).foregroundStyle(FS.accent)
            Text("You haven't joined any communities yet.").font(FSFont.ui(17)).foregroundStyle(FS.textBright)
            Text("Join a Firestone community to share decks, stats and achievements.").font(FSFont.ui(13)).foregroundStyle(FS.textDim)
            Button("Browse communities") { store.flash("Community browser is a mock action") }
                .buttonStyle(.plain).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.background)
                .padding(.horizontal, 18).padding(.vertical, 8).background(FS.accent, in: RoundedRectangle(cornerRadius: 4))
            Text("No gallery screenshot exists for this tab.").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.top, 8)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CommunitiesManageView: View {
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "gearshape.2.fill").font(.system(size: 42)).foregroundStyle(FS.accent.opacity(0.8))
            Text("Manage Communities").font(FSFont.ui(24, weight: .medium)).foregroundStyle(FS.accent)
            Text("You don't manage any communities.").font(FSFont.ui(17)).foregroundStyle(FS.textBright)
            Text("Create a community to invite members and share your decks.").font(FSFont.ui(13)).foregroundStyle(FS.textDim)
            Button("Create a community") { store.flash("Community creation is a mock action") }
                .buttonStyle(.plain).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.textBright)
                .padding(.horizontal, 18).padding(.vertical, 8).overlay(RoundedRectangle(cornerRadius: 4).stroke(FS.accent, lineWidth: 1))
            Text("No gallery screenshot exists for this tab.").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.top, 8)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PremiumDuelsView: View {
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.fill").font(.system(size: 38)).foregroundStyle(FS.accent)
            Text("Duels Premium").font(FSFont.ui(28, weight: .bold)).foregroundStyle(FS.accent)
            Text("This page is deprecated").font(FSFont.ui(19, weight: .medium)).foregroundStyle(FS.textBright)
            Text("Please check https://www.firestoneapp.com/premium instead.").font(FSFont.ui(14)).foregroundStyle(FS.text)
            Text("Duels is no longer supported. The current Firestone Premium page lists the available Premium features.")
                .font(FSFont.ui(12)).foregroundStyle(FS.textDim).frame(maxWidth: 450).multilineTextAlignment(.center)
            Button("Open Firestone Premium") { store.flash("firestoneapp.com/premium — external link in a full build") }
                .buttonStyle(.plain).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.background)
                .padding(.horizontal, 18).padding(.vertical, 8).background(FS.accent, in: RoundedRectangle(cornerRadius: 4))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LoginAccountView: View {
    @EnvironmentObject private var store: PrototypeStore
    @State private var email = ""
    @State private var password = ""
    @State private var remember = true

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "flame.fill").font(.system(size: 46)).foregroundStyle(FS.accent)
            Text("Sign in to Firestone").font(FSFont.ui(24, weight: .medium)).foregroundStyle(FS.accent)
            Text("Log in to sync your decks and settings across devices.").font(FSFont.ui(13)).foregroundStyle(FS.textDim)
            VStack(spacing: 8) {
                TextField("Email address", text: $email).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                    .padding(.horizontal, 10).frame(width: 310, height: 32).background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
                SecureField("Password", text: $password).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                    .padding(.horizontal, 10).frame(width: 310, height: 32).background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
            }
            Toggle("Remember me", isOn: $remember).toggleStyle(.checkbox).font(FSFont.ui(12)).foregroundStyle(FS.text)
            Button("Sign in") { store.flash("Sign in is a mock flow in this UI prototype") }
                .buttonStyle(.plain).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.background)
                .frame(width: 310, height: 32).background(FS.accent, in: RoundedRectangle(cornerRadius: 4))
            Button("Create account") { store.flash("Account creation is a mock action") }.buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.tabInactive)
            Text("No gallery screenshot exists for this tab.").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.top, 6)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LiveOverviewView: View {
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 48)).foregroundStyle(FS.accent.opacity(0.85))
            Text("Live").font(FSFont.ui(26, weight: .medium)).foregroundStyle(FS.accent)
            HStack(spacing: 7) {
                Circle().fill(FS.loss).frame(width: 8, height: 8)
                Text("No live game detected").font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.textBright)
            }
            Text("Connect Firestone to Hearthstone to see your live game and overlays here.")
                .font(FSFont.ui(13)).foregroundStyle(FS.textDim)
            Button("Start live tracking") { store.flash("Live game tracking is a mock action in this UI prototype") }
                .buttonStyle(.plain).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.background)
                .padding(.horizontal, 18).padding(.vertical, 8).background(FS.accent, in: RoundedRectangle(cornerRadius: 4))
            Text("No gallery screenshot exists for this tab.").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.top, 6)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
