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
    @StateObject private var cardUsage = CardUsageBackend()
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
        if CommandLine.arguments.contains("--settings-check"), CommandLine.arguments.contains("--integration-check") {
            Task { @MainActor in
                do { try await SettingsCheck.run(); exit(0) }
                catch { print("Settings failure",error); exit(1) }
            }
            RunLoop.main.run()
            exit(1)
        }
        if CommandLine.arguments.contains("--loopback-peer") { exit(OverlayChecks.peer()) }
        if CommandLine.arguments.contains("--cloud-check") {
            Task {
                do {
                    let records = try CloudLocal.collect()
                    print("Local",Dictionary(grouping:records,by:\.kind).mapValues(\.count))
                    if CommandLine.arguments.contains("--cloud-bind") {
                        let connection = try JSONDecoder().decode(CloudConnection.self,from:FileHandle.standardInput.readDataToEndOfFile())
                        _ = try await CloudAPI(connection:connection).list()
                        try connection.save()
                    }
                    if CommandLine.arguments.contains("--cloud-upload") {
                        let api = CloudAPI(connection:try CloudConnection.load())
                        let result = try await api.sync()
                        print("Remote",result.rows.count,"changed",result.changed,"conflicts",result.conflicts)
                        guard result.conflicts == 0 else { throw CloudFailure.invalid }
                        for kind in ["bg","constructed","arena"] {
                            if let row = result.rows.first(where:{ $0.kind == kind }) {
                                let data = try await api.retrieve(row)
                                guard records.contains(where:{ $0.id == row.id && $0.payload == String(decoding:data,as:UTF8.self) }) else { throw CloudFailure.invalid }
                                print("Verified",kind,data.count)
                            }
                        }
                    }
                    exit(0)
                } catch { print("Cloud check failed", (error as? CloudFailure)?.rawValue ?? String(describing:type(of:error))); exit(1) }
            }
            return
        }
        FSFonts.registerAll()
        #if DEBUG
        if CommandLine.arguments.contains("--arena-ai-evaluate") {
            do {
                let result = try AIReport.load(.arena,root:ReferenceLibraryCache.directoryURL,check:AITraining.checkScene)
                if let r = result, let summary = r.arena {
                    print("Arena AI: groups",r.groups,"trained",r.trained,"test",r.test.count,
                          "snapshots",summary.snapshotCount,"strategy",r.correct,"preference",summary.personalHits,
                          "low-cost",r.baseline)
                } else { print("No eligible Arena draft records") }
                exit(0)
            } catch { print("Arena evaluation unavailable"); exit(1) }
        }
        if let i = CommandLine.arguments.firstIndex(of:"--overlay-previews"),i+1 < CommandLine.arguments.count {
            Task { @MainActor in
                do { try await PreviewCheck.run(CommandLine.arguments[i+1]); exit(0) } catch { print(error); exit(1) }
            }
            return
        }
        #endif
        if CommandLine.arguments.contains("--overlay-check") {
            Task { @MainActor in
                do { try await OverlayChecks.run(); exit(0) }
                catch { print("Overlay check failed",error); exit(1) }
            }
            return
        }
        if let i = CommandLine.arguments.firstIndex(of:"--bg-check") {
            Task { @MainActor in
                do {try await BGCheck.run(Array(CommandLine.arguments.dropFirst(i+1)));exit(0)}
                catch {print(error);exit(1)}
            }
            return
        }
        if let i = CommandLine.arguments.firstIndex(of:"--arena-check") {
            Task { @MainActor in
                do { try await ArenaChecks.run(Array(CommandLine.arguments.dropFirst(i+1))); exit(0) }
                catch { print(error); exit(1) }
            }
            return
        }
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
            print("argusPortalShuffles", m.argusPortalShuffles.map { "\($0.key)=\($0.value)" }.sorted().joined(separator:", "))
            print("locations", m.entities.filter { $0.value.type == "LOCATION" || $0.value.card == "FIR_907" }.map { "\($0.key):\($0.value.card)/\($0.value.owner)/zone\($0.value.zone)/entered\($0.value.entered)" }.sorted().joined(separator:" | "))
            if i+3 < CommandLine.arguments.count, let me=m.me,
               var deck=LiveDeck.decode(CommandLine.arguments[i+3],name:"audit") {
                let rem=m.remaining(deck)
                print("deckCount",m.cards(me,"DECK").count,"remainingSum",rem.map { $0.values.reduce(0,+) } ?? -1,
                      "remainingNil",rem==nil,"deckOrigin",deck.cards.values.reduce(0,+))
                let lib=m.cards(me,"DECK")
                print("deckEnts", m.entities.filter { $0.value.owner == me && $0.value.zone == "DECK" }.map { "\($0.key):\($0.value.card)/\($0.value.original)/\($0.value.type)/gen\($0.value.generated)" }.joined(separator:" | "))
                print("oppDeckEnts", m.entities.filter { $0.value.owner == 3-me && $0.value.zone == "DECK" && (!$0.value.card.isEmpty || $0.value.concealed) }.map { "\($0.key):\($0.value.card)/\($0.value.original)/type\($0.value.type)/conc\($0.value.concealed)/gen\($0.value.generated)" }.joined(separator:" | "))
                print("libKnown",lib.filter { !$0.card.isEmpty }.count,"libConcealed",lib.filter{$0.concealed}.count,
                      "libKnownReturn",lib.filter{$0.knownReturn}.count,"libEmpty",lib.filter{$0.card.isEmpty}.count)
                // Diagnostic copy of the fallback calculation in remaining(_:).
                var counts = deck.cards
                for e in m.entities.values where e.countsAgainstDeck(of:me) {
                    if let n = counts[e.original], n > 0 { counts[e.original] = n-1 }
                }
                print("fallbackRawSum", counts.values.reduce(0,+), "diff", counts.values.reduce(0,+) - m.cards(me,"DECK").count)
                print("counts", counts.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator:" "))
                let used = m.entities.values.filter { $0.owner == me && ["HAND","PLAY","SECRET","GRAVEYARD","REMOVEDFROMGAME","SETASIDE"].contains($0.zone) }
                print("usedEntities", used.count, "noOriginal", used.filter { $0.original.isEmpty }.count, "generated", used.filter{$0.generated}.count)
                print("usedDetails", used.filter { !$0.generated }.map { "\($0.card)/\($0.original)/\($0.zone)/\($0.type)" }.joined(separator:" | "))
                print("wasMine", used.filter{$0.wasMine}.count, "ownerNeMe", used.filter{$0.owner == me}.count)
                let allUsed = m.entities.values.filter { ["HAND","PLAY","SECRET","GRAVEYARD","REMOVEDFROMGAME","SETASIDE"].contains($0.zone) && !$0.generated && $0.isCard && !$0.original.isEmpty }
                print("onlyWasMine", allUsed.filter{$0.wasMine && $0.owner != me}.map { "\($0.card)/\($0.original)/\($0.zone)/\($0.type)/gen\($0.generated)" }.joined(separator:" | "))
                print("onlyOwner", allUsed.filter{$0.owner == me && !$0.wasMine}.map { "\($0.card)/\($0.original)/\($0.zone)/\($0.type)/gen\($0.generated)" }.joined(separator:" | "))
                for e in used where e.original.isEmpty || e.generated { print("  suspect zone", e.zone, "card", e.card, "type", e.type, "orig", e.original, "gen", e.generated) }
                for id in [52,51] { if let e = m.entities[id] { print("entity",id,e.owner,e.zone,e.card,e.original,e.wasMine,e.generated,e.isCard) } }
            }
            if let me=m.me {
                print("counters", m.counters.map { "\($0.key):\($0.value)" }.sorted().joined(separator:" | "))
                let gy = m.cards(me,"GRAVEYARD")
                let groups = Dictionary(grouping: gy) { "\($0.card)|type=\($0.type)|gen=\($0.generated)" }
                print("otherRows", gy.count, groups.map { "\($0.key)=\($0.value.count)" }.sorted().joined(separator:" | "))
                for (i,e) in m.cards(3-me,"PLAY").filter({ $0.type == "MINION" }).enumerated() {
                    print("oppBoard",i,"card",e.card,"entered",e.entered,"round",max(1,(e.entered+1)/2),"owner",e.owner,"type",e.type,"pos",e.position,"gen",e.generated)
                }
                for (i,e) in m.cards(me,"PLAY").filter({ $0.type == "MINION" }).enumerated() {
                    print("myBoard",i,"card",e.card,"entered",e.entered,"round",max(1,(e.entered+1)/2),"owner",e.owner,"type",e.type,"pos",e.position,"gen",e.generated)
                }
            }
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
        if let i = CommandLine.arguments.firstIndex(of: "--bg-curves-api"), i + 1 < CommandLine.arguments.count {
            let url = CommandLine.arguments[i + 1]
            Task { @MainActor in
                let store = BGHeroCurveStore.shared
                await store.refreshFromAPI(urlOverride: url)
                print("BG CURVES API: apiHeroes=\(store.apiOverride.count) status=\(store.status) error=\(store.lastError ?? "-")")
                if let g = store.guide(for: "BG24_HERO_100") { print("sample BG24_HERO_100 source=\(g.source ?? "-") best=\(g.best?.turns ?? [])") }
                if let g = store.guide(for: "BG23_HERO_303") { print("sample BG23_HERO_303 source=\(g.source ?? "-") best=\(g.best?.turns ?? [])") }
                exit(store.lastError == nil ? 0 : 1)
            }
            return
        }
        if CommandLine.arguments.contains("--constructed-ux-check") {
            Task { @MainActor in
                let b = ConstructedBackend()
                await b.loadIfNeeded()
                let all = b.decks
                print("CONSTRUCTED UX CHECK total=\(all.count)")
                for cls in ["潜行者", "德鲁伊", "死亡骑士"] {
                    let rows = applyMyDeckFilters(all, heroClass: cls, sortBy: "按最近使用排序", replayFilter: "所有回放")
                    print("  class=\(cls) -> \(rows.count) : \(rows.prefix(2).map(\.deckName).joined(separator: ", "))")
                }
                for sort in ["按最近使用排序", "按胜率排序", "按对局数排序"] {
                    let rows = applyMyDeckFilters(all, heroClass: "所有职业", sortBy: sort, replayFilter: "所有回放")
                    print("  sort=\(sort) first=\(rows.first?.deckName ?? "-") wr=\(rows.first?.winRate ?? 0) games=\(rows.first?.totalGames ?? 0) daysAgo=\(rows.first?.daysAgo ?? 0)")
                }
                print("  replay=有回放 -> \(applyMyDeckFilters(all, heroClass: "所有职业", sortBy: "按最近使用排序", replayFilter: "有回放").count) 无回放 -> \(applyMyDeckFilters(all, heroClass: "所有职业", sortBy: "按最近使用排序", replayFilter: "无回放").count)")
                exit(0)
            }
            return
        }
        if CommandLine.arguments.contains("--bg-curves-check") {
            Task { @MainActor in
                let store = BGHeroCurveStore.shared
                print("BG CURVES derived=\(store.derivedHeroCount) heroes localOverride=\(store.localOverride.count) api=\(store.apiOverride.count) error=\(store.lastError ?? "-")")
                for (hero, guides) in store.derived.sorted(by: { $0.key < $1.key }) {
                    if let g = guides.first {
                        print("  \(hero): best=\(g.best?.turns.map(String.init).joined(separator: "-") ?? "-") most=\(g.mostPlayed?.turns.map(String.init).joined(separator: "-") ?? "-") reaches=\(g.reaches ?? [:]) notes=\(g.notes ?? "")")
                    }
                }
                exit(0)
            }
            return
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
            DesktopZoom { ShellView() }
                .environmentObject(store)
                .environmentObject(decks)
                .environmentObject(metaDecks)
                .environmentObject(stats)
                .environmentObject(ranking)
                .environmentObject(builder)
                .environmentObject(cardUsage)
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
                .onOpenURL { url in
                    if replays.openLocal(url) { store.select(section:.replays) }
                }
                .frame(minWidth: 980, minHeight: 680)
                .preferredColorScheme(.dark)
                .task {
                    #if DEBUG
                    if CommandLine.arguments.contains("--replay-ui-check") {
                        await referenceLibrary.loadIfNeeded()
                        store.select(section:.replays)
                        return
                    }
                    #endif
                    if CommandLine.arguments.contains("--mode-check") {
                        await referenceLibrary.loadIfNeeded()
                        await SettingsCheck.visitModes(store)
                        return
                    }
                    // A diagnostic run must never start background uploads or prompt for Keychain.
                    guard !SettingsWindow.isDiagnostic else { return }
                    await referenceLibrary.loadIfNeeded()
                    live.openTrackerSettings = { [weak store] in store?.openSettings?() }
                    IndependentStats.shared.start()
                    live.start(referenceLibrary)
                    SettingsShortcut.start()
                    BGStore.shared.startStats()
                    CloudHistory.shared.start()
                    await ReferenceLibraryAutoUpdater.shared.start(library: referenceLibrary)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1512, height: 942)
        .commands {
            CommandGroup(replacing:.appSettings) {
                Button("设置…") { store.select(section:.general) }.keyboardShortcut(",",modifiers:.command)
            }
            CommandMenu("Cloudflare") {
                Button("云端战绩…") { CloudHistory.shared.show(referenceLibrary) }
            }
            CommandMenu("Live Tracker") {
                Toggle("Live overlays", isOn: $live.enabled)
                Toggle("Click through", isOn: $live.locked)
                Text("⌥ 拖动浮窗，⌥ 双击还原位置")
                Button("Reset windows") { live.resetTrackers(); OverlayPosition.shared.resetAll() }
                Text(live.state.phase.isEmpty ? "Waiting for Hearthstone" : live.state.phase)
            }
            CommandMenu("Navigate") {
                Button("Back") { store.back() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(store.backStack.isEmpty)
                Divider()
                ForEach(AppSection.rail + [.general]) { section in
                    Button(section.title) { store.select(section: section) }
                }
            }
        }
    }
}
