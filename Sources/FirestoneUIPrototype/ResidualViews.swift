import SwiftUI

struct ConstructedMetaArchetypesLockedView: View {
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        HStack(alignment: .center, spacing: 44) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    Circle().fill(FS.accent.opacity(0.12)).frame(width: 92, height: 92)
                    Image(systemName: "lock.fill").font(.system(size: 36, weight: .semibold)).foregroundStyle(FS.accent)
                }
                Text("Meta Archetypes").font(FSFont.ui(32, weight: .bold)).foregroundStyle(FS.accent)
                Text("Meta Archetypes is a Firestone Premium feature.").font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.textBright)
                Text("Unlock the archetype browser, advanced stats and an ad-free experience.")
                    .font(FSFont.ui(15)).foregroundStyle(FS.text).frame(maxWidth: 470, alignment: .leading)
                Button("Upgrade now") { store.flash("Premium upgrade is a mock action") }
                    .buttonStyle(.plain).font(FSFont.ui(17, weight: .bold)).foregroundStyle(FS.background)
                    .padding(.horizontal, 24).padding(.vertical, 10).background(FS.accent, in: RoundedRectangle(cornerRadius: 4))
                Button("Click to see all the premium features you'll get") { store.flash("Firestone Premium feature list (mock)") }
                    .buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.tabInactive).underline()
            }.frame(maxWidth: 520)
            VStack(spacing: 12) {
                Image(systemName: "flame.fill").font(.system(size: 64)).foregroundStyle(FS.accent.opacity(0.85))
                Text("Unlock Premium Features").font(FSFont.ui(22, weight: .bold)).foregroundStyle(FS.textBright)
                Text("and remove all ads").font(FSFont.ui(17)).foregroundStyle(FS.text)
                Text("A Firestone UI-only prototype · no payment is taken").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
            }.frame(width: 360, height: 270).background(LinearGradient(colors: [FS.surfaceRaised, FS.surface], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.accent.opacity(0.7), lineWidth: 1)).clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .padding(.horizontal, 30).padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
