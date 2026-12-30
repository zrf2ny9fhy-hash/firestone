import SwiftUI
import AppKit
import Combine

private extension LiveMatch {
    var compactTrackers: Bool { (constructed && phase == .mulligan) || ((constructed || isArena) && phase == .battle) }
}

enum GameWindowLayout {
    // On a notched Mac the fullscreen Space can end just below the camera.
    // Allow one extra point for the menu bar separator, but never subtract
    // the Dock or the ordinary menu bar on an external display.
    static func fillsScreen(_ area: CGRect, frame: CGRect, safeTop: CGFloat) -> Bool {
        let top = safeTop > 0 ? safeTop + 1 : 1
        return abs(area.minX-frame.minX) <= 1 && abs(area.maxX-frame.maxX) <= 1
            && abs(area.minY-frame.minY) <= 1 && area.maxY <= frame.maxY + 1
            && area.maxY >= frame.maxY - top
    }

    // Side trackers have saved positions relative to the original anchor.
    // Only indicators attached to game elements use the camera-safe content rect.
    @MainActor static func trackerInset(for area:CGRect) -> CGFloat {
        NSScreen.screens.contains { area.contains($0.frame.insetBy(dx:1,dy:1)) } ? 0 : 28
    }

    @MainActor static func titleHeight(for area: CGRect) -> CGFloat {
        NSScreen.screens.contains { fillsScreen(area, frame:$0.frame, safeTop:$0.safeAreaInsets.top) } ? 0 : 28
    }
}

// Game-content coordinates, excluding the macOS title bar. Keep the entire
// marker above the portrait, including the border at the user's chosen scale.
enum BoardOrderLayout {
    static let diameter:CGFloat = 23
    static func center(index:Int, count:Int, own:Bool, size:CGSize, scale:CGFloat) -> CGPoint {
        let pitch = size.height * 0.127
        let x = size.width/2 + (CGFloat(index) - CGFloat(count-1)/2) * pitch
        // Keep a single baseline at normal portrait height regardless of taunt.
        let top = size.height * (own ? 0.468 : 0.300)
        return CGPoint(x:x,y:top - (diameter + 1.5) * scale/2 - 2)
    }
}

// Use full game coordinates for layout and drag persistence, but only allocate
// a transparent AppKit surface covering the visible markers during combat.
struct BattleMarkerViewport: Equatable {
    let size:CGSize
    let crop:CGRect // top-left game coordinates

    var offset:CGSize {
        CGSize(width:size.width/2-crop.midX,height:size.height/2-crop.midY)
    }

    @MainActor static func make(area:CGRect,title:CGFloat,match:LiveMatch) -> Self? {
        guard match.phase == .battle, let me = match.me, !OverlayPosition.shared.editing else { return nil }
        let prefs = SettingsCenterBackend.shared
        let content = CGSize(width:area.width,height:area.height-title)
        var box = CGRect.null
        func include(_ p:CGPoint, radius:CGFloat) {
            box = box.union(CGRect(x:p.x-radius,y:p.y-radius,width:2*radius,height:2*radius))
        }
        if prefs.flag("dectrackerShowOpponentTurnDraw") {
            let n = match.opponentHand.count
            // Include the classic Coin extending below its badge.
            let radius = 6 + 25 * prefs.factor("decktrackerOpponentHandScale")
            for i in 0..<n {
                let corner = OpponentHandLayout.corner(index:i,count:n,size:content)
                let p = HUDMarker.center(key:"opponent.hand.\(i)",point:corner,size:content)
                include(CGPoint(x:p.x,y:p.y+title),radius:radius)
            }
        }
        if prefs.flag("decktrackerShowMinionPlayOrderOnBoard") {
            let scale = prefs.factor("decktrackerMinionPlayOrderScale")
            let weapon = prefs.flag("decktrackerShowWeaponPlayOrderOnBoard",false)
            for seat in [me,3-me] {
                let cards = match.cards(seat,"PLAY")
                let board = cards.filter { $0.type == "MINION" || $0.type == "LOCATION" }
                for i in board.indices {
                    let p = BoardOrderLayout.center(index:i,count:board.count,own:seat == me,size:content,scale:scale)
                    include(CGPoint(x:p.x,y:p.y+title),radius:5+13*scale)
                }
                if weapon && cards.contains(where: { $0.type == "WEAPON" }) {
                    let point = CGPoint(x:area.width/2-content.height*0.17,y:title+content.height*(seat == me ? 0.69 : 0.13))
                    include(HUDMarker.center(key:seat == me ? "weapon.me" : "weapon.them",point:point,size:area.size),radius:5+13*scale)
                }
            }
        }
        let crop = box.integral.intersection(CGRect(origin:.zero,size:area.size))
        return Self(size:area.size,crop:crop.isEmpty ? .zero : crop)
    }
}

struct BoardOrderBadge:View {
    @Environment(\.trackerTheme) private var theme
    let value:Int
    var body:some View {
        Text(String(value)).monospacedDigit().foregroundStyle(theme.text)
            .frame(width:BoardOrderLayout.diameter,height:BoardOrderLayout.diameter)
            .background(theme.panel,in:Circle())
            .overlay(Circle().stroke(theme == .arena ? theme.border : theme.text,
                                     lineWidth:theme == .arena ? 0.6 : 1.5))
    }
}

struct LiveSettlement {
    let totals: TrackerStatTotals?
    let rankLabel: String
}

@MainActor
final class LiveOverlay: ObservableObject {
    static let shared = LiveOverlay()
    static var related: [String:[String]] { ZhCardIndex.shared.related }
    func toggleBGPanel() { bgPanels.togglePanel() }
    private let bgPanels = BGOverlay()
    private let arenaPanels = ArenaOverlay()
    @Published var state = LiveSnapshot()
    @Published private(set) var markerViewport:BattleMarkerViewport?
    @Published private(set) var gameTitleHeight: CGFloat = 0
    @Published var rates = [String:TrackerStatDatabase.OpeningRate]()
    @Published var matchup: TrackerStatTotals?
    @Published var previewTotals: TrackerStatTotals?
    @Published var record: TrackerStatRecord?
    private var activeKey = ""
    private var syncedMyDecksSignature = ""
    private var lobbyScans = LobbyScanSchedule()
    private var liveDeck: DeckSummary?
    var liveSummary: DeckSummary? { liveDeck }
    @Published private(set) var ladder: LadderReading?
    @Published private(set) var settlement: LiveSettlement?
    @Published private(set) var writeFailed = false
    private var epoch = UUID()
    private var scanning = false
    private var candidate: LadderReading?
    private var stableSince = Date.distantPast
    private var ocrCode: String?
    private var pending = [String:LocalGame]()
    private var postKey: String?
    private var seenLiveKey: String?
    private var lastValidScan = Date.distantPast
    private var lobbyEntered = Date.distantPast
    @Published var enabled = true {
        didSet { epoch = UUID(); candidate = nil; ladder = nil; ocrCode = nil; manualCode = nil }
    }
    @Published var locked = false
    // A click on the board should dismiss a pinned tooltip without
    // invalidating every SwiftUI overlay, counter and card row.
    let dismissDetails = PassthroughSubject<Void,Never>()
    private var outside: Any?
    /// After the plugin recognises the standard decks from Decks.log, mirror them into the
    /// MyDecks store. The id matches the stats key (`live-<code>`), so the MyDecks page's
    /// SQLite totals and win/loss counts link up automatically.
    private func syncRecognizedDecksToMyDecks() {
        let sources = state.decks.decks.values.filter { !$0.cards.isEmpty }
        guard !sources.isEmpty else { return }
        let signature = sources.map { $0.code + $0.name }.sorted().joined(separator: "|") + "|\(catalog.count)"
        guard signature != syncedMyDecksSignature else { return }
        syncedMyDecksSignature = signature
        var all = MyDecksStore.shared.loadOrSeed()
        var changed = false
        for deck in sources {
            let id = "live-" + deck.code
            let cards: [DeckCard] = deck.cards.map { id, count in
                let c = cardReference(id)
                return DeckCard(id: id, name: OfficialCardCatalog.shared.name(id) ?? c?.name ?? id, cost: c?.cost ?? 0, count: count,
                                rarity: c?.rarity ?? "", isLegendary: c?.rarity?.uppercased() == "LEGENDARY")
            }.sorted { ($0.cost, $0.name) < ($1.cost, $1.name) }
            // Derive the class from the deck's class cards (reference cards carry class arrays).
            var classCounts: [String: Int] = [:]
            for (id, n) in deck.cards {
                for cls in catalog[id]?.classes ?? [] where cls.uppercased() != "NEUTRAL" {
                    classCounts[cls.uppercased(), default: 0] += n
                }
            }
            let heroClass = classCounts.max { $0.value < $1.value }.map { refClassLabel($0.key) } ?? "Neutral"
            let summary = DeckSummary(id: id, deckName: deck.name, archetype: "", heroClass: heroClass,
                                      format: deck.format, rank: "Unknown", totalGames: 0, totalWins: 0,
                                      daysAgo: 0, usedLabel: "Live", cards: cards, replays: [])
            if let i = all.firstIndex(where: { $0.id == id }) {
                if all[i].cards != summary.cards || all[i].deckName != summary.deckName ||
                    all[i].heroClass != summary.heroClass || all[i].format != summary.format {
                    all[i] = summary; changed = true
                }
            } else { all.insert(summary, at: 0); changed = true }
        }
        if changed && !MyDecksStore.shared.save(all) { syncedMyDecksSignature = "" }
    }

    private func resolvedTrackerHeight(slot: Int, area: CGRect) -> CGFloat {
        let defaultH = min(790, area.height * 0.79)
        let maxH = max(120, area.height - 12)
        guard let stored = heights[slot] else { return defaultH }
        return min(max(stored, 120), maxH)
    }
    func trackerHeight(slot: Int) -> CGFloat {
        let area = lastArea ?? Self.gameRect()
        guard let area, area.height > 0 else { return 706 }
        if slot == 1, state.match.compactTrackers, let frame = panels[1]?.frame {
            return frame.height / (SettingsCenterBackend.shared.factor("opponentOverlayScale") * SettingsCenterBackend.shared.factor("globalWidgetScale"))
        }
        return resolvedTrackerHeight(slot: slot, area: area)
    }
    func setTrackerHeight(slot: Int, to value: CGFloat, library: ReferenceLibraryBackend) {
        guard slot != 0 else { return }   // right-side tracker is not resizable
        guard let area = lastArea ?? Self.gameRect() else { return }
        let maxH = max(120, area.height - 12)
        if slot == 1 && state.match.compactTrackers {
            compactOpponentLimit = min(max(value,80),maxH)
        } else { heights[slot] = min(max(value, 120), maxH) }
        if state.scene == "TOURNAMENT", slot == 0 { lobbyManualHeight = true }
        present(area, library: library)
    }
    // AppKit bottom-edge grip callbacks. NSEvent.mouseLocation.y grows upward, so
    // dragging the bottom edge DOWN (smaller y) must increase the height.
    func beginResize(slot: Int) {
        resizingSlot = slot
        resizeStartHeights[slot] = trackerHeight(slot: slot)
        resizeStartMice[slot] = NSEvent.mouseLocation
    }
    func updateResize(slot: Int, library: ReferenceLibraryBackend) {
        guard resizingSlot == slot, let startH = resizeStartHeights[slot],
              let startMouse = resizeStartMice[slot] else { return }
        let mouse = NSEvent.mouseLocation
        setTrackerHeight(slot: slot, to: startH + startMouse.y - mouse.y, library: library)
    }
    func endResize(slot: Int) {
        resizeStartHeights[slot] = nil
        resizeStartMice[slot] = nil
        if resizingSlot == slot { resizingSlot = nil }
    }

    @Published var manualCode: String? { didSet { updatePreview() } }
    @Published var openingScope = OpeningScope() {
        didSet { refreshOpening() }
    }
    @Published private(set) var openingGames = 0
    @Published private(set) var exactMeta: MetaDeckRow?
    private var previewCode: String?
    private lazy var metaRows: [MetaDeckRow] = {
        guard let raw = UserDefaults.standard.string(forKey:ConstructedMetaBackend.apiURLKey), !raw.isEmpty,
              raw == UserDefaults.standard.string(forKey:"lastConstructedMetaCacheSource") else { return [] }
        let files = [ConstructedMetaBackend.cacheURL]
        for url in files {
            if let data = try? Data(contentsOf:url),
               let snapshot = try? JSONDecoder().decode(MetaDeckSnapshot.self,from:data) { return snapshot.decks }
        }
        return []
    }()
    var openingHero:String {
        guard let deck = selected else { return "" }
        var classes = [String:Int]()
        for (id,n) in deck.cards {
            for cls in catalog[id]?.classes ?? [] where StatFrame.classes.contains(StatFrame.slug(cls)) {
                classes[StatFrame.slug(cls),default:0] += n
            }
        }
        let selectedClass = LocalHistory.shared.games.first { $0.deck.id == "live-"+deck.code }?.deck.heroClass
        let hero = selectedClass.map(StatFrame.slug) ?? classes.max { $0.value < $1.value }?.key ?? "unknown"
        return hero
    }
    var openingRequest:String {
        guard IndependentStats.shared.uses(.constructed), let deck = selected,
              openingScope == OpeningScope(), ["Wild","Standard"].contains(deck.format) else { return "" }
        return deck.format+"|"+openingHero+"|"+deck.code
    }
    func loadOpeningStats() async {
        guard !openingRequest.isEmpty, let deck = selected else { return }
        await FirestoneMulliganBackend.shared.load(format:deck.format,classSlug:openingHero,deckCards:deck.cards)
    }
    var independentOpening:StatSlice? {
        let hub = IndependentStats.shared
        guard openingScope == OpeningScope(), let deck = selected,
              hub.independentFor(.constructed) || (hub.uses(.constructed) && !FirestoneMulliganBackend.shared.applies(to:deck)) else { return nil }
        return hub.slice("deck/"+deck.format+"/"+openingHero+"/")
    }
    private func refreshOpening() {
        guard let deck = selected else { openingGames = 0; rates = [:]; return }
        let id = "live-" + deck.code
        let sample = openingScope.sample(LocalHistory.shared.games,id:id)
        openingGames = sample.count
        rates = openingScope == OpeningScope() ? TrackerStatDatabase.shared.openingRates(deckID:id)
                                             : OpeningScope.rates(sample)
    }
    private func updatePreview() {
        guard state.scene == "TOURNAMENT", let deck = selected else {
            previewCode = nil
            if previewTotals != nil { previewTotals = nil }
            if exactMeta != nil { exactMeta = nil }
            if state.scene == "TOURNAMENT" {
                if !rates.isEmpty { rates = [:] }
                if openingGames != 0 { openingGames = 0 }
            }
            return
        }
        if previewCode != deck.code {
            previewCode = deck.code
            exactMeta = metaRows.first { row in
                guard row.detail.format == deck.format else { return false }
                var counts = [String:Int]()
                for (entries,sign) in [(row.detail.coreCards,1),(row.detail.removedCards,-1),(row.detail.addedCards,1)] {
                    for card in entries {
                        let id = card.id.split(separator:"-",maxSplits:1).last.map(String.init) ?? card.id
                        counts[id,default:0] += sign * card.count
                    }
                }
                return counts.filter { $0.value != 0 } == deck.cards
            }
        }
        refreshOpening()
        previewTotals = TrackerStatDatabase.shared.modeTotals(deckID:"live-"+deck.code,mode:ladder?.format ?? deck.format)
    }
    /// After the match end, fill the result overview with the *settled* data:
    /// totals from the DB (the game is flushed before present), and the rank from
    /// LocalGame.effectiveAfter (actual after reading or LadderInferenceEngine prediction).
    private func updateSettlement() {
        guard state.scene == "GAMEPLAY", state.match.phase == .ended,
              let game = LocalHistory.shared.games.first(where: { $0.id == state.gameKey }) else {
            settlement = nil
            return
        }
        let totals = TrackerStatDatabase.shared.modeTotals(deckID: game.deck.id, mode: game.deck.format)
        let before = LadderReading(format: game.deck.format, rank: game.deck.rank, stars: game.deck.stars)
        let after = game.effectiveAfter ?? before
        settlement = LiveSettlement(totals: totals, rankLabel: after.localized)
    }

    @Published var hidden = Set<Int>()
    @Published var minimized = Set<Int>()
    var openTrackerSettings: (() -> Void)?
    func resetTrackers() {
        hidden.removeAll()
        minimized.removeAll()
        compactOpponentLimit = nil
        dismissDetails.send()
        detail?.orderOut(nil)
        detailSlot = nil
    }
    func trackerActions(slot:Int) -> TrackerActions {
        var actions = TrackerActions(deckCode:slot == 0 ? selected?.code : nil, settings:{ [weak self] in
            let prefs = SettingsCenterBackend.shared
            prefs.clearFilters()
            prefs.selectedPage = slot == 0 ? "decktracker-your-deck" : "decktracker-opponent-deck"
            self?.openTrackerSettings?()
        }, minimize:{ [weak self] in
            self?.showDetail(slot:slot,mid:0,ref:nil)
            self?.minimized.insert(slot)
        }, close:{ [weak self] in
            self?.showDetail(slot:slot,mid:0,ref:nil)
            self?.hidden.insert(slot)
        })
        if slot == 0, state.match.isArena, state.match.phase == .battle, let run = arenaRun, run.id == ArenaStore.shared.current?.id {
            let key = state.gameKey, id = run.id
            actions.includesCorrection = run.includesCorrection
            actions.correctArenaScore = { [weak self] win in
                guard let self, self.state.gameKey == key, self.state.match.phase == .battle,
                      ArenaStore.shared.current?.id == id else { return }
                ArenaStore.shared.adjustScore(runID:id,before:key,adding:win)
                self.refreshArenaRecord()
            }
        }
        return actions
    }
    /// Per-column user-set height (absolute, slot 0/1). Once set by the bottom-edge
    /// drag, the length stays fixed; expanding/collapsing zones or other content
    /// changes do not alter it. nil -> default height.
    var heights = [Int:CGFloat]()
    // Design units, before the compact column is scaled to the game window.
    fileprivate var playerListHeight:CGFloat = 0
    fileprivate var opponentListHeight:CGFloat = 0
    private var compactOpponentLimit:CGFloat?
    /// Deck-select stage only: measured SwiftUI content height + fit probe + whether the
    /// user manually dragged the lobby column since the selected deck last changed.
    private var fitProbes = [Int: () -> CGFloat]()
    private var lobbyManualHeight = false
    private var lastLobbyDeckCode: String?
    /// One-time content auto-fit when the scene/phase changes (e.g. lobby -> mulligan -> battle).
    /// Within a phase the chosen height stays fixed (collapse/expand doesn't resize).
    private var settingsRevision = -1
    private var lastFitPhaseKey = ""
    private var phaseFitPending = true
    /// While a bottom grip is being dragged, suppress the whole-panel move gesture.
    var resizingSlot: Int?
    private var resizeStartHeights = [Int:CGFloat]()
    private var resizeStartMice = [Int:CGPoint]()
    private var lastArea: CGRect?
    private var detail: OverlayPanel?
    private var detailSlot: Int?
    private var panels = [Int:OverlayPanel]()
    private var task: Task<Void,Never>?
    private let feed = LiveFeed()
    private(set) var catalog = [String:RefCard]()
    func cardReference(_ id:String) -> RefCard? {
        OfficialCardCatalog.shared.reference(id, fallback:catalog[id])
    }
    private enum TrackerScope: Equatable {
        case lobby(String)
        case match(String,Int,String,String)
    }
    private var columnScope: TrackerScope?
    private var ownsTrackers = true
    private var instanceEvents: AnyCancellable?
    private var showingArenaOverview = false
    fileprivate var arenaRun: DraftRun? { state.arenaRun(ArenaStore.shared.current) }

    var selected: LiveDeck? {
        guard state.trackerReady else { return nil }
        if state.scene == "GAMEPLAY", state.match.isArena {
            guard let run = arenaRun else { return nil }
            return LiveDeck(name:run.mode+" · "+run.heroClass,code:"",cards:run.counts,format:state.match.format)
        }
        if state.scene == "TOURNAMENT", let code = manualCode ?? ocrCode {
            return state.decks.decks.values.first { $0.code == code }
        }
        return state.queuedDeck
    }

    // Two installed copies can have the same bundle ID but independent
    // NSPanel dictionaries. Elect one owner only on app lifecycle events.
    private static func trackerOwner(_ instances:[(start:Date,pid:pid_t)]) -> pid_t? {
        instances.min { ($0.start,$0.pid) < ($1.start,$1.pid) }?.pid
    }
    private func watchTrackerInstances() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let center = NSWorkspace.shared.notificationCenter
        instanceEvents = center.publisher(for:NSWorkspace.didLaunchApplicationNotification)
            .merge(with:center.publisher(for:NSWorkspace.didTerminateApplicationNotification))
            .receive(on:DispatchQueue.main)
            .sink { [weak self] event in
                guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == id else { return }
                self?.updateTrackerOwner(id)
            }
        updateTrackerOwner(id)
    }
    private func updateTrackerOwner(_ id:String) {
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier:id)
            .filter { !$0.isTerminated && $0.activationPolicy != .prohibited }
            .map { ($0.launchDate ?? .distantFuture,$0.processIdentifier) }
        let pid = NSRunningApplication.current.processIdentifier
        ownsTrackers = (Self.trackerOwner(instances) ?? pid) == pid
        if !ownsTrackers { retirePreviousColumns(for:state) }
    }

    func start(_ library: ReferenceLibraryBackend) {
        guard task == nil else { return }
        watchTrackerInstances()
        OverlayPosition.shared.watch()
        outside = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.state.scene == "TOURNAMENT" { self.lobbyScans.clicked() }
                guard self.panels.values.contains(where: \.isVisible) else { return }
                self.dismissDetails.send()
            }
        }
        task = Task {
            var generation = -1
            let root = URL(fileURLWithPath: "/Applications/Hearthstone/Logs")
            var lastConcessionSession = ""
            var transitions = TurnTransition()
            let previous = BGStore.shared.games
            Task {
                let recovered = await Task.detached(priority:.utility) { BGRecovery.recover(previous,root:root) }.value
                for game in recovered where BGStore.shared.live?.game.id != game.id {
                    BGStore.shared.record(game)
                }
            }
            while !Task.isCancelled {
                if generation != library.dataGeneration || (catalog.count <= ArenaVision.heroes.count && library.data != nil) {
                    generation = library.dataGeneration
                    arenaPanels.invalidate()
                    catalog = Dictionary(((library.data?.cards ?? []) + (library.data?.tokens ?? []) + ArenaVision.heroes).map { ($0.id,$0) }, uniquingKeysWith: { a,_ in a })
                    objectWillChange.send()
                }
                if enabled, let next = await feed.poll(root: root,model:AIShadowControl.shared.model) {
                    if !next.session.isEmpty, next.session != lastConcessionSession {
                        lastConcessionSession = next.session
                        let current = URL(fileURLWithPath:next.session).lastPathComponent + "-"
                        let archived = BGStore.shared.games.filter { game in
                            !game.ended && !(game.segments?.last ?? game.id).hasPrefix(current)
                        }
                        Task {
                            let recovered = await Task.detached(priority:.utility) {
                                BGConcessionLog.recover(archived,root:root)
                            }.value
                            for game in recovered { BGStore.shared.recoverConcession(game) }
                        }
                    }
                    // Tear down old hosts before publishing the next match or
                    // processing potentially slow history and statistics writes.
                    retirePreviousColumns(for:next)
                    let changed = next.session != state.session || next.match.serial != state.match.serial ||
                        next.scene != state.scene || next.gameKey != state.gameKey
                    if changed || next.decks.selected != state.decks.selected { manualCode = nil }
                    if changed {
                        resetTrackers()
                        epoch = UUID()
                        candidate = nil
                        ladder = nil
                        ocrCode = nil
                        lobbyEntered = Date()
                        lobbyScans = LobbyScanSchedule()
                    }
                    state = next
                    ArenaStore.shared.consume(next,catalog:catalog)
                    BGStore.shared.update(next)
                    if let message = transitions.advance(next,bg:BGStore.shared.live) { TurnAlert.show(message) }
                    refreshWidgets()
                    capture(next)
                    // Flush before present so the result overview already has this game's
                    // settled W/L + rank, with no flash of pre-match totals.
                    if !pending.isEmpty { flushGames() }
                    updatePreview()
                    syncRecognizedDecksToMyDecks()
                }
                MatchRecording.shared.observe(state)
                if settingsRevision != SettingsCenterBackend.shared.revision {
                    settingsRevision = SettingsCenterBackend.shared.revision
                    refreshWidgets()
                    objectWillChange.send()
                }
                let isBG = state.scene=="BACON" || (state.scene=="GAMEPLAY" && state.battleground != nil)
                let needsArea = ownsTrackers && (!state.phase.isEmpty || (state.drafting && state.trackerReady))
                let gameRect = enabled && (needsArea || isBG) ? Self.gameRect() : nil
                let area = needsArea ? gameRect : nil
                bgPanels.update(isBG ? gameRect : nil,scene:state.scene,library:library,locked:locked)
                arenaPanels.update(area:(state.drafting || state.isArenaRecapPhase) ? area : nil,state:state,catalog:catalog,locked:locked)
                present(area, library: library)
                // Retry any writes that failed before present.
                if !pending.isEmpty { flushGames() }
                let now = Date()
                let lobbySize = enabled && state.trackerReady && state.scene == "TOURNAMENT" ? area?.size : nil
                if lobbyScans.due(size:lobbySize, at:now, busy:scanning,
                                  settling:postKey != nil && now.timeIntervalSince(lobbyEntered) < 15,
                                  confirming:candidate != nil && candidate != ladder) {
                    DeckSelectOCR.requestPermissionIfNeeded()
                    scanning = true
                    let scanGeneration = lobbyScans.generation
                    let token = epoch
                    let known = state.decks.decks.values.map(\.name)
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        defer { self.scanning = false }
                        let scan = await DeckSelectOCR.scan(known:known)
                        guard token == self.epoch, self.enabled, self.state.trackerReady, self.state.scene == "TOURNAMENT",
                              scanGeneration == self.lobbyScans.generation,
                              Self.gameRect()?.size == lobbySize else { return }
                        self.receive(scan)
                    }
                }
                try? await Task.sleep(nanoseconds: isBG ? 155_000_000 : 400_000_000)
            }
        }
    }

    private func receive(_ scan:DeckSelectOCR.Scan?) {
        if let name = scan?.name {
            let matches = state.decks.decks.values.filter { $0.name == name }
            if matches.count == 1, ocrCode != matches[0].code {
                ocrCode = matches[0].code
                updatePreview()
            }
        }
        guard let reading = scan?.reading else {
            candidate = nil
            if ladder != nil, Date().timeIntervalSince(lastValidScan) > 12 { ladder = nil }
            return
        }
        lastValidScan = Date()
        if candidate != reading { candidate = reading; stableSince = Date(); return }
        let history = LocalHistory.shared
        let last = history.selection
        let deckCode = ocrCode
        let now = Date()
        if now.timeIntervalSince(lobbyEntered) > 90 { postKey = nil }
        let settling = postKey == state.gameKey && now.timeIntervalSince(lobbyEntered) >= 2 &&
            now.timeIntervalSince(stableSince) >= 1 && reading.rank != nil &&
            (reading.stars != nil || reading.rank?.hasPrefix("Legend") == true || now.timeIntervalSince(lobbyEntered) > 12)
        guard ladder != reading || last?.deckCode != deckCode || settling ||
            now.timeIntervalSince(last?.observed ?? .distantPast) > 60 else { return }
        let sample = LobbySample(reading:reading,deckCode:deckCode,afterKey:state.gameKey,observed:now)
        let previous = settling ? history.games.first(where:{ $0.id == postKey }) : nil
        guard TrackerStatDatabase.shared.saveLobby(sample,settling:previous) else { writeFailed = true; return }
        if settling { postKey = nil }
        writeFailed = !pending.isEmpty
        ladder = reading
        history.reload()
        updatePreview()
    }

    private func flushGames() {
        let db = TrackerStatDatabase.shared
        var changed = false
        for game in pending.values.sorted(by:{ $0.started < $1.started }) where db.persist(game) {
            pending[game.id] = nil
            changed = true
            if game.id == state.gameKey, game.type == "GT_RANKED",
               seenLiveKey == game.id || Date().timeIntervalSince(game.ended) < 90 {
                postKey = game.id
            }
        }
        writeFailed = !pending.isEmpty
        if changed { LocalHistory.shared.reload(); updatePreview(); updateSettlement() }
    }

    func summary(_ m:LiveMatch, _ deck:LiveDeck?, session:String, sample:LobbySample?) -> DeckSummary {
        let before = sample?.before(m,session:session)
        let cards = (deck?.cards ?? [:]).map { id,count in
            let c = cardReference(id)
            return DeckCard(id:id,name:OfficialCardCatalog.shared.name(id) ?? c?.name ?? id,cost:c?.cost ?? 0,count:count,rarity:c?.rarity ?? "",isLegendary:c?.rarity?.uppercased() == "LEGENDARY")
        }.sorted { ($0.cost,$0.id) < ($1.cost,$1.id) }
        let hero = refClassLabel(m.classes[m.me ?? 0] ?? "Unknown")
        return DeckSummary(id:"live-"+(deck?.code ?? "unassigned-"+hero),deckName:deck?.name ?? "Unassigned · "+hero,archetype:"",heroClass:hero,
            format:m.isBrawl ? "Brawl" : m.format.isEmpty ? (before?.format ?? deck?.format ?? "Unknown") : m.format,
            rank:m.type == "GT_RANKED" ? before?.rank ?? "Unknown" : "Unranked",
            totalGames:0,totalWins:0,daysAgo:0,usedLabel:"Live",cards:cards,replays:[],stars:before?.stars)
    }

    private func refreshArenaRecord() {
        let match = state.match
        rates = [:]
        matchup = nil
        record = nil
        guard let run = arenaRun, let deck = selected else { liveDeck = nil; settlement = nil; return }
        liveDeck = summary(match,deck,session:state.session,sample:nil)
        let score = run.score.map { String(format:"☆ %.1f",$0) } ?? "☆ –"
        record = TrackerStatRecord(deckID:run.id,deckName:deck.name,mode:run.mode,rank:score,
                                   wins:run.wins,losses:run.losses,lastRecognized:run.created)
        if let me = match.me, let hero = match.classes[3-me] {
            let games = run.games.filter { $0.opponent == refClassLabel(hero) }
            matchup = .init(wins:games.filter { $0.won == true }.count,losses:games.filter { $0.won == false }.count)
        }
        if match.phase == .ended { settlement = LiveSettlement(totals:run.totals,rankLabel:score) }
    }
    private func capture(_ next:LiveSnapshot) {
        let match = next.match
        if next.scene != "GAMEPLAY" || match.phase != .ended { settlement = nil }
        let db = TrackerStatDatabase.shared
        for game in next.completed {
            let deck = summary(game.match,game.deck,session:next.session,sample:db.lastSample)
            pending[game.key] = LocalGame(game,deck:deck)
        }
        if activeKey != next.gameKey {
            activeKey = next.gameKey
            liveDeck = nil
            record = nil
            rates = [:]
            matchup = nil
            postKey = nil
        }
        if match.isArena, next.scene == "GAMEPLAY" {
            refreshArenaRecord()
            return
        }
        if match.constructed, next.scene == "GAMEPLAY", match.phase != .ended { seenLiveKey = next.gameKey }
        guard match.constructed, let me = match.me, next.scene == "GAMEPLAY",
              match.phase == .mulligan || match.phase == .battle, let deck = next.queuedDeck else { return }
        let summary = summary(match,deck,session:next.session,sample:db.lastSample)
        if liveDeck?.id != summary.id || liveDeck?.rankLabel != summary.rankLabel || liveDeck?.format != summary.format {
            liveDeck = summary
            let bucket = db.recognize(summary)
            record = db.modeRecord(deckID:summary.id,mode:summary.format,deckName:summary.deckName,rank:summary.rank) ?? bucket
            refreshOpening()
        }
        matchup = match.classes[3-me].flatMap { db.liveMatchup(deckID:summary.id,opponent:$0,mode:summary.format) }
    }

    static func gameRect() -> CGRect? {
        guard let game = NSWorkspace.shared.frontmostApplication,
              game.bundleURL?.lastPathComponent.lowercased() == "hearthstone.app",
              let primary = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]]
        else { return nil }
        return windows.compactMap { item -> CGRect? in
            guard item[kCGWindowOwnerPID as String] as? Int32 == game.processIdentifier,
                  let bounds = item[kCGWindowBounds as String] as? [String:CGFloat],
                  let x = bounds["X"], let y = bounds["Y"], let w = bounds["Width"], let h = bounds["Height"],
                  w > 600, h > 400 else { return nil }
            return CGRect(x:x,y:primary.frame.maxY-y-h,width:w,height:h)
        }.max { $0.width*$0.height < $1.width*$1.height }
    }

    func showDetail(slot:Int, mid:CGFloat, ref:RefCard?) {
        guard !minimized.contains(slot), !hidden.contains(slot), SettingsCenterBackend.shared.flag("overlayShowTooltipsOnHover"), let ref, mid > 0, let host = panels[slot], host.isVisible, !locked else {
            if detailSlot == slot { detail?.orderOut(nil); detailSlot = nil }
            return
        }
        let prefs = SettingsCenterBackend.shared
        var related = Self.related[ref.id] ?? TrackerArt.relatedTokens[ref.name] ?? TrackerArt.relatedTokens[ref.nameEN ?? ""] ?? []
        if prefs.flag("overlayRemoveDuplicatesInTooltip",false) {
            var seen = Set([ref.id])
            related.removeAll { !seen.insert($0).inserted }
        }
        let limit = Int(prefs.amount("cardTooltipNumberOfRelatedCards",100))
        let count = prefs.flag("overlayShowRelatedCards") ? related.count : 0
        let zoom = prefs.factor("cardTooltipScale")
        let fit = (lastArea?.width ?? 1512)*0.70 / (zoom*prefs.factor("globalWidgetScale"))
        let capacity = max(0,Int((fit-272)/164))
        let tokens = Array(related.prefix(max(0,min(count,limit,capacity))))
        let base = LiveCardPreview.size(related:tokens.count)
        let size = CGSize(width:base.width*zoom,height:base.height*zoom)
        let frame = host.frame
        let rowY = slot == 6 ? mid*host.trackerFrame.width/247 :
            (slot < 2 && state.match.compactTrackers ? mid*host.trackerFrame.width/247 : mid)
        let rect = CGRect(x:slot == 0 ? frame.minX-size.width-5 : frame.maxX+5,
                          y:frame.maxY-rowY-size.height/2,width:size.width,height:size.height).integral
        let window = detail ?? OverlayPanel(contentRect:rect,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        if detail == nil {
            window.ignoresMouseEvents = true
            window.isOpaque = false
            window.hidesOnDeactivate = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            window.contentView = LiveCardPreview(frame:CGRect(origin:.zero,size:size))
            detail = window
        }
        window.place("detail.\(slot)",base:rect,in:lastArea ?? rect,pass:true)
        (window.contentView as? LiveCardPreview)?.update(primary:ref.id,tokens:tokens,overflow:tokens.isEmpty ? count : 0)
        if !window.isVisible { window.orderFrontRegardless() }
        detailSlot = slot
    }

    func counterItems(_ player:Int) -> [TrackerCounterSeed] {
        let match = state.match
        let values = match.counters[player] ?? [:]
        var items = [TrackerCounterSeed]()
        if let n = values["CORPSES"], n > 0 {
            items.append(.init(id:"CORPSES",label:"残骸",value:String(n),cardID:nil,icon:"skull",
                               tooltip:"当前可用的残骸数量。消耗后会扣除，和本局累计消耗的残骸分开统计。"))
        }
        if let n = values["FATIGUE"], n > 0 {
            items.append(.init(id:"FATIGUE",label:"疲劳",value:String(n),cardID:nil,icon:"fatigue",
                               tooltip:"当前疲劳层数。牌库为空时继续抽牌会增加疲劳。"))
        }
        let played = (match.played[player] ?? []).compactMap { id in
            catalog[id] ?? (id.hasPrefix("CORE_") ? catalog[String(id.dropFirst(5))] : nil)
        }
        if let n = values["NUM_TIMES_EXCAVATED"] {
            if n > 0 { items.append(.excavation(n)) }
        } else {
            let digs = played.filter { ($0.mechanics ?? []).contains("EXCAVATE") ||
                ($0.text ?? "").lowercased().contains("<b>excavate</b>") || ($0.text ?? "").contains("<b>发掘</b>") }
            if !digs.isEmpty { items.append(.excavation(digs.count,inferred:true)) }
        }
        let spells = played.filter { $0.type.uppercased() == "SPELL" }
        if let schools = TrackerCounterSeed.spellSchools(in:spells) { items.append(schools) }
        // Objectives and delayed spells also emit QUEST_PROGRESS. It is a
        // progress bar, not proof of the card's mechanic. Keep copies independent.
        let active = match.entities.filter { _,e in
            e.owner == player && e.zone == "SECRET" && e.goal > 0 && !e.card.isEmpty && !e.concealed
        }
        for (id,e) in active.sorted(by:{$0.key<$1.key}) {
            let card = cardReference(e.card)
            let name = OfficialCardCatalog.shared.name(e.card) ?? card?.name ?? "卡牌进度"
            let progress = "\(e.progress)/\(e.goal)"
            items.append(.init(id:"progress-\(id)",label:name,value:progress,cardID:e.card,icon:nil,
                tooltip:"当前进度 " + progress + "。"+refPlainText(card?.text)))
        }
        // 克苏恩，帝国之眼 BE_013: the game exposes CTHUN_ABILITY1..4_USED tags on the
        // player entity. Show the progress as a circular numeric counter widget (like
        // the constructed-mode counters), 0..4.
        let cthun = TrackerCounterSeed.cthun(tags:values)
        if cthun.value != "0/4" || (player == match.me && selected?.cards["BE_013"] != nil)
            || (match.played[player] ?? []).contains("BE_013")
            || match.entities.values.contains(where:{ $0.owner == player && !$0.concealed && $0.card == "BE_013" }) {
            items.append(cthun)
        }
        // Argus portal settlement counter: every portal shuffled into the deck after game start +1;
        // the opening 第一道阿古斯传送门 is not counted (it starts at 0).
        let hasArgus = match.argusPortalShuffles[player, default: 0] > 0
            || match.entities.values.contains { $0.owner == player && (!$0.concealed || $0.knownReturn) && LiveMatch.isArgusSource($0.card) }
            || (player == match.me && selected?.cards.keys.contains(where:LiveMatch.isArgusSource) == true)
        if hasArgus {
            let count = match.argusPortalShuffles[player] ?? 0
            items.append(.init(id:"argus-portal",label:"阿古斯传送门",value:"\(count)",cardID:"TIME_020t2",icon:nil,
                               tooltip:"本局已洗入 \(count) 道传送门。开局自带的第一道不计入。"))
        }
        let prefs = SettingsCenterBackend.shared
        let local = player == match.me
        let prefix = local ? "player" : "opponent"
        func count(_ name:String,_ label:String,_ value:Int,_ icon:String,_ detail:String? = nil) {
            let key = prefix+name+"Counter"
            guard value > 0, prefs.flag(key,false) else { return }
            items.append(.init(id:key,label:label,value:String(value),cardID:nil,icon:"sf."+icon,tooltip:detail))
        }
        count("CardsDrawnThisTurn","本回合抽牌",values["NUM_CARDS_DRAWN_THIS_TURN"] ?? 0,"rectangle.stack")
        count("Spell","已使用法术",values["NUM_SPELLS_PLAYED_THIS_GAME"] ?? spells.count,"wand.and.stars")
        count("HolySpells","已使用神圣法术",spells.filter { $0.spellSchool?.uppercased() == "HOLY" }.count,"sun.max.fill")
        func isDragon(_ card:RefCard) -> Bool { card.races?.contains { ["DRAGON","ALL"].contains($0.uppercased()) } == true }
        count("DragonsPlayed","已使用龙牌",played.filter(isDragon).count,"flame.fill")
        if local {
            count("CardsPlayedThisTurn","本回合出牌",values["NUM_CARDS_PLAYED_THIS_TURN"] ?? 0,"hand.point.up")
            count("DeadMinionsThisTurn","本回合己方死亡随从",values["NUM_FRIENDLY_MINIONS_THAT_DIED_THIS_TURN"] ?? 0,"xmark.circle")
            count("HeroPowerUsed","英雄技能次数",values["NUM_TIMES_HERO_POWER_USED_THIS_GAME"] ?? 0,"bolt.fill")
            count("DragonsInHand","手牌中的龙",match.cards(player,"HAND").compactMap { catalog[$0.card] }.filter(isDragon).count,"flame")
            count("SecretsPlayed","已使用奥秘",spells.filter { $0.mechanics?.contains("SECRET") == true }.count,"questionmark.circle")
            count("ComboCardsPlayed","已使用连击牌",played.filter { $0.mechanics?.contains("COMBO") == true }.count,"link")
            let races = Set(played.filter { $0.type.uppercased() == "MINION" }.flatMap { $0.races ?? [] })
            let types = races.sorted().map { TrackerCounterSeed.raceLabels[$0] ?? $0 }
            count("Menagerie","已使用随从类型",types.count,"square.grid.2x2","本局已打出的随从类型有"+types.joined(separator:"、")+"。每种只计一次。")
        }
        items += match.tracked.items(for:player,match:match,catalog:catalog) { prefs.flag($0,false) }
        let suffix = ["schools":"MulticasterCounter","CORPSES":"CorpsesCounter","FATIGUE":"FatigueCounter","NUM_TIMES_EXCAVATED":"ExcavateCounter","dig":"ExcavateCounter","cthun":"CthunCounter"]
        return items.filter { item in
            guard let key = suffix[item.id] else { return true }
            return SettingsCenterBackend.shared.flag((player == match.me ? "player" : "opponent")+key)
        }
    }

    func resources(_ slot:Int) -> (health:Int?,mana:Int?,horizontal:Bool)? {
        guard slot == 32 || slot == 33, let me = state.match.me else { return nil }
        let own = slot == 32, prefs = SettingsCenterBackend.shared
        guard prefs.flag(own ? "showPlayerMaxResourcesWidget" : "showOpponentMaxResourcesWidget",false) else { return nil }
        let values = state.match.resourceCaps(own ? me : 3-me,always:prefs.flag(own ? "playerMaxResourcesWidgetAlwaysOn" : "opponentMaxResourcesWidgetAlwaysOn",false))
        guard values.health != nil || values.mana != nil else { return nil }
        let key = (own ? "decktracker-your-deck" : "decktracker-opponent-deck")+"::maxResourcesWidgetShowHorizontally"
        return (values.health,values.mana,prefs.flag(key,false))
    }
    /// True when a Start-of-Game card belongs in MY Counters column. A card the opponent hid
    /// in my deck (莱恩国王) has CONTROLLER=me but is NOT in my starting deck -> false.
    static func playerCounterAllowsStartOfGame(_ id:String, mechanics:[String], deckCards:Set<String>) -> Bool {
        guard mechanics.contains("START_OF_GAME") || mechanics.contains("START_OF_GAME_KEYWORD") else { return true }
        return deckCards.contains(id)
    }

    private(set) var effects = TrackerGlobalEffectsSeed(player:[],opponent:[])
    let counterFold = CounterFoldState()
    func toggleCounters() {
        let folded = !counterFold.folded
        CounterHover.shared.hide()
        counterFold.folded = folded
        guard let panel = panels[30], panel.isVisible, let area = lastArea else { return }
        let layout = CounterPanelLayout(expanded:SettingsCenterBackend.shared.flag("countersUseExpandedView",false))
        let frame = panel.frame
        let aspect = layout.height(rows:groupedCounters.rowCount,folded:folded)/layout.width
        let height = min(ceil(frame.width * aspect) + 4,max(80,frame.maxY-area.minY))
        let target = CGRect(x:frame.minX,y:frame.maxY-height,width:frame.width,height:height)
        if frame != target { panel.setFrame(target,display:false,animate:false) }
    }
    var secretsFolded = false
    @Published private(set) var groupedCounters = TrackerCountersSeed(player:[],opponent:[])

    private func refreshCounterPanel() {
        let match = state.match
        let me = match.me ?? 1
        func column(_ seat:Int, effects:[TrackerGlobalEffectCardSeed]) -> [TrackerCounterSeed] {
            guard match.constructed || match.isArena else { return [] }
            var result = counterItems(seat)
            guard match.phase == .battle else { return result }
            result.appendEffects(effects)
            return result
        }
        let next = TrackerCountersSeed(player:column(me,effects:effects.player),opponent:column(3-me,effects:effects.opponent))
        if groupedCounters != next { groupedCounters = next }
    }

    private func refreshWidgets() {
        let m = state.match
        guard state.scene == "GAMEPLAY", state.trackerReady, m.phase == .battle || m.phase == .mulligan else {
            effects = .init(player:[],opponent:[])
            if !groupedCounters.player.isEmpty || !groupedCounters.opponent.isEmpty {
                groupedCounters = .init(player:[],opponent:[])
            }
            return
        }
        defer { refreshCounterPanel() }
        guard let me = m.me, m.constructed || m.isArena, m.phase == .battle else {
            effects = .init(player:[],opponent:[])
            return
        }
        // Keyed by card id (not the localized name) so the subtitle survives zhCN naming.
        let effectSubtitles: [String: String] = [
            "REV_018": "套牌与生命值40",
            "EX1_323": "地狱火英雄技能",
            "EDR_000": "双方法力值上限+5",
            "DEEP_020": "战吼触发两次",
            "TTN_850": "无尽疫病",
            "JAIL_430": "初始生命40 · 套牌20+20",
        ]
        let fallbackNames: [String: String] = ["EX1_323": "加拉克苏斯大王"]
        func globalName(_ id: String) -> String { OfficialCardCatalog.shared.name(id) ?? catalog[id]?.name ?? fallbackNames[id] ?? id }
        func globalText(_ c: RefCard?) -> String { refPlainText(c?.text).lowercased() }
        func isGlobalEffect(_ id: String, _ c: RefCard?) -> Bool {
            if id == "BE_013" { return false }  // shown as the circular numeric C'Thun counter instead
            if effectSubtitles[id] != nil { return true }
            if let mech = c?.mechanics, mech.contains("START_OF_GAME") || mech.contains("START_OF_GAME_KEYWORD") { return true }
            let text = globalText(c)
            return text.contains("rest of the game") || text.contains("start of game")
                || text.contains("starting health are 40") || text.contains("plagues they draw this game are unending")
                || (text.contains("battlecries") && text.contains("trigger twice"))
                || text.contains("在本局对战中") || text.contains("对战开始时")
                || text.contains("初始生命值为40")
        }
        func global(_ who:Int) -> [TrackerGlobalEffectCardSeed] {
            var ids = m.played[who] ?? []
            // Start-of-Game counters never appear in "played" until drawn/cast. Take
            // them from our queued deck, and — crucially for the opponent — from any
            // revealed entity carrying START_OF_GAME (Power.log SHOW_ENTITY).
            if who == me, let deck = selected { ids += deck.cards.keys.sorted() }
            for e in m.entities.values where e.owner == who && e.isCard && !e.card.isEmpty {
                if let mech = catalog[e.card]?.mechanics,
                   mech.contains("START_OF_GAME") || mech.contains("START_OF_GAME_KEYWORD") {
                    ids.append(e.card)
                }
            }
            var seen = Set<String>()
            var out = [TrackerGlobalEffectCardSeed]()
            let myStartDeck = Set(selected?.cards.keys.map { $0 } ?? [])
            for id in ids where seen.insert(id).inserted {
                let name = globalName(id)
                let c = cardReference(id)
                guard isGlobalEffect(id, c) else { continue }
                // 莱恩国王: the opponent hides it in my deck at Start of Game. It shows up in
                // m.played[me]/entities with CONTROLLER=me, but it is not in my starting deck,
                // so it must be attributed to the opponent's Counters column, not Player's.
                // (Own Start-of-Game cards like 布洛克斯加 TIME_020 ARE in deck.cards and stay.)
                let startMechs = c?.mechanics ?? []
                if who == me, !Self.playerCounterAllowsStartOfGame(id, mechanics: startMechs, deckCards: myStartDeck) { continue }
                out.append(TrackerGlobalEffectCardSeed(id: id, label: name, effect: effectSubtitles[id], cardID: id,
                                                       tooltip: refPlainText(c?.text).isEmpty ? effectSubtitles[id] : refPlainText(c?.text)))
            }
            return out.sorted { ($0.label, $0.cardID) < ($1.label, $1.cardID) }
        }
        effects = .init(player:SettingsCenterBackend.shared.flag("overlayShowGlobalEffects") ? global(me) : [],opponent:SettingsCenterBackend.shared.flag("opponentOverlayShowGlobalEffects") ? global(3-me) : [])
    }

    func movePanel(slot:Int,end:Bool) {
        panels[slot]?.dragDirectly(end:end)
    }

    // Hero powers move with the board, whose scale follows the content height.
    static func arenaAttackFrame(in area:CGRect, title:CGFloat, opponent:Bool) -> CGRect {
        let field = max(1,area.height-title)
        let width = min(62,max(36,field*0.055))
        let x = area.midX + min(area.width * 0.19,field * 0.212)
        let y = area.maxY-title-field*(opponent ? 0.083 : 0.65)
        return CGRect(x:x-width/2,y:y-width*0.30,width:width,height:width*0.60)
    }

    // Keep existing percentage offsets and their original reference dimensions.
    // Both drag axes must scale with board height, even on ultrawide displays.
    static func attackSpace(reference:CGSize, field:CGFloat) -> CGSize {
        CGSize(width:reference.width*field,height:reference.height*field)
    }
    private func arenaAttackSpace(area:CGRect) -> CGSize {
        let field = max(1,area.height-gameTitleHeight)
        let reference = OverlayPosition.shared.arenaAttackReference(window:area.size,field:field)
        return Self.attackSpace(reference:reference,field:field)
    }

    // Saved geometry lives in OverlayPosition. Windows and their hosting
    // trees live for one match, including panels hidden on another Space.
    private func retirePreviousColumns(for snapshot:LiveSnapshot) {
        let m = snapshot.match
        let scope:TrackerScope? = !ownsTrackers || snapshot.phase.isEmpty ? nil : snapshot.scene == "TOURNAMENT" ?
            .lobby(snapshot.session) : .match(snapshot.session,m.serial,m.startStamp,m.type)
        let overview = scope != nil && snapshot.scene == "GAMEPLAY" && m.isArena && m.phase == .mulligan
        let changedGame = scope != columnScope
        guard changedGame || showingArenaOverview != overview else { return }
        columnScope = scope
        showingArenaOverview = overview
        func discard(_ window:OverlayPanel) {
            window.orderOut(nil)
            window.contentView = nil
            window.isReleasedWhenClosed = false
            window.close()
        }
        if changedGame {
            let hover = CounterHover.shared
            if let counters = panels[30], hover.host === counters {
                hover.hide()
                hover.host = nil
                hover.regions = []
            }
            playerListHeight = 0
            secretsFolded = false
        }
        // Arena changes only the overview column on the way into battle.
        for slot in changedGame ? Array(panels.keys) : [1] {
            endResize(slot:slot)
            fitProbes[slot] = nil
            if let window = panels.removeValue(forKey:slot) { discard(window) }
        }
        if let detail { discard(detail); self.detail = nil }
        detailSlot = nil
        opponentListHeight = 0
        compactOpponentLimit = nil
        phaseFitPending = true
    }

    // Return the number of windows brought on-screen so repeated layout passes
    // can be checked for an otherwise invisible orderOut/orderFront cycle.
    @discardableResult
    func present(_ area: CGRect?, library: ReferenceLibraryBackend) -> Int {
        retirePreviousColumns(for:state)
        guard columnScope != nil else { return 0 }
        var shown = 0
        let prefs = SettingsCenterBackend.shared
        let modes = ["GT_RANKED":"Ranked","GT_CASUAL":"Casual","GT_FRIENDLY":"Friendly","GT_VS_AI":"Practice","GT_PRACTICE":"Practice","GT_TAVERNBRAWL":"TavernBrawl"]
        let suffix = state.match.isArena ? "Arena" : modes[state.match.type] ?? ""
        let allowed = state.scene != "GAMEPLAY" || prefs.flag("decktrackerShow"+suffix)
        if !allowed || !prefs.flag("overlayShowTooltipsOnHover") || area == nil || locked || (detailSlot == 6 && state.match.secretIDs().isEmpty) || detailSlot.map({hidden.contains($0)}) == true { detail?.orderOut(nil) }
        if let area {
            lastArea = area
            let title = GameWindowLayout.titleHeight(for:area)
            if gameTitleHeight != title { gameTitleHeight = title }
            let phaseKey = "\(state.scene)|\(state.match.phase.rawValue)"
            if phaseKey != lastFitPhaseKey { detail?.orderOut(nil); detailSlot = nil; lastFitPhaseKey = phaseKey; phaseFitPending = true }
            if state.scene == "TOURNAMENT" {
                let code = selected?.code ?? ""
                if code != lastLobbyDeckCode {
                    lastLobbyDeckCode = code
                    lobbyManualHeight = false
                }
            } else if lastLobbyDeckCode != nil {
                lastLobbyDeckCode = nil
                lobbyManualHeight = false
            }
        }
        let opening = state.scene == "GAMEPLAY" && state.match.constructed && state.match.phase == .mulligan
        let playing = state.scene == "GAMEPLAY" && (state.match.constructed || state.match.isArena) && state.match.phase == .battle
        let compactTrackers = state.scene == "GAMEPLAY" && state.match.compactTrackers
        if !compactTrackers && !state.match.isArena { playerListHeight = 0 }
        if opening || !compactTrackers { compactOpponentLimit = nil; opponentListHeight = 0 }
        let arenaOpening = state.scene == "GAMEPLAY" && state.match.isArena && state.match.phase == .mulligan
        let arenaHUD = arenaOpening || (playing && state.match.isArena)
        let expanded = prefs.flag("countersUseExpandedView",false)
        let counterLayout = CounterPanelLayout(expanded:expanded)
        let counterAspect = counterLayout.height(rows:groupedCounters.rowCount,folded:counterFold.folded)/counterLayout.width
        var extras: Set<Int>
        var current: Set<Int>
        // Decide on the timer and counter slots before retiring any old windows.
        // Arena uses the same two panels through the deal, redraw and battle.
        if compactTrackers || arenaOpening {
            // Keep the same independently movable attack discs through both
            // phases. Card-level counters and effects stay in the shared panel.
            extras = opening ? [8,9,30] : [9,30]
            current = [0,1,3,4,5]
            if playing { current.insert(6) }
        } else {
            extras = []
            current = Set(0...6)
        }
        current.formUnion(extras)
        // BEGIN_MULLIGAN is logged before the versus animation finishes.
        // Keep the card labels off the hero portraits during the opening deal.
        if arenaOpening && Date().timeIntervalSince(state.match.started) < 6 {
            current.remove(3)
        }
        if playing {
            for slot in [32,33] where resources(slot) != nil { current.insert(slot) }
        }
        for (key,panel) in panels where !current.contains(key) && panel.isVisible { panel.orderOut(nil) }
        let secretContext = playing && prefs.flag("secretsHelper") ? SecretContext(match:state.match,catalog:catalog) : nil
        if secretContext == nil { secretsFolded = false }
        var lobbyFitChanged = false
        let trackerInset = area.map { GameWindowLayout.trackerInset(for:$0) } ?? 0
        for slot in current.sorted() {
            let battle = state.match.phase == .battle && state.scene == "GAMEPLAY"
            let mulligan = state.match.phase == .mulligan && state.scene == "GAMEPLAY"
            let attackDisc = slot == 4 || slot == 5
            let gates = [0:state.scene == "TOURNAMENT" ? "constructedShowOocTracker" : "",
                         1:battle || opening ? "opponentTracker" : "arenaShowMulliganDeckOverview",
                         8:"decktrackerShowMulliganDeckOverview",
                         2:"showTurnTimer",9:"showTurnTimer",4:"opponentAttackCounter",5:"playerAttackCounter",6:"secretsHelper"]
            guard !(state.scene == "GAMEPLAY" && state.match.phase == .ended && prefs.flag("decktrackerCloseOnGameEnd")),
                  allowed, prefs.flag(gates[slot] ?? ""),
                  slot != 6 || secretContext != nil, let area, !hidden.contains(slot),
                  slot == 0 || battle || extras.contains(slot) || (slot == 1 && mulligan) || (mulligan && attackDisc && (opening || state.match.isArena))
                    || (slot == 3 && mulligan && (!state.match.isArena || prefs.flag("arenaShowMulliganCardImpact"))) else {
                if let panel = panels[slot], panel.isVisible { panel.orderOut(nil) }
                continue
            }
            let w = playing ? min(247,max(158,area.width*0.124)) : min(250,max(175,area.width*0.18))
            let defaultH = min(790,area.height*0.79)
            let h = resolvedTrackerHeight(slot: slot, area: area)
            // Top stays put when the bottom grip resizes the column.
            var rect = CGRect(x:slot == 0 ? area.maxX-w-8 : area.minX+8, y:area.midY+defaultH/2-h, width:w,height:h)
            if playing && slot < 2 {
                rect.origin.x = slot == 0 ? area.maxX-w : area.minX
                rect.origin.y = area.maxY-trackerInset-area.height*(slot == 0 ? 0.04 : 0.067)-h
            }
            if slot == 1 && !battle {
                rect.size.width = state.match.isArena ? min(272,area.width*0.206) : min(330,area.width*0.28)
                if state.match.isArena { rect.origin.y = area.maxY-trackerInset-10-h }
            }
            let guide = (slot == 0 && state.scene == "TOURNAMENT") || (slot == 8 && opening)
            let compactColumn = (compactTrackers && slot < 2) || (arenaHUD && slot == 0)
            let columnWidth = arenaHUD ? min(area.width*0.119,(area.height-trackerInset)*0.23) : area.width*0.095
            if guide {
                rect = OpeningLayout.frame(in:area,lobby:slot == 0,count:selected?.cards.count ?? 0,title:trackerInset)
            } else if compactColumn {
                let title = trackerInset
                let width = columnWidth
                // Start with room for layout. The measured column includes all zones,
                // including new Other rows, generated cards and collapsed sections.
                let height = slot == 0 ? (area.height-title)*0.98 : width*0.27
                let top = area.maxY-title-(area.height-title)*(slot == 0 ? 0.01 : 0.053)
                let x = slot == 0 ? (arenaHUD ? area.maxX-width-area.width*0.014 : area.minX+0.894*area.width) : area.minX
                rect = CGRect(x:x,y:top-height,width:width,height:height)
            }
            if slot == 2 {
                let width = min(area.width-2*w-24, battle ? 300 : 450)
                let height: CGFloat = battle ? 105 : 209
                // Default battle layout from the user's Turn-5 screenshot: the timer panel sits
                // lower-left over the hero-power area (centre ≈ 1108,793pt on the 1512×982 screen):
                // 0.7335·width and 0.0914·height instead of the old 0.818 / 0.183 anchors.
                let x = battle ? area.minX + area.width * 0.7335 - width / 2 : area.midX - width / 2
                let y = battle ? area.minY + area.height * 0.0914 : area.maxY - height - 32
                rect = CGRect(x:x,y:y,width:width,height:height)
                if playing {
                    let width = min(235,max(138,area.width*0.098))
                    rect = CGRect(x:area.maxX-w-width-5,y:area.midY-width*0.47,width:width,height:width*0.47)
                }
            }
            if slot == 3 {
                let viewport = BattleMarkerViewport.make(area:area,title:gameTitleHeight,match:state.match)
                if markerViewport != viewport { markerViewport = viewport }
                rect = area
                if let crop = viewport?.crop {
                    guard !crop.isEmpty else {
                        if let panel = panels[slot], panel.isVisible { panel.orderOut(nil) }
                        continue
                    }
                    rect = CGRect(x:area.minX+crop.minX,y:area.maxY-crop.maxY,width:crop.width,height:crop.height)
                }
            }
            if attackDisc && arenaHUD {
                rect = Self.arenaAttackFrame(in:area,title:gameTitleHeight,opponent:slot == 4)
            } else if attackDisc {
                let field = area.height - gameTitleHeight
                let width = min(58,max(34,field * 0.05))
                let height = width * 70/58
                let x = area.midX + min(field * 0.466,area.width * 0.36)
                let y = area.minY + field * (slot == 4 ? 0.588 : 0.412)
                rect = CGRect(x:x-width/2,y:y-height/2,width:width,height:height)
            }
            if slot == 6, let secretContext {
                let count = SecretHelperEngine.entries(for:secretContext).count
                let width = columnWidth*prefs.amount("opponentOverlayWidthInPx",247)/247
                let height = SecretHelperOverlay.height(count:count,folded:secretsFolded)*width/247
                let left = panels[1].flatMap { $0.isVisible && !minimized.contains(1) ? $0.trackerFrame.maxX : nil } ?? (area.minX+width)
                let top = area.maxY-trackerInset-(area.height-trackerInset)*0.053
                rect = CGRect(x:left+12,y:top-height,width:width,height:height)
            }
            if let caps = resources(slot) {
                let width:CGFloat = caps.horizontal ? 108 : 54
                let height:CGFloat = caps.horizontal ? 28 : 56
                rect = CGRect(x:area.midX+area.height*0.31,y:area.midY+(slot == 32 ? -1 : 1)*area.height*0.335-height/2,width:width,height:height)
            }
            let window: OverlayPanel
            if extras.contains(slot) && !guide {
                let title = trackerInset
                let counterWidth = min(area.width*0.119,(area.height-trackerInset)*0.23)*(expanded ? 0.94 : 0.68)
                let width = slot == 9 ? (arenaHUD ? columnWidth*0.765 : area.width*0.073) : counterWidth
                let height = width * (slot == 9 ? (arenaHUD ? 0.545 : 0.64) : counterAspect)
                let left = arenaHUD ? (slot == 9 ? area.maxX-columnWidth-width-32 : area.minX+area.width*0.665) : area.minX + (slot == 9 ? 0.853 : 0.642)*area.width
                let top = area.maxY - title - (slot == 9 ? (arenaHUD ? 0.528 : 0.51) : 0.10)*(area.height-title)
                rect = CGRect(x:left,y:top-height,width:width,height:height)
            }
            if let existing = panels[slot] { window = existing }
            else {
                window = OverlayPanel(contentRect: rect, styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
                window.isRestorable = false
                window.isOpaque = false
                window.animationBehavior = .none
                window.backgroundColor = .clear
                window.level = slot == 3 ? .init(rawValue:NSWindow.Level.floating.rawValue-1) : .floating
                window.hasShadow = false
                window.hidesOnDeactivate = false
                window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
                panels[slot] = window
            }
            if !(window.contentView is TrackerWindowContainer) {
                let view = OverlayHost(rootView: LiveWidget(model:self, slot:slot).environmentObject(library).preferredColorScheme(.dark))
                view.sizingOptions = []
                // Use an AppKit container so the bottom resize grip is a real sibling NSView
                // above the hosting view. A SwiftUI .overlay gesture lost to the column's
                // parent simultaneous DragGesture (and a clear SwiftUI Color was not hit).
                let container = TrackerWindowContainer(frame: NSRect(origin: .zero, size: rect.size))
                container.autoresizingMask = [.width, .height]
                view.frame = container.bounds
                view.autoresizingMask = [.width, .height]
                container.addSubview(view)
                if slot == 1 {
                    // Right-side tracker (slot0) must not be resizable by dragging its
                    // bottom edge. Only the opponent column keeps the resize grip.
                    let grip = TrackerResizeGripView(frame: NSRect(x: 0, y: 0, width: container.bounds.width, height: 11))
                    grip.autoresizingMask = [.width]
                    grip.onDown = { [weak self] in self?.beginResize(slot: slot) }
                    grip.onDrag = { [weak self, weak library] in
                        guard let self, let library else { return }
                        self.updateResize(slot: slot, library: library)
                    }
                    grip.onUp = { [weak self] in self?.endResize(slot: slot) }
                    container.addSubview(grip)
                    container.grip = grip
                }
                window.contentView = container
                if slot < 2 {
                    // sizingOptions=[] reports fittingSize 0, so briefly enable intrinsic sizing
                    // to read the ideal content height, then restore. Used for the deck-select
                    // auto-fit and the one-time phase-entry fit (batte/ended).
                    fitProbes[slot] = { [weak view] in
                        guard let view else { return 0 }
                        view.sizingOptions = [.intrinsicContentSize]
                        view.layoutSubtreeIfNeeded()
                        let fit = view.fittingSize.height
                        view.sizingOptions = []
                        view.layoutSubtreeIfNeeded()
                        return fit
                    }
                }
            }
            let mode = state.scene == "TOURNAMENT" ? "select" :
                (state.match.isArena ? "arena." : "constructed.") + state.match.phase.rawValue
            // Retain existing opening offsets. The opponent was formerly slot 8 and
            // the separate mulligan guide was slot 1. Only the guide leaves on turn 1.
            let key: String
            if arenaHUD && (compactColumn || slot == 9 || slot == 30) {
                // Old Arena offsets refer to much wider windows. Keep the two
                // modes independent and leave mulligan placement unchanged.
                key = "arena.battle.compact." + String(slot)
            } else if compactColumn { key = slot == 0 ? "constructed.mulligan.0" : "constructed.mulligan.8" }
            else if slot == 8 && opening { key = "constructed.mulligan.1" }
            else if attackDisc { key = (state.match.isArena ? "arena.attack." : "constructed.attack.") + (slot == 4 ? "opponent" : "player") }
            else if compactTrackers && (slot == 9 || slot == 30) { key = "constructed.mulligan." + String(slot) }
            else { key = slot == 3 ? "" : mode + "." + String(slot) }
            var scale:CGFloat = 1
            var opacity:CGFloat = 1
            if guide {
                scale = prefs.factor(state.scene == "TOURNAMENT" ? "constructedOocTrackerScale" : "decktrackerMulliganScale")
            } else if slot == 0 || slot == 1 {
                scale = prefs.factor(slot == 0 ? "decktrackerScale" : "opponentOverlayScale")
                rect.size.width *= prefs.amount(slot == 0 ? "overlayWidthInPx" : "opponentOverlayWidthInPx",247)/247
                opacity = prefs.factor(slot == 0 ? "overlayOpacityInPercent" : "opponentOverlayOpacityInPercent")
                if compactColumn && slot == 1 {
                    // A mostly empty opponent window would intercept clicks over the board.
                    let header = rect.width*0.27
                    let content = opponentListHeight*rect.width/247 + 12
                    let height = opening ? header : compactOpponentLimit ?? min(h,max(header,content))
                    rect.origin.y = rect.maxY - height
                    rect.size.height = height
                }
            } else if slot == 2 || slot == 9 {
                scale = prefs.factor("turnTimerWidgetScale")
                if slot == 2 || compactTrackers { rect.size.width *= prefs.amount("turnTimerWidgetWidth",300)/300 }
                opacity = prefs.factor("turnTimerWidgetOpacity")
            } else if slot == 4 || slot == 5 { scale = prefs.factor(slot == 4 ? "countersScaleOpponentOther" : "countersScaleOther")
            } else if slot == 6 {
                scale = prefs.factor("opponentOverlayScale") * prefs.factor("secretsHelperScale")
                opacity = prefs.factor("opponentOverlayOpacityInPercent")
                rect.origin.x += rect.width*(scale*(arenaHUD ? 1 : prefs.factor("globalWidgetScale"))-1)/2
            }
            else if slot == 32 || slot == 33 {
                scale = max(0.1,min(4,prefs.amount(slot == 32 ? "maxResourcesWidgetScale" : "opponentMaxResourcesWidgetScale",60)/100))
            }
            else if slot == 30 { scale = prefs.factor("groupedCountersScale") }
            // Respect explicit drag positions, even inside the deck's horizontal lane.
            let minimizedColumn = slot < 2 && minimized.contains(slot) && (compactColumn || playing)
            if minimizedColumn {
                let edge = min(54,max(34,rect.width * 0.30))
                rect = CGRect(x:rect.minX,y:rect.maxY-edge,width:edge,height:edge)
            }
            // Attack discs follow the board and their own saved offsets only.
            let avoidDeck = (compactTrackers || arenaHUD) && [9,30].contains(slot)
                && panels[0]?.isVisible == true && OverlayPosition.shared.snapshot[key] == nil
            // Reserve the deck's horizontal lane as its content grows or collapses.
            let reserved = panels[0].map { CGRect(x:$0.frame.minX,y:area.minY,width:$0.frame.width,height:area.height) }
            let topAnchored = guide || compactColumn || slot == 30 || slot == 6
            let aspect = slot == 30 ? counterAspect
                : compactColumn && !minimizedColumn && slot == 0 ? playerListHeight/247 : 0
            window.place(key,base:rect.zoomed(scale,in:area,alignTop:topAnchored),in:area,pass:locked || slot == 3,
                         freeMove:attackDisc, alignTop:topAnchored, avoiding:avoidDeck ? reserved : nil,
                         contentAspect:aspect,
                         cardOverflow:(compactColumn && !minimizedColumn) || slot == 6, fixedSize:attackDisc || guide, opacity:opacity,
                         offsetSpace:attackDisc && arenaHUD ? arenaAttackSpace(area:area) : nil)
            if slot == 30 {
                let hover = CounterHover.shared
                hover.host = window
                hover.area = area
                hover.theme = arenaHUD ? .arena : .constructed
            }
            if !window.isVisible {
                if slot < 2 || slot == 8 {
                    window.contentView?.layoutSubtreeIfNeeded()
                    window.displayIfNeeded()
                }
                window.orderFrontRegardless()
                shown += 1
            }
            if slot == 1, let box = window.contentView as? TrackerWindowContainer { box.grip?.isHidden = opening || minimizedColumn }
            if guide || compactColumn || minimizedColumn { continue }
            // Auto-fit: deck-select tracks content continuously (unless manually dragged);
            // other phases fit once when entering the phase, then keep that length fixed.
            // During the mulligan phase fittingSize is unreliable for both views
            // (GeometryReader/ScrollView return a tiny ideal height → 120 clamp).
            // Give both sides the full game height so the whole mulligan deck list /
            // live column is visible by default.
            if slot < 2, state.scene == "GAMEPLAY", state.match.phase == .mulligan {
                // Fit the arena overview to the active run, including its header.
                let n = state.match.isArena ? arenaRun?.counts.count ?? 0 : selected?.cards.count ?? 0
                let leftContentH:CGFloat = n > 0 ? CGFloat(n)*22 + 51 : area.height - 12
                let target = slot == 1 ? max(120, min(area.height - 12, leftContentH)) : max(120, area.height - 12)
                if abs((heights[slot] ?? -1) - target) > 0.5 {
                    heights[slot] = target
                    lobbyFitChanged = true
                }
            } else if slot < 2, let probe = fitProbes[slot] {
                let lobbyShould = state.scene == "TOURNAMENT" && slot == 0 && !lobbyManualHeight
                if phaseFitPending || lobbyShould {
                    let fit = probe()
                    if fit.isFinite, fit > 1 {
                        let maxH = max(120, area.height - 12)
                        let target = min(max(fit, 120), maxH)
                        if abs((heights[slot] ?? -1) - target) > 0.5 {
                            heights[slot] = target
                            lobbyFitChanged = true
                        }
                    }
                }
            }
        }
        phaseFitPending = false
        if lobbyFitChanged, let area { shown += present(area, library: library) }
        return shown
    }

    #if DEBUG
    // Replay a parsed log snapshot without writing history or starting game polling.
    func replayOverlay(_ snapshot:LiveSnapshot, library:ReferenceLibraryBackend) {
        catalog = Dictionary((library.cards + (library.data?.tokens ?? [])).map { ($0.id,$0) }, uniquingKeysWith:{ a,_ in a })
        state = snapshot
        refreshWidgets()
    }

    func configureExample(_ lib:ReferenceLibraryBackend) {
        state.scene = "TOURNAMENT"
        let cards = Array((lib.data?.cards ?? []).filter { $0.isStandard }.prefix(20))
        catalog = Dictionary(uniqueKeysWithValues:cards.map { ($0.id,$0) })
        let deck = LiveDeck(name:"自定义 潜行者",code:"example",cards:catalog.mapValues { _ in 1 },format:"Standard")
        state.decks.selected = deck
        state.decks.queues = [("11:30:00",deck)]
        state.match.startStamp = "11:31:00"
        ladder = LadderReading(format:"Standard",rank:"Diamond 5",stars:1)
        for (i,c) in cards.enumerated() {
            rates[c.id] = .init(games:10,kept:99-Double(i)*5,impact:3-Double(i)*0.32)
            if [0,3,17].contains(i) { state.match.opening[i] = c.id }
        }
        previewTotals = TrackerStatTotals(wins:7,losses:3)
        openingGames = 10
    }
    #endif
    func checkWindows(_ library: ReferenceLibraryBackend) -> Bool {
        let bounds = CGRect(x:-12000,y:-12000,width:1152,height:720)
        defer { present(nil,library:library) }
        state.scene = "TOURNAMENT"
        present(bounds,library:library)
        guard panels.values.filter(\.isVisible).count == 1 else { print("Overlay check failed at", #line); return false }
        guard let container = panels[0]?.contentView as? TrackerWindowContainer,
              container.grip == nil else { print("Overlay check failed at", #line); return false }
        // Right-side tracker is not resizable: no grip, and setTrackerHeight is a no-op.
        let normalH = panels[0]?.frame.height ?? 0
        setTrackerHeight(slot: 0, to: normalH + 60, library: library)
        guard abs((panels[0]?.frame.height ?? 0) - normalH) < 1.5 else { print("Overlay check failed at", #line); return false }
        heights[0] = nil
        present(bounds,library:library)
        state.scene = "GAMEPLAY"
        state.match.type = "GT_RANKED"
        state.match.me = 1
        state.match.entities[25] = LiveEntity(owner:2, position:1, entered:1, zone:"HAND")
        state.match.phase = .mulligan
        present(bounds,library:library)
        // The per-card overlay (slot3) replaces the redundant Starting Hand list panel (slot2).
        guard panels.values.filter(\.isVisible).count == 8, panels[3]?.isVisible == true,
              panels[2]?.isVisible != true, panels[8]?.isVisible == true,
              let right = panels[0], let left = panels[1] else { print("Overlay check failed at", #line); return false }
        guard let timer = panels[9], var counters = panels[30] else { print("Overlay check failed at", #line); return false }
        let ownFrame = right.frame, opponentFrame = left.frame
        let timerFrame = timer.frame, countersFrame = counters.frame
        guard let upper = panels[4], let lower = panels[5], upper.frame.minY > lower.frame.maxY else { print("Overlay check failed at", #line); return false }
        guard upper.frame.size == lower.frame.size else { return false }
        for column in [right,left] {
            guard column.gutter >= column.trackerFrame.width * 0.05,
                  TrackerGutter.columnWidth(column.frame.width) == column.trackerFrame.width else { return false }
        }
        print("PASS tracker zoom gutters and equal attack disc dimensions")
        let attackFrames = [upper.frame,lower.frame]
        guard upper.freeDragEnabled, lower.freeDragEnabled else { return false }
        state.match.phase = .battle
        present(bounds,library:library)
        guard Set(panels.filter { $0.value.isVisible }.keys) == [0,1,3,4,5,9,30],
              upper === panels[4], lower === panels[5], attackFrames == [upper.frame,lower.frame],
              panels[9] === timer, panels[30] === counters,
              timer.frame == timerFrame, counters.frame == countersFrame, panels[3]?.ignoresMouseEvents == true,
              panels[0]?.ignoresMouseEvents == false else { print("Overlay check failed at", #line); return false }
        guard panels[0] === right, panels[1] === left, panels[8]?.isVisible == false,
              right.frame.width == ownFrame.width, right.frame.maxY == ownFrame.maxY, left.frame.width == opponentFrame.width,
              left.frame.maxY == opponentFrame.maxY, left.frame.minX == opponentFrame.minX,
              [timer,counters].allSatisfy({ !$0.frame.intersects(right.frame) }),
              (left.contentView as? TrackerWindowContainer)?.grip?.isHidden == false else { print("Overlay check failed at", #line); return false }
        print("PASS compact constructed trackers: stable windows, width and top, unobstructed rows")
        // More cards in Other must grow the panel down, without scaling rows.
        playerListHeight = 790
        present(bounds,library:library)
        let short = right.trackerFrame
        playerListHeight += 3 * 28
        present(bounds,library:library)
        guard right.frame.maxY == short.maxY, right.trackerFrame.width == short.width,
              right.frame.height > short.height, right.frame.height >= playerListHeight*short.width/247 else { print("Overlay check failed at", #line); return false }
        playerListHeight = 3000
        present(bounds,library:library)
        guard right.frame.minY == bounds.minY, right.frame.maxY == short.maxY else { print("Overlay check failed at", #line); return false }
        playerListHeight = 790
        present(bounds,library:library)
        guard right.trackerFrame == short else { print("Overlay check failed at", #line); return false }
        print("PASS dynamic Other height, fixed top edge, overflow and collapse")
        trackerActions(slot:0).minimize()
        present(bounds,library:library)
        guard right.frame.height < 80, right.frame.width < short.width, right.frame.maxY == short.maxY, left.isVisible else { print("Overlay check failed at", #line, right.frame, short, playerListHeight); return false }
        minimized.remove(0)
        present(bounds,library:library)
        guard right.trackerFrame == short else { print("Overlay check failed at", #line, right.frame, short, playerListHeight); return false }
        trackerActions(slot:1).close()
        present(bounds,library:library)
        guard !left.isVisible, right.isVisible else { print("Overlay check failed at", #line, right.frame, short, playerListHeight); return false }
        resetTrackers()
        present(bounds,library:library)
        guard left.isVisible, right.trackerFrame.width == short.width, right.frame.maxY == short.maxY, right.frame.height >= playerListHeight*short.width/247 else { print("Overlay check failed at", #line, right.frame, short, playerListHeight); return false }
        print("PASS tracker minimize, restore, single-side hide and reset")
        state.match.format = "Standard"
        state.match.entities[26] = LiveEntity(owner:2,zone:"PLAY",type:"HERO",heroClass:"MAGE")
        state.match.entities[27] = LiveEntity(owner:2,zone:"SECRET")
        state.match.counters[1] = ["CORPSES":3]
        state.match.played[2] = ["REV_018"]
        refreshWidgets()
        present(bounds,library:library)
        guard Set(panels.filter { $0.value.isVisible }.keys) == [0,1,3,4,5,6,9,30],
              panels[30] === counters,
              !SettingsCenterBackend.shared.flag("opponentOverlayShowGlobalEffects") || effects.opponent.contains(where: { $0.cardID == "REV_018" }) else { print("Overlay check failed at", #line); return false }
        func alignedSecrets() -> Bool {
            guard let panel = panels[6], let left = panels[1] else { return false }
            return abs(panel.trackerFrame.width-left.trackerFrame.width*SettingsCenterBackend.shared.factor("secretsHelperScale")) <= 2
        }
        guard alignedSecrets() else { print("Constructed secret width failed"); return false }
        func independentAttackFrames() -> Bool {
            guard let right = panels[0], let upper = panels[4], let lower = panels[5] else { return false }
            let positions = OverlayPosition.shared
            let saved = positions.snapshot
            defer { positions.restore(saved); present(bounds,library:library) }
            let key = state.match.isArena ? "arena.battle.compact.0" : "constructed.mulligan.0"
            let prefix = state.match.isArena ? "arena.attack." : "constructed.attack."
            for custom in [false,true] {
                var values = saved
                for side in ["opponent","player"] {
                    values[prefix+side] = custom ? [-0.025,0.015] : nil
                }
                values[key] = nil
                positions.restore(values)
                present(bounds,library:library)
                let frames = [upper.frame,lower.frame]
                let delta = CGPoint(x:upper.frame.midX-right.frame.midX,y:0)
                positions.save(key,delta:delta,in:bounds.size)
                present(bounds,library:library)
                guard right.frame.minX < frames[0].midX, right.frame.maxX > frames[0].midX,
                      frames == [upper.frame,lower.frame] else { return false }
            }
            return true
        }
        guard independentAttackFrames() else { print("Constructed attack moved with deck"); return false }
        let constructedCountersWidth = counters.frame.width
        print("PASS shared compact timer, counters, attack markers and situational secrets")
        for size in [CGSize(width:1024,height:768), CGSize(width:1512,height:896), CGSize(width:2560,height:1080)] {
            let area = CGRect(origin:CGPoint(x:32,y:90),size:size)
            for title:CGFloat in [0,28] {
                let upper = Self.arenaAttackFrame(in:area,title:title,opponent:true)
                let lower = Self.arenaAttackFrame(in:area,title:title,opponent:false)
                let height = area.height-title
                let ref = CGSize(width:1512.0/868,height:896.0/868)
                let space = Self.attackSpace(reference:ref,field:height)
                for (frame,y) in [(upper,0.083),(lower,0.65)] {
                    let moved = frame.offsetBy(dx:space.width * -0.01,dy:space.height * -0.13)
                    guard abs((moved.midX-area.midX)/height - (0.212-ref.width*0.01)) < 0.0001,
                          abs((area.maxY-title-moved.midY)/height - (y+ref.height*0.13)) < 0.0001 else { return false }
                }
            }
        }
        print("PASS Arena attack drag offsets preserved in six layouts")
        for mode in ["GT_ARENA","GT_UNDERGROUND_ARENA"] {
            let retired = panels
            state.match.type = mode
            refreshWidgets()
            present(bounds,library:library)
            guard independentAttackFrames() else { print("Arena attack moved with deck"); return false }
            guard state.match.compactTrackers, alignedSecrets(),
                  Set(panels.filter { $0.value.isVisible }.keys) == [0,1,3,4,5,6,9,30],
                  retired.values.allSatisfy({ !$0.isVisible && $0.contentView == nil }),
                  let right = panels[0], let timer = panels[9], let counters = panels[30],
                  [timer,counters].allSatisfy({ !$0.frame.intersects(right.frame) }),
                  !SettingsCenterBackend.shared.flag("opponentOverlayShowGlobalEffects") ||
                    groupedCounters.opponent.filter({ $0.cardID == "REV_018" }).count == 1
            else { print("Arena compact panels failed",mode); return false }
            guard abs(counters.frame.width-constructedCountersWidth) <= 1 else { return false }
        }
        state.match.type = "GT_RANKED"
        refreshWidgets()
        present(bounds,library:library)
        print("PASS independent attack placement across deck drags in Constructed and both Arena modes")
        print("PASS Arena and Underground compact columns, shared timer and single effect panel")
        guard let currentCounters = panels[30] else { return false }
        counters = currentCounters
        let sampleHover = CounterHover()
        sampleHover.area = bounds
        for theme:TrackerTheme in [.arena,.constructed] {
            sampleHover.theme = theme
            let region = CounterRegion(frame:CGRect(x:6,y:54,width:111,height:40),
                                       own:theme == .arena,item:.excavation(5))
            sampleHover.display(region,host:counters)
            guard let help = sampleHover.panel, help.isVisible, help.ignoresMouseEvents,
                  !help.isKeyWindow, bounds.contains(help.frame) else { return false }
            sampleHover.hide()
            guard !help.isVisible else { return false }
        }
        print("PASS Arena and Constructed non-activating, click-through counter descriptions")
        let previous = groupedCounters
        let portal = TrackerCounterSeed(id:"argus-portal",label:"阿古斯传送门",value:"0",cardID:"TIME_020t2",icon:nil,tooltip:nil)
        let skull = TrackerCounterSeed(id:"CORPSES",label:"残骸",value:"3",cardID:nil,icon:"skull",tooltip:nil)
        let effect = TrackerCounterSeed(id:"effect-TIME_020",label:"布洛克斯加",value:"",cardID:"TIME_020",icon:nil,tooltip:nil)
        groupedCounters = .init(player:[portal,effect],opponent:[])
        present(bounds,library:library)
        let two = counters.frame
        groupedCounters = .init(player:[skull,portal],opponent:[portal,effect])
        present(bounds,library:library)
        guard counters.frame == two else { print("Overlay check failed at", #line); return false }
        groupedCounters = .init(player:[skull],opponent:[portal,effect,skull,portal])
        present(bounds,library:library)
        let four = counters.frame
        guard four.height > two.height, four.maxY == two.maxY, four.width == two.width else { print("Overlay check failed at", #line); return false }
        groupedCounters = .init(player:[skull],opponent:groupedCounters.opponent+[effect])
        present(bounds,library:library)
        guard counters.frame == four else { print("Overlay check failed at", #line); return false }
        toggleCounters()
        guard counters.frame.maxY == four.maxY, counters.frame.height < two.height else { print("Overlay check failed at", #line); return false }
        toggleCounters()
        guard abs(counters.frame.height-four.height) <= 1, counters.frame.maxY == four.maxY else { return false }
        groupedCounters = previous
        present(bounds,library:library)
        print("PASS grouped counters: equal columns, fixed top, four-row cap and folded hit area")
        state.match.entities[27]?.zone = "GRAVEYARD"
        state.match.counters = [:]
        refreshWidgets()
        present(bounds,library:library)
        guard panels[6]?.isVisible == false,panels[10]?.isVisible != true else { print("Overlay check failed at", #line); return false }
        locked = true
        present(bounds,library:library)
        guard panels.values.filter(\.isVisible).allSatisfy(\.ignoresMouseEvents) else { print("Overlay check failed at", #line); return false }
        state.match.phase = .ended
        present(bounds,library:library)
        guard panels[0]?.isVisible == !SettingsCenterBackend.shared.flag("decktrackerCloseOnGameEnd"),
              panels.filter({ $0.key != 0 }).allSatisfy({ !$0.value.isVisible }) else { print("Overlay check failed at", #line); return false }
        state.scene = "TOURNAMENT"
        present(bounds,library:library)
        guard panels[0]?.isVisible == true else { return false }
        let lobbyHost = panels[0]?.contentView
        state.scene = "GAMEPLAY"
        for (i,mode) in ["GT_RANKED","GT_RANKED","GT_ARENA","GT_UNDERGROUND_ARENA","GT_CASUAL"].enumerated() {
            let retired = panels
            let oldLeft = panels[1]?.contentView, oldRight = panels[0]?.contentView
            state.match.consume("D 13:00:0\(i).0000000 GameState.DebugPrintPower() - CREATE_GAME")
            state.match.type = mode
            state.match.me = 1
            state.match.phase = .battle
            refreshWidgets()
            present(bounds,library:library)
            guard let right = panels[0], let left = panels[1], right.isVisible, left.isVisible,
                  retired.values.allSatisfy({ !$0.isVisible && $0.contentView == nil }),
                  panels[30]?.isVisible == true, panels[30] !== retired[30],
                  right.contentView !== oldRight, right.contentView !== lobbyHost, left.contentView !== oldLeft,
                  oldRight?.window == nil, oldLeft?.window == nil,
                  right.contentView?.subviews.count == 1, left.contentView?.subviews.count == 2,
                  panels[8]?.isVisible != true else { print("Window isolation failed",mode); return false }
            let stable = panels
            guard present(bounds,library:library) == 0, stable.allSatisfy({ panels[$0.key] === $0.value }) else { return false }
        }
        let last = panels
        state.match.played[1] = ["BE_013"]
        refreshWidgets()
        guard !groupedCounters.player.isEmpty else { return false }
        beginResize(slot:1)
        state.consumeScene("D 13:05:00.0000000 LoadingScreen.OnSceneLoaded() - prevMode=GAMEPLAY currMode=HUB")
        refreshWidgets()
        present(nil,library:library)
        guard panels.isEmpty, groupedCounters.player.isEmpty, groupedCounters.opponent.isEmpty,
              resizingSlot == nil, CounterHover.shared.host == nil, CounterHover.shared.regions.isEmpty,
              last.values.allSatisfy({ !$0.isVisible && $0.contentView == nil }),
              present(bounds,library:library) == 0 else { print("Menu teardown failed"); return false }
        state.consumeScene("D 13:05:02.0000000 LoadingScreen.OnSceneLoaded() - prevMode=TOURNAMENT currMode=GAMEPLAY")
        guard present(bounds,library:library) == 0, panels.isEmpty else { return false }
        state.match.consume("D 13:05:03.0000000 GameState.DebugPrintPower() - CREATE_GAME")
        state.match.type = "GT_RANKED"
        state.match.phase = .battle
        refreshWidgets()
        present(bounds,library:library)
        guard panels[0]?.isVisible == true, panels[1]?.isVisible == true, groupedCounters.player.isEmpty else { return false }
        let first = Date(timeIntervalSince1970:1), second = Date(timeIntervalSince1970:2)
        guard Self.trackerOwner([(second,1),(first,3),(first,2)]) == 2,
              Self.trackerOwner([(second,1)]) == 1 else { return false }
        let duplicate = panels
        ownsTrackers = false
        guard present(bounds,library:library) == 0, panels.isEmpty,
              duplicate.values.allSatisfy({ !$0.isVisible && $0.contentView == nil }) else { return false }
        ownsTrackers = true
        guard present(bounds,library:library) > 0, panels[0]?.isVisible == true, panels[1]?.isVisible == true else { return false }
        print("PASS duplicate app owner selection, panel teardown and takeover")
        let loading = panels
        state.trackerLoading = true
        present(bounds,library:library)
        guard panels.isEmpty, loading.values.allSatisfy({ !$0.isVisible && $0.contentView == nil }) else { return false }
        print("PASS window isolation: both trackers, counters and hover retired through 5 games, HUB, delayed start and loading")
        return true
    }

    /// Self-test for the arena mulligan left pick-rate panel (slot1) content-fit height.
    func checkArenaMulligan(_ library: ReferenceLibraryBackend) -> Bool {
        let bounds = CGRect(x:-12000,y:-12000,width:1152,height:720)
        defer { present(nil,library:library) }
        state.scene = "GAMEPLAY"
        state.match.me = 2
        state.match.format = "Wild"
        for mode in ["GT_ARENA","GT_UNDERGROUND_ARENA"] {
            state.match.type = mode
            state.match.phase = .mulligan
            state.match.started = Date()
            present(bounds,library:library)
            guard let timer = panels[9], let counters = panels[30],
                  timer.isVisible, counters.isVisible, panels[3]?.isVisible != true else { return false }
            state.match.started = Date().addingTimeInterval(-8)
            present(bounds,library:library)
            for _ in 0..<32 {
                guard present(bounds,library:library) == 0, panels[9] === timer, panels[30] === counters,
                      timer.isVisible, counters.isVisible else { print("Unstable Arena opening",mode); return false }
            }
            let overviewHost = panels[1]?.contentView
            let playerHost = panels[0]?.contentView
            state.match.phase = .battle
            present(bounds,library:library)
            guard overviewHost?.window == nil, panels[1]?.contentView !== overviewHost,
                  panels[0]?.contentView === playerHost,
                  panels[9] === timer, panels[30] === counters, timer.isVisible, counters.isVisible else { return false }
        }
        print("PASS Arena mulligan: 64 stable refreshes, no reordering, timer and counters survive battle transition")
        guard let run = ArenaStore.shared.current, run.counts.count > 0 else { return true }
        state.match.phase = .mulligan
        present(bounds,library:library)
        let n = run.counts.count
        let want = min(max(120, CGFloat(n) * 22 + 51), bounds.height - 12)
        guard let p0 = panels[0], let p1 = panels[1] else { return false }
        guard abs(p1.frame.height - want) < 1.5 else { print("arena mulligan left height",p1.frame.height,"want",want,"n",n); return false }
        guard p0.trackerFrame.width < bounds.width*0.16 && p0.frame.height <= bounds.height else { print("arena mulligan right height",p0.frame.height); return false }
        let expected = SettingsCenterBackend.shared.flag("arenaShowMulliganCardImpact")
        guard (panels[3]?.isVisible == true) == expected else { print("arena mulligan marker setting mismatch"); return false }
        return true
    }
}

/// Live mulligan numbers: Kept% runs red (0) → yellow (50) → green (100);
/// Impact is green when positive and red when negative.
func mulliganKeptRateColor(_ value: Double) -> Color {
    let v = min(100, max(0, value))
    let low = (r: 255.0, g: 71.0, b: 71.0), mid = (r: 242.0, g: 210.0, b: 80.0), high = (r: 97.0, g: 255.0, b: 71.0)
    let a: (r: Double, g: Double, b: Double), b: (r: Double, g: Double, b: Double), t: Double
    if v < 50 { a = low; b = mid; t = v / 50 }
    else { a = mid; b = high; t = (v - 50) / 50 }
    return Color(red: (a.r + (b.r - a.r) * t) / 255, green: (a.g + (b.g - a.g) * t) / 255,
                 blue: (a.b + (b.b - a.b) * t) / 255)
}
func mulliganImpactColor(_ value: Double) -> Color { value >= 0 ? TrackerColors.win : TrackerColors.loss }

private struct LiveMulliganKeptStats: View {
    let rate: TrackerStatDatabase.OpeningRate?
    let width: CGFloat
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text("保留率").font(FSFont.ui(10)).foregroundStyle(TrackerColors.blue)
                Text(rate.map { String(format: "%.1f%%", $0.kept) } ?? "–")
                    .font(FSFont.ui(12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(rate.map { mulliganKeptRateColor($0.kept) } ?? TrackerColors.blue)
            }.frame(maxWidth: .infinity)
            Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 26)
            VStack(spacing: 0) {
                Text("影响").font(FSFont.ui(10)).foregroundStyle(TrackerColors.blue)
                Text(rate?.impact.map { String(format: "%.2f", $0) } ?? "–")
                    .font(FSFont.ui(12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(rate?.impact.map { mulliganImpactColor($0) } ?? TrackerColors.blue)
            }.frame(maxWidth: .infinity)
        }
        .padding(.vertical, 3).frame(width: width)
        .background(Color(hex: 0x10142F), in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.15), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 2)
    }
}

/// Bottom-edge resize grip: a real NSView sibling above the SwiftUI hosting view.
/// A SwiftUI overlay gesture never won against the parent column's simultaneous
/// DragGesture, and a clear SwiftUI Color wasn't hit-testable; AppKit mouse events
/// arrive here first and are handled directly.
final class TrackerResizeGripView: NSView {
    var onDown: (() -> Void)?
    var onDrag: (() -> Void)?
    var onUp: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onDown?() }
    override func mouseDragged(with event: NSEvent) { onDrag?() }
    override func mouseUp(with event: NSEvent) { onUp?() }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }
}

/// Container whose bottom 11pt is always the resize grip (AppKit origin is bottom-left).
final class TrackerWindowContainer: NSView {
    weak var grip: TrackerResizeGripView?
    override func layout() {
        super.layout()
        let inset = (window as? OverlayPanel)?.gutter ?? 0
        grip?.frame = NSRect(x:inset,y:0,width:max(0,bounds.width-2*inset),height:11)
    }
}

struct LiveWidget: View {
    @ObservedObject private var independent = IndependentStats.shared
    @ObservedObject private var publicOpening = FirestoneMulliganBackend.shared
    @ObservedObject var model: LiveOverlay
    let slot: Int
    @EnvironmentObject private var library: ReferenceLibraryBackend
    @ObservedObject private var prefs = SettingsCenterBackend.shared
    @State private var secretHover: String?
    @State private var secretPin: String?
    @State private var hovered: String?
    @State private var pinned: String?
    @State private var rowMid: CGFloat = -1
    @State private var compact = false
    private var match: LiveMatch { model.state.match }
    private var arenaBattle:Bool { match.isArena && (match.phase == .battle || match.phase == .mulligan) }
    private var compactSide:Bool { match.compactTrackers || (arenaBattle && own) }
    private var lobby: Bool { model.state.scene == "TOURNAMENT" }
    private var own: Bool { slot == 0 }
    private var player: Int? { match.me.map { own ? $0 : 3-$0 } }
    var body: some View {
        Group {
            if let caps = model.resources(slot) {
                let layout = caps.horizontal ? AnyLayout(HStackLayout(spacing:4)) : AnyLayout(VStackLayout(spacing:3))
                layout {
                    if let health = caps.health { Label(String(health),systemImage:"heart.fill").foregroundStyle(FS.loss) }
                    if let mana = caps.mana { Label(String(mana),systemImage:"diamond.fill").foregroundStyle(Color.cyan) }
                }.font(FSFont.ui(14,weight:.bold)).padding(4).background(FS.background.opacity(0.94),in:RoundedRectangle(cornerRadius:6))
                    .hudWidth(caps.horizontal ? 108 : 54).help(slot == 32 ? "我方生命与法力上限" : "对方生命与法力上限").simultaneousGesture(drag)
            } else if slot == 9 {
                OpeningTimer(model:model).hudWidth(190).simultaneousGesture(drag)
            } else if slot == 30 {
                let layout = CounterPanelLayout(expanded:prefs.flag("countersUseExpandedView",false))
                LiveCounterPanel(counters:model.groupedCounters,layout:layout,folding:model.counterFold,toggle:model.toggleCounters)
                    .hudWidth(layout.width).simultaneousGesture(drag)
            } else if slot == 3 {
                markers
                    .frame(width:model.markerViewport?.size.width,height:model.markerViewport?.size.height)
                    .offset(model.markerViewport?.offset ?? .zero)
                    .frame(width:model.markerViewport?.crop.width,height:model.markerViewport?.crop.height)
                    .task(id:match.phase == .mulligan && match.constructed ? model.openingRequest : "") {
                    if match.phase == .mulligan && match.constructed { await model.loadOpeningStats() }
                }
            }
            else if slot == 4 || slot == 5 {
                if let me = match.me, arenaBattle {
                    HStack(spacing:5) {
                        Text("⚔︎").font(.system(size:12))
                        Text(String(match.attack(slot == 4 ? 3-me : me))).monospacedDigit().font(FSFont.ui(17,weight:.bold))
                    }.foregroundStyle(DraftStyle.ink).frame(width:58,height:34).background(DraftStyle.surface,in:Capsule()).hudWidth(58)
                } else if let me = match.me {
                    TrackerBoardAttackWidget(value:match.attack(slot == 4 ? 3-me : me), side:slot == 4 ? "对方" : "我方")
                        .frame(width:58, height:70).hudWidth(58)
                        .contentShape(Rectangle())
                }
            } else if slot == 6 {
                if let context = SecretContext(match:match,catalog:model.catalog) {
                    GeometryReader { geo in
                        let width = max(1,TrackerGutter.columnWidth(geo.size.width))
                        ScrollView(showsIndicators:false) {
                        SecretHelperOverlay(context:context,secretCount:context.slots.count,
                            onFold:{ model.secretsFolded = $0 },
                            hoveredId:$secretHover,pinnedId:$secretPin,
                            externalDetail: { id,y in model.showDetail(slot:slot,mid:y,ref:id.flatMap { model.cardReference($0) }) })
                            .frame(maxWidth:.infinity)
                        }
                        .scrollClipDisabledIfAvailable()
                        .coordinateSpace(name:"liveSecrets").simultaneousGesture(drag)
                        .hudWidth(247 * geo.size.width / width)
                    }
                }
            }
            else if (slot == 0 && lobby) || (slot == 8 && match.phase == .mulligan && match.constructed) {
                OpeningGuide(model:model,lobby:lobby).simultaneousGesture(drag)
            }
            else if slot == 2 || (slot == 1 && match.phase == .mulligan && match.isArena) { center }
            else if slot < 2 && model.minimized.contains(slot) && (match.compactTrackers || match.phase == .battle) {
                Button { model.minimized.remove(slot) } label: {
                    ZStack {
                        Circle().fill(arenaBattle ? DraftStyle.surface : TrackerColors.panel).overlay(Circle().strokeBorder(arenaBattle ? DraftStyle.gold : TrackerColors.blue,lineWidth:1.5))
                        if let icon = FSIconStore.image("firestone_logo_no_text") {
                            Image(nsImage:icon).resizable().scaledToFit().padding(7)
                        } else { Image(systemName:"flame.fill").foregroundStyle(FS.accent) }
                    }.contentShape(Circle())
                }.buttonStyle(.plain).help(own ? "展开我方牌表" : "展开对手牌表")
            }
            else if slot < 2 && compactSide {
                GeometryReader { geo in
                    // Only the 247-unit column contributes to the HUD scale.
                    // The transparent sides belong INSIDE the scrolling viewport.
                    let width = max(1,TrackerGutter.columnWidth(geo.size.width))
                    column.hudWidth(247 * geo.size.width / width)
                }
            }
            else if slot < 2 { column.padding(.horizontal, 12) }
        }
        .environment(\.trackerTheme,arenaBattle ? .arena : .constructed)
        .foregroundStyle(arenaBattle && [0,1,6,9,30].contains(slot) ? DraftStyle.ink : TrackerColors.blue)
        .font(FSFont.ui(12,weight:.semibold))
        .onChange(of: model.state.phase + String(match.serial) + model.state.session) { _ in
            hovered = nil; pinned = nil; secretHover = nil; secretPin = nil; compact = false
        }
        .onReceive(model.dismissDetails) { _ in
            guard pinned != nil || hovered != nil || secretHover != nil || secretPin != nil else { return }
            pinned = nil; hovered = nil; secretHover = nil; secretPin = nil
        }
        .onChange(of: model.selected?.code) { _ in pinned = nil; hovered = nil }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance:3,coordinateSpace:.global)
            .onChanged { _ in if model.resizingSlot == nil { model.movePanel(slot:slot,end:false) } }
            .onEnded { _ in model.movePanel(slot:slot,end:true) }
    }

    @ViewBuilder private var column: some View {
        if match.phase == .ended, match.isArena,
                let run = model.arenaRun, !run.finished, run.cards.count >= 30 {
            // Arena已由 ArenaOverlay 的 ArenaDeckPanel（战士 ☆–）显示牌表；
            // 这里再画 settlementColumn（带胜率的 deckOverview）会先后出现两个记牌器。
            EmptyView()
        }
        else if match.phase == .ended, let deck = model.selected { settlementColumn(deck) }
        else if !lobby, let player { liveColumn(player) }
        else { legacyColumn }
    }

    private func settlementColumn(_ deck: LiveDeck) -> some View {
        deckOverviewColumn(deck, totals: model.settlement?.totals,
                           rankText: model.settlement?.rankLabel ?? "结算中…")
    }

    /// Post-match result overview.
    private func deckOverviewColumn(_ deck: LiveDeck, totals: TrackerStatTotals?, rankText: String) -> some View {
        let rows = zones.first?.cards ?? []
        return VStack(spacing: 0) {
            let rateText = (totals?.games ?? 0) > 0 ? (totals?.winRateLabel ?? "–") : "–"
            let winText = "\(totals?.wins ?? 0)"
            let lossText = "\(totals?.losses ?? 0)"
            HStack(spacing: 0) {
                VStack(alignment:.center,spacing:0) {
                    Text(deck.name).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(TrackerColors.blue)
                    Text(rankText).font(FSFont.ui(10)).foregroundStyle(TrackerColors.gold)
                }
                    .lineLimit(1).minimumScaleFactor(0.62)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center).padding(.horizontal, 5)
                Rectangle().fill(TrackerColors.blue.opacity(0.45)).frame(width: 1)
                Text(rateText).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(TrackerColors.blue)
                    .frame(width: 68)
                Rectangle().fill(TrackerColors.blue.opacity(0.45)).frame(width: 1)
                HStack(spacing: 2) {
                    Text(winText).foregroundStyle(TrackerColors.win)
                    Text("/").foregroundStyle(TrackerColors.blue.opacity(0.6))
                    Text(lossText).foregroundStyle(TrackerColors.loss)
                }.font(FSFont.ui(12, weight: .bold)).monospacedDigit().frame(width: 68)
            }.frame(height: 29)
            .background(TrackerColors.panelAlt)
            .overlay(Rectangle().stroke(TrackerColors.blue.opacity(0.45), lineWidth: 1))
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(rows, id: \.self) { card in
                        let ref = library.card(named: card.name)
                        FirestoneDeckCardRow(artID: ref?.id, cost: card.cost, name: card.name, count: card.count,
                                             isLegendary: (ref?.rarity ?? "").lowercased() == "legendary",
                                             rarity: ref?.rarity, height: 26, tintName: SettingsCenterBackend.shared.flag("overlayShowRarityColors",false))
                    }
                }
            }
            .scrollClipDisabledIfAvailable()
        }
        .background(TrackerColors.panel.opacity(0.93))
        .frame(maxHeight: .infinity, alignment: .top)
        .simultaneousGesture(drag)
    }

    private func measureColumn(_ height:CGFloat) {
        guard height.isFinite, height > 0 else { return }
        if own { model.playerListHeight = height } else { model.opponentListHeight = height }
    }

    private func liveColumn(_ player: Int) -> some View {
        let arenaClass = arenaBattle ? match.arenaTrackerClass(for:player,run:model.arenaRun) : nil
        let opponent = own ? match.classes[3-player] : nil
        let totals = opponent == nil ? nil : model.matchup
        let side = TrackerSideSeed(
            handCount: match.cards(player,"HAND").count,
            deckCount: match.cards(player,"DECK").count,
            matchupLabel: opponent.map { arenaBattle ? "对阵 " + arenaClassZh($0) : TrackerSideSeed.opponentLabel($0) },
            matchupWinRate: totals.flatMap { $0.games > 0 ? $0.winRate : nil },
            matchupWins: totals?.wins, matchupLosses: totals?.losses,
            globalEffects: [], zones: !own && match.constructed && match.phase == .mulligan ? [] : zones)
        let streamer = prefs.flag("global-streamer::useStreamerMode",false)
        let title: String
        if let name = match.trackerName(player,streamer:streamer) {
            title = name
        } else if arenaBattle && own && !streamer {
            let mode = match.type == "GT_UNDERGROUND_ARENA" ? "地下竞技场" : "竞技场"
            let hero = arenaClass ?? ""
            title = mode + " · " + arenaClassZh(hero)
        } else {
            title = own ? "玩家" : "对手"
        }
        let runeKey = own ? "overlayShowDkRunes" : "opponentOverlayShowDkRunes"
        var runes = [String]()
        if prefs.flag(runeKey,false), !match.isArena {
            let ids = own ? (model.selected?.cards.keys.map { $0 } ?? []) : match.revealedStarterCards(player)
            runes = ConstructedDeckbuilderBackend.requiredRunes(ids.compactMap { model.catalog[$0]?.runeCosts })
        }
        // ScrollView anchors its content at the top even when the column is shorter
        // than the content (the old .frame(maxHeight:.infinity, alignment:.top) and the
        // VStack+Spacer variant both centered the overflowing column, hiding the header).
        // It also lets the user scroll when they manually shorten the column, and its
        // SwiftUI ideal height still feeds fittingSize for the phase-entry auto-fit.
        // A draw changes the document height before the window resize lands.
        // Keep scrolling enabled without flashing a system scroller on that frame.
        return ScrollView(.vertical, showsIndicators: false) {
            TrackerColumnView(side: side, isPlayer: own,
                              deck: own && !compactSide ? model.liveSummary : nil,
                              record: own ? model.record : nil,
                              topName: title,
                              highlightedNames: highlighted,
                              focusRowKey: pinned ?? hovered,
                              onHover: { key, _, inside in
                                  if inside { hovered = key } else if hovered == key { hovered = nil }
                              },
                              onTap: { key, _ in pinned = pinned == key ? nil : key },
                              compact:compactSide, actions:model.trackerActions(slot:slot), runes:runes, arenaClass:arenaClass)
                .id(match.serial)
                .frame(width:compactSide ? 247 : nil)
                .frame(maxWidth: .infinity)
                .background {
                    if compactSide && (own || match.phase == .battle) {
                        GeometryReader { geo in
                            Color.clear.onAppear { measureColumn(geo.size.height) }
                                .onChange(of:geo.size.height,perform:measureColumn)
                        }
                    }
                }
        }
            .scrollIndicators(.never, axes: .vertical)
            // Like the old vertical stack (and the deck overview), the ScrollView must
            // not clip: the hovered row scales to 1.10 with a glow and should be allowed
            // to overhang the column border on both the left and right columns.
            .scrollClipDisabledIfAvailable()
            // Long lists scroll without enlarging the compact rows.
            .scrollDisabled(!compactSide && match.phase != .mulligan)
            .coordinateSpace(name: "trackerBattle")
            .onPreferenceChange(TrackerActiveRowMidYKey.self) { y in
                rowMid = y
                model.showDetail(slot: slot, mid: y, ref: focused)
            }
            .onChange(of: pinned ?? hovered) { _ in model.showDetail(slot: slot, mid: rowMid, ref: focused) }
            .simultaneousGesture(drag)
            .simultaneousGesture(TapGesture().onEnded { if hovered == nil { pinned = nil } })
    }

    private var legacyColumn: some View {
        VStack(spacing:2) {
            HStack {
                Image(systemName:"flame.fill").foregroundStyle(FS.accent)
                Text(lobby ? "Choose Your Deck" : player.flatMap { match.trackerName($0,streamer:prefs.flag("global-streamer::useStreamerMode",false)) } ?? (own ? "玩家" : "对手")).lineLimit(1)
                Spacer()
                Button { withAnimation(.easeOut(duration:0.15)) { compact.toggle() } } label: {
                    Image(systemName:compact ? "plus" : "minus")
                }
                Button { model.hidden.insert(slot) } label: { Image(systemName:"xmark") }
            }.buttonStyle(.plain).padding(7).background(TrackerColors.panelAlt).gesture(drag)
            if !compact {
                if lobby {
                    Menu(model.selected?.name ?? "Preview a deck") {
                        ForEach(model.state.decks.decks.keys.sorted(),id:\.self) { id in
                            if let deck = model.state.decks.decks[id] {
                            Button(deck.name) { model.manualCode = deck.code }
                            }
                        }
                    }.padding(.horizontal,5)
                }
                HStack {
                    if own && match.isArena, let run = model.arenaRun {
                        ArenaEmblem(underground:run.mode == "Underground",size:20)
                        ArenaWinsMedal(wins:run.wins,size:21)
                    } else if own {
                        SmallLadderMedal(rank:lobby ? model.ladder?.rank : model.liveSummary?.rank, mode:lobby ? model.ladder?.format ?? "" : match.format)
                    }
                    Text(lobby ? (model.ladder?.localized ?? model.selected?.format ?? "Waiting for queue") :
                         own ? [model.selected?.name,model.liveSummary?.rankLabel].compactMap { $0 }.joined(separator:" · ") : match.format)
                        .lineLimit(1).foregroundStyle(FS.accent)
                    Spacer()
                    if !lobby, let player {
                        Label("\(match.cards(player,"HAND").count)",systemImage:"rectangle.stack")
                        Label("\(match.cards(player,"DECK").count)",systemImage:"square.stack.3d.up")
                    }
                    if own, let deck = model.selected {
                        if !match.isArena { TrackerRunes(deck:deck,catalog:model.catalog) }
                        Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(deck.code,forType:.string) }
                            label: { Image(systemName:"doc.on.doc") }.buttonStyle(.plain).help("Copy deck code")
                    }
                }.padding(6).background(Color(hex:0x1A2140))
                if own, !lobby, let r = model.record {
                    HStack {
                        Text(model.selected?.name ?? r.deckName).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer()
                        Text(r.wins+r.losses > 0 ? r.winRateLabel : "–")
                        Text("\(r.wins)").foregroundStyle(TrackerColors.win)
                        Text("/ \(r.losses)").foregroundStyle(TrackerColors.loss)
                    }.padding(5)
                }
                if own, !lobby, let me = match.me, let opponent = match.classes[3-me], let stats = model.matchup {
                    HStack {
                        Text("vs " + refClassLabel(opponent))
                        Spacer()
                        Text(stats.games == 0 ? "–" : stats.winRateLabel)
                        Text("\(stats.wins) / \(stats.losses)")
                    }.padding(5)
                }
                if lobby, let deck = model.selected {
                    let totals = model.previewTotals
                    HStack {
                        Text(deck.name).lineLimit(1)
                        Spacer()
                        Text(totals.flatMap { $0.games > 0 ? $0.winRateLabel : nil } ?? "–")
                        Text("\(totals?.wins ?? 0) / \(totals?.losses ?? 0)")
                    }.padding(5)
                }
                if !lobby && player == nil { Text("Waiting for player identity").padding(6) }
                if lobby && model.selected == nil {
                    if DeckSelectOCR.hasPermission {
                        Text("Choose a deck above or queue in Hearthstone.").padding(8)
                    } else {
                        VStack(spacing: 6) {
                            Text("Screen Recording permission is needed to recognise the highlighted deck.").padding(.horizontal, 8)
                            Button("Request access") { DeckSelectOCR.requestPermissionIfNeeded() }
                        }.padding(8)
                    }
                } else {
                ScrollView(showsIndicators:false) {
                    VStack(spacing:2) {
                        ForEach(zones) { zone in
                            TrackerZoneBlock(zone:zone, highlightedNames:highlighted, focusRowKey:pinned ?? hovered,
                                onHover: { key,_,inside in
                                    if inside { hovered = key } else if hovered == key { hovered = nil }
                                }, onTap: { key,_ in pinned = pinned == key ? nil : key })
                        }
                    }
                }
                }
            }
        }
        .coordinateSpace(name:"trackerBattle")
        .onPreferenceChange(TrackerActiveRowMidYKey.self) { y in
            rowMid = y
            model.showDetail(slot:slot,mid:y,ref:focused)
        }
        .onChange(of:pinned ?? hovered) { _ in model.showDetail(slot:slot,mid:rowMid,ref:focused) }
        .onChange(of:compact) { _ in pinned = nil; hovered = nil }
        .simultaneousGesture(TapGesture().onEnded { if hovered == nil { pinned = nil } })
        .background(TrackerColors.panel.opacity(0.93)).clipShape(RoundedRectangle(cornerRadius:7))
        .frame(maxHeight:.infinity,alignment:.top)
    }

    private var focused: RefCard? {
        guard let key = pinned ?? hovered else { return nil }
        for zone in zones {
            if let card = zone.cards.first(where:{ zone.id+"|"+$0.id == key }) { return card.cardID.flatMap { model.cardReference($0) } ?? library.card(named:card.name) }
        }
        return nil
    }
    private var highlighted: Set<String> {
        guard prefs.flag("overlayHighlightRelatedCards",false), let card = focused else { return [] }
        let linked = (LiveOverlay.related[card.id] ?? []).compactMap { model.cardReference($0)?.name }
        return Set((linked + (TrackerArt.relatedNames[card.name] ?? [])
                    + (TrackerArt.relatedNames[card.nameEN ?? ""] ?? [])).map { $0.lowercased() })
    }

    private func zone(_ name:String, _ counts:[String:Int], total:Int, shaded:Bool = false, generated: Set<String> = [], showUnknown:Bool) -> TrackerZoneSeed {
        var rows = counts.map { id,n in
            let ref = model.cardReference(id)
            return TrackerCardSeed(name:OfficialCardCatalog.shared.name(id) ?? ref?.name ?? id,cost:ref?.cost ?? 0,count:n,
                                   marker: generated.contains(id) ? "gift" : nil,cardID:id)
        }.sorted(by: trackerCardDisplayOrder)
        if name == "Deck", prefs.flag("overlayShowPlaguesOnTop",false) {
            let names = Set(["TTN_450t","TTN_450t2","TTN_450t3"].map { OfficialCardCatalog.shared.name($0) ?? model.cardReference($0)?.name ?? $0 })
            rows = rows.filter { names.contains($0.name) } + rows.filter { !names.contains($0.name) }
        }
        let unknown = total-counts.values.reduce(0,+)
        if unknown > 0 && showUnknown { rows.append(.init(name:"Unknown card",cost:0,count:unknown,marker:nil)) }
        return TrackerZoneSeed(id:name,label:name == "Deck" ? "牌库" : name,total:total,cards:rows,shaded:shaded,showTotal:true)
    }

    private var zones:[TrackerZoneSeed] {
        trackerZones(grouped:prefs.flag(own ? "overlayGroupByZone" : "opponentOverlayGroupByZone"),
                     showUnknown:prefs.flag("overlayShowUnknownCards"))
    }

    func trackerZones(grouped:Bool, showUnknown:Bool) -> [TrackerZoneSeed] {
        if lobby || match.phase == .ended {
            guard let deck = model.selected else { return [] }
            return [zone("Deck",deck.cards,total:deck.cards.values.reduce(0,+),showUnknown:showUnknown)]
        }
        guard let player else { return [] }
        var result = [TrackerZoneSeed]()
        let remaining = own && !prefs.flag("decktrackerNoDeckMode",false) ? model.selected.flatMap { match.remaining($0) } : nil
        let deckEntities = match.cards(player,"DECK")
        let generatedInDeck = Set(deckEntities.filter { $0.generated && (own || !$0.concealed) }.map(\.card))
        // A missing deck code must not discard observed cards. Use only
        // entities still in this deck and leave unidentified slots unknown.
        let deckCounts = remaining ?? LiveMatch.knownDeckCounts(in:deckEntities)
        result.append(zone("Deck",deckCounts,total:deckEntities.count, generated: generatedInDeck,showUnknown:showUnknown))
        let prefix = own ? "overlay" : "opponentOverlay"
        let combine = prefs.flag("overlayGroupSameCardsTogether",false)
        let split = grouped && prefs.flag("overlayShowGiftedCardsSeparateZone",false)
        var sections = [("HAND","Hand","手牌"),("PLAY","Board","场上"),("SECRET","Secrets","奥秘"),("GRAVEYARD","Other","其他")]
        if split { sections.append(("GRAVEYARD","其他（衍生）","其他（衍生）")) }
        for (key,title,label) in sections {
            if key == "PLAY" && !prefs.flag("overlayShowBoardCardsSeparateZone") { continue }
            var cards = match.cards(player,key).filter { e in
                if key == "GRAVEYARD" {
                    if e.generated && prefs.flag(prefix+"HideGeneratedCardsInOtherZone",false) { return false }
                    if split && e.generated != (title == "其他（衍生）") { return false }
                }
                return key != "SECRET" || e.goal == 0
            }
            if key == "PLAY" && prefs.flag("overlayShowHeroPowerInBoardZone",false) {
                cards += match.entities.values.filter { $0.owner == player && $0.type == "HERO_POWER" && $0.zone == "PLAY" && !$0.concealed }
            }
            guard !cards.isEmpty || (!own && key == "HAND" && grouped) || (arenaBattle && grouped && title == "Other") else { continue }
            if !own && key == "HAND" {
                for i in cards.indices where cards[i].inferredCoin && cards[i].visibleCoin {
                    cards[i].card = "GAME_005"
                    cards[i].publicHandIdentity = true
                }
            }
            let visible = cards.filter { e in
                guard !e.card.isEmpty else { return false }
                // Our own hand/deck cards are always visible to us; generated/discovered
                // cards can still carry a stale concealed flag from their hidden creation.
                if own { return true }
                return !e.concealed && (key == "PLAY" || key == "GRAVEYARD" || (key == "HAND" && e.publicHandIdentity))
            }
            let byOrigin = prefs.flag("overlayShowGiftedCardsInSeparateLine",false)
            let transforms = prefs.flag("overlayShowTransformedInto",false)
            func origin(_ e:LiveEntity) -> String? {
                func label(_ id:String) -> String { OfficialCardCatalog.shared.name(id) ?? model.catalog[id]?.name ?? id }
                if transforms, let from = e.transformedFrom { return "由" + label(from) + "变形" }
                if byOrigin, e.generated { return match.publicCreator(e).map { "来自" + label($0) } ?? "衍生" }
                return nil
            }
            let groups = Dictionary(grouping:visible) { e in
                let marker = key == "GRAVEYARD" && e.type == "MINION" ? "skull" : e.generated ? "gift" : ""
                return e.card + "|" + (combine ? "" : marker) + "|" + (origin(e) ?? "")
            }
            var rows: [TrackerCardSeed] = groups.values.compactMap { group in
                guard let e = group.first else { return nil }
                let ref = model.cardReference(e.card)
                let mark = key == "GRAVEYARD" && e.type == "MINION" ? "skull" : group.allSatisfy(\.generated) ? "gift" : nil
                let cost = own && prefs.flag("overlayShowCostReduction",false) ? (e.cost ?? ref?.cost) : ref?.cost
                return TrackerCardSeed(name:OfficialCardCatalog.shared.name(e.card) ?? ref?.name ?? e.card,cost:cost ?? 0,count:group.count,marker:mark,cardID:e.card,originLabel:origin(e))
            }
            if key == "GRAVEYARD" && !prefs.flag(prefix+"SortByManaInOtherZone") {
                rows.sort { $0.name < $1.name }
            } else if ["HAND","PLAY"].contains(key) && prefs.flag(prefix+"SortHandByZoneOrder",false) {
                var positions = [String:Int]()
                for e in visible {
                    let name = OfficialCardCatalog.shared.name(e.card) ?? model.catalog[e.card]?.name ?? e.card
                    positions[name] = min(positions[name] ?? Int.max,e.position)
                }
                rows.sort { (positions[$0.name] ?? 0) < (positions[$1.name] ?? 0) }
            } else { rows.sort(by:trackerCardDisplayOrder) }
            if cards.count > visible.count && showUnknown {
                rows.append(.init(name:"Unknown card",cost:0,count:cards.count-visible.count,marker:nil))
            }
            result.append(.init(id:title,label:label,total:cards.count,cards:rows,shaded:key=="GRAVEYARD" && prefs.flag(prefix+"DarkenUsedCards"),showTotal:true))
        }
        // Keep the opponent's two counters even when every card is hidden.
        // Unknown rows are aggregated per zone and still respect the setting.
        if !own && match.compactTrackers {
            result.removeAll { zone in
                if grouped && (zone.id == "Deck" || zone.id == "Hand" || (arenaBattle && zone.id == "Other")) { return false }
                return !zone.cards.contains { $0.cardID != nil }
            }
        }
        if !grouped { result = TrackerZoneSeed.flatten(result,combine:combine,usedLast:prefs.flag(prefix+"CardsGoToBottom",false)) }
        if prefs.flag(prefix+"ShowCurrentEffects",false) {
            let nameKey = (own ? "decktracker-your-deck" : "decktracker-opponent-deck") + "::overlayShowCurrentEffectsUseEnchantmentName"
            let active = match.activeEffects(player,enchantment:prefs.flag(nameKey,false))
            if !active.isEmpty {
                result.insert(zone("当前效果",Dictionary(grouping:active,by:{ $0 }).mapValues { $0.count },total:active.count,showUnknown:showUnknown),at:0)
            }
        }
        if own && prefs.flag("overlayShowDiscoveryZone",false) && !match.discoveryOptions.isEmpty {
            let options = match.discoveryOptions
            let counts = Dictionary(grouping:options,by:{ $0 }).mapValues { $0.count }
            var seen = Set<String>()
            let cards = options.compactMap { id -> TrackerCardSeed? in
                guard seen.insert(id).inserted else { return nil }
                let ref = model.cardReference(id)
                return TrackerCardSeed(name:OfficialCardCatalog.shared.name(id) ?? ref?.name ?? id,
                    cost:ref?.cost ?? 0,count:counts[id] ?? 1,marker:nil,cardID:id)
            }
            result.insert(.init(id:"Discovery",label:"发现",total:options.count,cards:cards,shaded:false,showTotal:true),at:0)
        }
        return result
    }

    @ViewBuilder private var center: some View {
        if match.isArena && match.phase == .mulligan {
            if let run = model.arenaRun {
                ArenaDeckPanel(run:run,stats:ArenaStore.shared.displayStats(run),catalog:model.catalog,mulligan:true)
            }
        } else {
            TimelineView(.periodic(from: .now, by:1)) { ctx in
                let seconds = max(0,Int(ctx.date.timeIntervalSince(match.started)))
                if let me = match.me {
                    let active = match.activePlayer
                    TrackerTimerPanel(timer:.init(turn:match.turn,
                        turnTime:clock((match.elapsed[me] ?? 0) + (match.elapsed[3-me] ?? 0) + seconds),
                        playerName:prefs.flag("global-streamer::useStreamerMode",false) ? "Player" : match.displayNames[me] ?? "Player",
                        opponentName:prefs.flag("global-streamer::useStreamerMode",false) ? "Opponent" : match.displayNames[3-me] ?? "Opponent",
                        playerTurnTime:active == me ? clock(seconds) : "–",
                        opponentTurnTime:active == 3-me ? clock(seconds) : "–",
                        playerTotalTime:clock((match.elapsed[me] ?? 0)+(active == me ? seconds : 0)),
                        opponentTotalTime:clock((match.elapsed[3-me] ?? 0)+(active == 3-me ? seconds : 0)),
                        playerWentFirst:match.firstPlayer.map { $0 == me })).gesture(drag)
                }
            }
        }
    }
    private func clock(_ n:Int) -> String { String(format:"%02d:%02d",n/60,n%60) }
    private func orderMarker(_ value:Int) -> some View {
        BoardOrderBadge(value:value)
            .opacity(prefs.factor("decktrackerMinionPlayOrderOpacity"))
            .scaleEffect(prefs.factor("decktrackerMinionPlayOrderScale"))
    }
    @ViewBuilder private var markers: some View {
        if let me = match.me {
            GeometryReader { geo in
                OpponentHandBadges(hand:match.opponentHand,movable:true).padding(.top,model.gameTitleHeight)
                if match.phase == .mulligan {
                    // Per-starting-card Kept% / Impact headers, positioned like Firestone's
                    // constructed-mulligan-hand widget: container left 23vh, top 22vh,
                    // width 94.5vh, 3/4 equal columns (header bottom at 30vh).
                    let ordered = match.opening.sorted {
                        let a = match.entities[$0.key]?.position ?? 0, b = match.entities[$1.key]?.position ?? 0
                        return a == b ? $0.key < $1.key : a < b
                    }.map(\.value)
                    let n = ordered.count
                    if n > 0 && (match.isArena || prefs.flag("decktrackerShowMulliganCardImpact")) {
                        let h = geo.size.height - model.gameTitleHeight
                        // Measured against the real cards (1512x894):
                        // 3 cards: centres 487/755/1027pt, pitch 270pt → .907h.
                        // 4 cards: header pitch was 211.5pt but the card pitch is about
                        // 207pt, so the outer headers were ~7pt too far out; .925h
                        // (pitch .23125h≈206.7pt) aligns all four.
                        let total = h * (n == 3 ? 0.907 : (n == 4 ? 0.925 : 0.945))
                        let left = (geo.size.width - total) / 2
                        let col = total / CGFloat(n)
                        let boxWidth = min(166, max(90, h * 0.177))
                        let centerY = model.gameTitleHeight + h * 0.272
                        ForEach(Array(ordered.enumerated()), id:\.offset) { i, card in
                            Group {
                                if match.isArena {
                                    if let run = model.arenaRun {
                                        ArenaOpeningPanel(metrics:ArenaStore.shared.displayStats(run).metrics(card,run:run))
                                            .frame(width:boxWidth)
                                    }
                                } else {
                                    let useAPI = independent.uses(.constructed) && model.openingScope == OpeningScope() && publicOpening.applies(to:model.selected)
                                    if let slice = model.independentOpening {
                                        VStack(spacing:1) {
                                            LiveMulliganKeptStats(rate:slice.opening(card),width:boxWidth)
                                            Text("\(slice.source) · \(slice.opening(card)?.games ?? 0) 次 · \(slice.time(card+"/keep"))")
                                                .font(FSFont.ui(9)).foregroundStyle(TrackerColors.blue)
                                                .lineLimit(1).minimumScaleFactor(0.65).frame(width:boxWidth)
                                        }.background(TrackerColors.panel).help(slice.detail(card))
                                    } else {
                                        let rate = useAPI ? publicOpening.rates[card] : model.rates[card]
                                        VStack(spacing:1) {
                                            LiveMulliganKeptStats(rate:rate,width:boxWidth)
                                            Text((useAPI ? "Firestone" : "本机")+" · \(rate?.games ?? 0) 次")
                                                .font(FSFont.ui(9)).foregroundStyle(TrackerColors.blue).frame(width:boxWidth)
                                        }.background(TrackerColors.panel)
                                    }
                                }
                            }.hudMarker("opening.\(n).\(i)",x:left+(CGFloat(i)+0.5)*col,y:centerY,in:geo.size)
                        }
                    }
                } else {
                    if prefs.flag("decktrackerShowMinionPlayOrderOnBoard") {
                        let weapon = prefs.flag("decktrackerShowWeaponPlayOrderOnBoard",false)
                        let orders = match.boardOrders(includeWeapon:weapon)
                        let h = geo.size.height - model.gameTitleHeight
                        ForEach([me,3-me],id:\.self) { seat in
                            let cards = match.cards(seat,"PLAY")
                            let board = cards.filter { $0.type == "MINION" || $0.type == "LOCATION" }
                            ForEach(Array(board.enumerated()),id:\.offset) { i,e in
                                if let n = orders[e.order] {
                                    let center = BoardOrderLayout.center(index:i,count:board.count,own:seat == me,
                                        size:CGSize(width:geo.size.width,height:h),
                                        scale:prefs.factor("decktrackerMinionPlayOrderScale"))
                                    orderMarker(n).position(x:center.x, y:model.gameTitleHeight+center.y)
                                        .allowsHitTesting(false)
                                }
                            }
                            if weapon, let e = cards.first(where: { $0.type == "WEAPON" }),let n = orders[e.order] {
                                orderMarker(n).hudMarker(seat == me ? "weapon.me" : "weapon.them",
                                    x:geo.size.width/2-h*0.17,y:model.gameTitleHeight+h*(seat == me ? 0.69 : 0.13),in:geo.size)
                            }
                        }
                    }
                }
            }
        }
    }
}


private extension View {
    @ViewBuilder func scrollClipDisabledIfAvailable() -> some View {
        if #available(macOS 14.0, *) { self.scrollClipDisabled(true) } else { self }
    }
}

/// The hover panel owns its geometry. Loading artwork must never change its
/// intrinsic window size or invalidate the originating card row's layout.
@MainActor
final class LiveCardPreview:NSView {
    private var ids = [String]()
    private var images = [NSImageView]()
    private var pending = [Task<Void,Never>]()

    static func size(related:Int) -> CGSize {
        CGSize(width:272 + 164*related,height:408)
    }

    private var summary:NSTextField?
    override func layout() {
        super.layout()
        guard !ids.isEmpty else { return }
        let base = Self.size(related:ids.count-1)
        let factor = min(bounds.width/base.width,bounds.height/base.height)
        for (i,image) in images.prefix(ids.count).enumerated() {
            let main = i == ids.count-1
            let size = main ? CGSize(width:264,height:400) : CGSize(width:158,height:240)
            image.frame = CGRect(x:CGFloat(4+164*i)*factor,y:(404-size.height)*factor,
                                 width:size.width*factor,height:size.height*factor)
        }
        summary?.frame = CGRect(x:0,y:0,width:bounds.width,height:22)
    }

    func update(primary:String,tokens:[String],load:Bool = true,overflow:Int = 0) {
        if overflow > 0 {
            let label = summary ?? NSTextField(labelWithString:"")
            label.stringValue = "共 \(overflow) 张相关卡牌"
            label.alignment = .center
            label.backgroundColor = .black.withAlphaComponent(0.85)
            label.drawsBackground = true
            label.textColor = .white
            addSubview(label,positioned:.above,relativeTo:nil)
            summary = label
        } else { summary?.removeFromSuperview(); summary = nil }
        needsLayout = true
        let next = tokens + [primary]
        guard next != ids else { return }
        for task in pending { task.cancel() }
        pending.removeAll()
        ids = next
        while images.count < next.count {
            let image = NSImageView(frame:.zero)
            image.imageScaling = .scaleProportionallyUpOrDown
            image.imageAlignment = .alignCenter
            image.imageFrameStyle = .none
            image.wantsLayer = true
            image.layer?.shadowOpacity = 0.45
            image.layer?.shadowRadius = 4
            image.layer?.shadowOffset = CGSize(width:0,height:-2)
            addSubview(image)
            images.append(image)
        }
        for (i,image) in images.enumerated() {
            image.isHidden = i >= next.count
            guard !image.isHidden else { image.image = nil; continue }

            let id = next[i]
            image.image = HearthstoneCardImageCache.shared.cached(cardID:id,size:"512x")
            guard load, image.image == nil else { continue }
            pending.append(Task { @MainActor [weak image] in
                let artwork = await HearthstoneCardImageCache.shared.load(cardID:id,size:"512x")
                guard !Task.isCancelled else { return }
                image?.image = artwork ?? NSImage(systemSymbolName:"photo",accessibilityDescription:nil)
            })
        }
    }
}
