import AppKit
import SwiftUI

@main
struct FirestoneUIPrototypeApp: App {
    @StateObject private var live = LiveOverlay.shared
    @StateObject private var store = PrototypeStore()
    @StateObject private var decks = ConstructedBackend()
    @StateObject private var metaDecks = ConstructedMetaBackend()
    @StateObject private var stats = ConstructedStatsBackend()
    @StateObject private var ranking = ConstructedRankingBackend()
    @StateObject private var builder = ConstructedDeckbuilderBackend()
    @StateObject private var bgHeroes = BattlegroundsHeroesBackend()
    @StateObject private var bgQuests = BattlegroundsQuestsBackend()
    @StateObject private var bgYourStats = BattlegroundsYourStatsBackend()
    @StateObject private var bgRating = BattlegroundsRatingBackend()
    @StateObject private var bgCards = BattlegroundsCardsBackend()
    @StateObject private var bgPerfect = BattlegroundsPerfectGamesBackend()
    @StateObject private var arenaRuns = ArenaRunsBackend()
    @StateObject private var arenaStats = ArenaStatsBackend()
    @StateObject private var arenaTier = ArenaTierListBackend()
    @StateObject private var arenaCards = ArenaCardStatsBackend()
    @StateObject private var arenaHighWins = ArenaHighWinsBackend()
    @StateObject private var replays = ReplaysBackend()
    @StateObject private var achievements = AchievementsBackend()
    @StateObject private var tavernBrawl = TavernBrawlMetaBackend()
    @StateObject private var streams = StreamsBackend()
    @StateObject private var mercenaries = MercenariesBackend()
    @StateObject private var bgSimulator = BattlegroundsSimulatorBackend()
    @StateObject private var duels = DuelsBackend()
    @StateObject private var duelPersonal = DuelsPersonalBackend()
    @StateObject private var duelTreasures = DuelsTreasuresBackend()
    @StateObject private var duelHighWins = DuelsHighWinsBackend()
    @StateObject private var duelBuckets = DuelsBucketsBackend()
    @StateObject private var duelDeckbuilder = DuelsDeckbuilderBackend()
    @StateObject private var collectionCards = CollectionCardsBackend()
    @StateObject private var collectionExtras = CollectionExtrasBackend()
    @StateObject private var referenceLibrary = ReferenceLibraryBackend()

    init() {
        FSFonts.registerAll()
        if CommandLine.arguments.contains("--integration-check") {
            Task { @MainActor in
                await LiveChecks.integration()
                exit(0)
            }
            return
        }
        if let index = CommandLine.arguments.firstIndex(of:"--import-constructed") {
            do {
                try LiveChecks.journal(Array(CommandLine.arguments.dropFirst(index+1)),database:.shared,importing:true)
                exit(0)
            } catch { print(error.localizedDescription); exit(1) }
        }
        if let i = CommandLine.arguments.firstIndex(of:"--hand-audit") {
            let file = i+1 < CommandLine.arguments.count ? CommandLine.arguments[i+1] : "/Applications/Hearthstone/Logs/Hearthstone_2026_12_21_07_32_05/Power.log"
            let cutoff = i+2 < CommandLine.arguments.count ? CommandLine.arguments[i+2] : nil
            var m = LiveMatch()
            if let text = try? String(contentsOfFile:file,encoding:.utf8) {
                for line in text.split(separator:"\n") {
                    if let cutoff, line.count >= 10, line[line.index(line.startIndex,offsetBy:2)..<line.index(line.startIndex,offsetBy:10)] > cutoff { break }
                    if line.contains("GameState.DebugPrintPower()") { m.consume(String(line)) }
                }
            }
            print("turn",m.turn,"round",max(1,(m.turn+1)/2),"me",m.me ?? -1,"first",m.firstPlayer ?? -1)
            for (i,h) in m.opponentHand.enumerated() {
                let e = m.entities[h.entityID]
                print(i,"eid",h.entityID,"entered",h.turn,"round",h.round,"M",h.fromMulligan == true,"pos",e?.position ?? -1,"card",e?.card ?? "", "handCount",m.opponentHand.count)
            }
            exit(0)
        }
        if CommandLine.arguments.contains("--ladder-audit") {
            let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm"
            for g in LocalHistory.shared.games.reversed() {
                let inf = g.ladderInference
                let verdict = inf?.matchedObservation.map { $0 ? "verified" : "conflict" } ?? "unverified"
                print(f.string(from:g.started), g.won == true ? "W" : "L", g.progression,
                      "afterObserved=" + (g.after != nil ? "yes" : "no"),
                      "rule=" + (inf?.rule ?? "-"), "streak=" + String(inf?.winStreakBefore ?? 0), verdict)
            }
            exit(0)
        }
        if let index = CommandLine.arguments.firstIndex(of:"--journal-check") {
            let db = TrackerStatDatabase(path:":memory:")
            do {
                try LiveChecks.journal(Array(CommandLine.arguments.dropFirst(index+1)),database:db)
                exit(0)
            } catch { print(error.localizedDescription); exit(1) }
        }
        if let index = CommandLine.arguments.firstIndex(of:"--ladder-check") {
            for path in CommandLine.arguments.dropFirst(index+1) {
                guard let cg = NSImage(contentsOfFile:path)?.cgImage(forProposedRect:nil,context:nil,hints:nil),
                      let reading = LobbyVision.read(cg) else { print("Unrecognized"); exit(1) }
                print(reading.text)
            }
            exit(0)
        }
        if let index = CommandLine.arguments.firstIndex(of:"--live-check") {
            do {
                try LiveChecks.run(CommandLine.arguments.dropFirst(index+1).first)
                exit(0)
            } catch { print(error.localizedDescription); exit(1) }
        }
        if CommandLine.arguments.contains("--backend-self-test") {
            Task { @MainActor in
                let ok = await BackendSelfTest.run()
                print(ok ? "BACKEND SELF TEST: PASS" : "BACKEND SELF TEST: FAIL")
                exit(ok ? 0 : 1)
            }
            return
        }
        if CommandLine.arguments.contains("--reference-update-cli") {
            Task { @MainActor in
                let lib = ReferenceLibraryBackend()
                await lib.loadIfNeeded()
                await ReferenceLibraryAutoUpdater.shared.checkNow(library: lib)
                let u = ReferenceLibraryAutoUpdater.shared
                let c = lib.data?.meta.counts ?? [:]
                print("REFERENCE UPDATE CLI: source=\(lib.data?.meta.source ?? "-") cards=\(c["cards"] ?? 0) standard=\(c["standard"] ?? 0) arena=\(c["arena"] ?? 0) heroes=\(c["heroes"] ?? 0) trinkets=\(c["trinkets"] ?? 0) minions=\(c["minions"] ?? 0) error=\(u.lastError ?? "-")")
                exit(u.lastError == nil ? 0 : 1)
            }
            return
        }
        if let appIcon = FSIconStore.appIconImage() {
            NSApplication.shared.applicationIconImage = appIcon
        }
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Firestone") {
            ShellView()
                .environmentObject(store)
                .environmentObject(decks)
                .environmentObject(metaDecks)
                .environmentObject(stats)
                .environmentObject(ranking)
                .environmentObject(builder)
                .environmentObject(bgHeroes)
                .environmentObject(bgQuests)
                .environmentObject(bgYourStats)
                .environmentObject(bgRating)
                .environmentObject(bgCards)
                .environmentObject(bgPerfect)
                .environmentObject(arenaRuns)
                .environmentObject(arenaStats)
                .environmentObject(arenaTier)
                .environmentObject(arenaCards)
                .environmentObject(arenaHighWins)
                .environmentObject(replays)
                .environmentObject(achievements)
                .environmentObject(tavernBrawl)
                .environmentObject(streams)
                .environmentObject(mercenaries)
                .environmentObject(bgSimulator)
                .environmentObject(duels)
                .environmentObject(duelPersonal)
                .environmentObject(duelTreasures)
                .environmentObject(duelHighWins)
                .environmentObject(duelBuckets)
                .environmentObject(duelDeckbuilder)
                .environmentObject(collectionCards)
                .environmentObject(collectionExtras)
                .environmentObject(referenceLibrary)
                .frame(minWidth: 980, minHeight: 680)
                .preferredColorScheme(.dark)
                .task {
                    await referenceLibrary.loadIfNeeded()
                    live.start(referenceLibrary)
                    await ReferenceLibraryAutoUpdater.shared.start(library: referenceLibrary)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 860)
        .commands {
            CommandMenu("Live Tracker") {
                Toggle("Constructed overlays", isOn: $live.enabled)
                Toggle("Click through", isOn: $live.locked)
                Button("Reset windows") { live.hidden = []; live.positions = [:] }
                Text(live.state.phase.isEmpty ? "Waiting for Hearthstone" : live.state.phase)
            }
            CommandMenu("Navigate") {
                Button("Back") { store.back() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(store.backStack.isEmpty)
                Divider()
                ForEach(AppSection.allCases) { section in
                    Button(section.title) { store.select(section: section) }
                }
            }
        }
    }
}
