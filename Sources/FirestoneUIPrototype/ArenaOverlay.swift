import SwiftUI
import AppKit

extension ArenaScan {
    // Confirm a dropped frame before tearing down a visible overlay. A
    // recognized navigation event (including rewards) takes effect at once.
    func needsRetry(after previous:ArenaScan) -> Bool {
        if isRewards || leftSelection { return false }
        if stage == .idle { return !previous.anchors.isEmpty }
        return stage == .legendary && previous.stage != .legendary && previous.stage != .package && ids.contains(nil)
    }

    // A click invalidates the card identities immediately. Keep only the
    // empty panel positions during the animation between ordinary picks.
    func afterPick() -> ArenaScan {
        guard stage == .pick, anchors.count == 3 else { return ArenaScan() }
        return ArenaScan(stage:.pick,anchors:anchors,ids:[nil,nil,nil],spacing:spacing)
    }

    // The first fast capture may still show the departing offer. A new
    // deck count or a different card is positive evidence of a new frame.
    func stillShows(_ old:ArenaScan) -> Bool {
        guard stage == .pick, old.stage == .pick, ids.count == 3, old.ids.count == 3 else { return false }
        if let count = deckCount, let prior = old.deckCount, count != prior { return false }
        return zip(ids,old.ids).allSatisfy { $0 == nil || $0 == $1 }
    }

    // The log cursor wakes the next pick independently of this watchdog.
    // Slow down only when all three ordinary cards are known.
    var recognitionDelay:TimeInterval {
        guard stage == .pick, ids.count == 3 else { return 0.75 }
        return ids.contains(nil) ? 0.55 : 2.0
    }

    func stabilized(after previous:ArenaScan, size:CGSize) -> ArenaScan {
        let samePick = stage == .pick && anchors == previous.anchors && spacing == previous.spacing &&
            (deckCount == previous.deckCount || deckCount == nil || previous.deckCount == nil) &&
            zip(ids,previous.ids).contains(where: { $0 != nil && $0 == $1 })
        let sameRedraft = stage == .redraft && progress != nil && progress == previous.progress
        if previous.stage == stage, samePick || sameRedraft,
           ids.count == 3, previous.ids.count == 3,
           zip(ids,previous.ids).allSatisfy({ $0 == nil || $1 == nil || $0 == $1 }) {
            var stable = self
            stable.ids = zip(ids,previous.ids).map { $0 ?? $1 }
            if samePick { stable.deckCount = deckCount ?? previous.deckCount }
            return stable
        }
        guard stage == .legendary, previous.stage == stage, progress == previous.progress, deckCount == previous.deckCount, !anchors.isEmpty,
              anchors.count == previous.anchors.count, ids.count == previous.ids.count,
              zip(ids,previous.ids).allSatisfy({ $0 == nil || $0 == $1 }),
              abs(spacing-previous.spacing)*size.width <= 4,
              zip(anchors,previous.anchors).allSatisfy({
                  abs($0.x-$1.x)*size.width <= 5 && abs($0.y-$1.y)*size.height <= 5
              }) else { return self }
        return previous
    }

    // Draft logs survive navigation to rewards and the lobby. Only a visible
    // offer can supply positions for the metrics, even if choices are cached.
    func metricLayer(for book: DraftBook) -> ArenaScan? {
        guard stage != .idle, stage != .discard, !anchors.isEmpty,
              anchors.count == ids.count else { return nil }
        // Only the geometry and offer affect the panel. OCR metadata belongs
        // to the ledger and must not invalidate a visible SwiftUI tree.
        var layer = ArenaScan(stage:stage,anchors:anchors,ids:ids,spacing:spacing)
        if stage == .pick && (book.redrafting || book.awaitingRedraft) {
            layer.stage = .redraft
        }
        return layer
    }
}

@MainActor
final class ArenaOverlay {
    private var panels = [Int:OverlayPanel]()
    private var scanner:ArenaVision?
    private var indexedMembers = Set<String>()
    private var scan = ArenaScan()
    private var scanCursor = -1
    private var scanSize = CGSize.zero
    private var departingPick:ArenaScan?
    private var missedPick = false
    private var renderedMetrics:ArenaMetricLayer?
    private var task:Task<Void,Never>?
    private var token = UUID()
    private var last = Date.distantPast
    private var closed = false
    private var key = ""
    private var locked = false
    private var lastArea: CGRect?
    private var deckDragMonitor: Any?
    private weak var dragging: OverlayPanel?
    private var renderedDeckSig = ""
    private var store:ArenaStore { .shared }

    init() {
        // SwiftUI gestures did not fire on this non-activating panel; handle the
        // window's left-mouse events directly (local monitor = events delivered to us).
        deckDragMonitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseDragged,.leftMouseUp]) { [weak self] event in
            self?.handleDeckDragEvent(event) ?? event
        }
    }
    private func handleDeckDragEvent(_ event:NSEvent) -> NSEvent? {
        if event.type == .leftMouseDown, let p = event.window as? OverlayPanel,
           (p === panels[2] || p === panels[1]), !event.modifierFlags.contains(.option) {
            dragging = p
        } else if let p = dragging {
            if event.type == .leftMouseDragged { p.dragDirectly(end:false); return nil }
            if event.type == .leftMouseUp { p.dragDirectly(end:true); dragging = nil }
        }
        return event
    }

    func invalidate() { scanner = nil; indexedMembers = []; key = "" }
    func hide() {
        if task != nil { task?.cancel(); task = nil; token = UUID() }
        panels.values.forEach { if $0.isVisible { $0.orderOut(nil) } }
        scan = ArenaScan()
        departingPick = nil
        missedPick = false
        scanCursor = -1
        renderedMetrics = nil
        key = ""
    }
    func update(area:CGRect?,state:LiveSnapshot,catalog:[String:RefCard],locked:Bool) {
        guard let area else { hide(); return }
        store.reload()
        self.locked = locked
        let identity = state.session+"|"+(store.current?.id ?? "")+(state.drafting ? "|draft" : state.gameKey)
        if key != identity {
            if !indexedMembers.isEmpty { invalidate() }
            hide()
            key = identity
            closed = false
        }
        if !state.drafting {
            let prefs = SettingsCenterBackend.shared
            guard !closed, state.isArenaRecapPhase, prefs.flag("decktrackerShowArena"),
                  prefs.flag("arenaShowCurrentSessionWidget"), prefs.flag("arenaShowCurrentSessionWidgetInGame",false)
            else { panels[1]?.orderOut(nil); return }
            showRecap(area,height:area.height-GameWindowLayout.titleHeight(for:area),catalog:catalog,inGame:true)
            return
        }
        if scanCursor != store.book.cursor && scan.stage == .pick {
            departingPick = scan
            scan = scan.afterPick()
            scanCursor = store.book.cursor
            missedPick = false
            last = .distantPast
        }
        display(area,catalog:catalog)
        guard task == nil else { return }
        // Allow one early refresh after a click, without polling OCR faster
        // throughout a draft or installing a global input monitor.
        let elapsed = Date().timeIntervalSince(last)
        let switching = scan.stage == .legendary || scan.stage == .package
        let clicked = switching && elapsed > 0.16 &&
            CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.leftMouseUp) < elapsed
        let changed = scanCursor != store.book.cursor || scanSize != area.size
        let delay = missedPick || store.book.opening != nil ? 0.75 : scan.recognitionDelay
        guard clicked || changed || elapsed > delay else { return }
        guard !catalog.isEmpty else { return }
        let members = Set(store.book.opening?.contents.values.flatMap { $0 } ?? [])
        let existing = members.isSubset(of:indexedMembers) ? scanner : nil
        let allMembers = indexedMembers.union(members)
        let expected = token
        DeckSelectOCR.requestPermissionIfNeeded()
        last = Date()
        let cursor = store.book.cursor
        let previous = scanCursor == cursor && scanSize == area.size ? scan : ArenaScan()
        let top = GameWindowLayout.titleHeight(for:area)/area.height
        let verifyOpening = store.book.opening != nil
        let redrafting = store.book.redrafting || store.book.awaitingRedraft
        task = Task { [weak self] in
            let scanner:ArenaVision
            if let existing { scanner = existing }
            else {
                scanner = await Task.detached(priority:.utility) {
                    ArenaVision(catalog:catalog,members:allMembers,supplemental:ZhCardIndex.shared.cards,art:ArenaDraftArt())
                }.value
                guard !Task.isCancelled, let self, self.token == expected else { return }
                self.scanner = scanner
                self.indexedMembers = allMembers
            }
            for attempt in 0...1 {
                guard !Task.isCancelled else { return }
                let value = await Task.detached(priority:.utility) {
                    guard let cg = await DeckSelectOCR.captureWindow(preferMemory:true) else { return ArenaScan() }
                    return scanner.read(cg,contentTop:top,redrafting:redrafting,verifyOpening:verifyOpening)
                }.value
                guard let self,self.token == expected else { return }
                guard let currentArea = LiveOverlay.gameRect() else { hide(); return }
                // A resize or pick while Vision was running invalidates that
                // capture. Do not tear down all windows or persist an old offer.
                guard currentArea == area, store.book.cursor == cursor else {
                    task = nil
                    last = .distantPast
                    return
                }
                if let old = departingPick, value.stillShows(old) {
                    if attempt == 0 {
                        try? await Task.sleep(nanoseconds:120_000_000)
                        continue
                    }
                    // Leave the slots blank until the next regular poll.
                    departingPick = nil
                    task = nil
                    return
                }
                if attempt == 0 && value.needsRetry(after:previous) { continue }
                departingPick = nil
                task = nil
                if !missedPick && previous.stage == .pick && value.stage == .idle && value.needsRetry(after:previous) {
                    missedPick = true
                    return
                }
                missedPick = false
                scanCursor = cursor
                scanSize = area.size
                scan = value.stabilized(after:previous,size:area.size)
                // A composite assembled from partial OCR is display-only.
                store.observe(value.stage == .pick ? value : scan)
                display(area,catalog:catalog)
                return
            }
        }
    }
    private func show<V:View>(_ id:Int,frame:CGRect,pass:Bool = false,view:V) {
        let panel = panels[id] ?? OverlayPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        if panels[id] == nil {
            panels[id] = panel
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = id == 0 ? .init(rawValue:NSWindow.Level.floating.rawValue-1) : .floating
            panel.hasShadow = false
            panel.animationBehavior = .none
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            let host = OverlayHost(rootView:view)
            host.sizingOptions = []
            panel.contentView = host
        } else if let host = panel.contentView as? NSHostingView<V> { host.rootView = view }
        let key = id == 1 ? recapKey : (id == 0 ? "" : "arena.panel.\(id)")
        panel.place(key,base:frame,in:lastArea ?? frame,pass:pass || locked,
                    opacity:id == 1 ? SettingsCenterBackend.shared.factor("arenaSessionWidgetOpacity") : 1)
        if !panel.isVisible {
            // Finish laying out the new content before reusing the window.
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            panel.orderFrontRegardless()
        }
    }
    private func deckTop(_ area:CGRect) -> CGFloat {
        let height = area.height - GameWindowLayout.trackerInset(for:area)
        return area.minY + height - 9
    }
    private func deckFrame(area:CGRect,w:CGFloat,h:CGFloat) -> CGRect {
        let baseX = area.maxX - w - area.height*0.052, baseY = deckTop(area) - h
        return CGRect(x:baseX,y:baseY,width:w,height:h)
    }
    // Previously saved offsets are relative to the old right-hand anchor.
    // Keep their coordinate system so an existing drag never gets applied twice.
    private var recapKey:String {
        OverlayPosition.shared.snapshot["arena.panel.1"] == nil ? "arena.recap" : "arena.panel.1"
    }
    static func recapFrame(area:CGRect,height:CGFloat,w:CGFloat,h:CGFloat,legacy:Bool) -> CGRect {
        let x = legacy ? area.minX + area.width * 0.74 : area.minX
        let inset = legacy ? 9 : min(height * 0.182,max(0,height - h))
        return CGRect(x:x,y:area.minY+height-inset-h,width:w,height:h)
    }
    private func showRecap(_ area:CGRect,height:CGFloat,catalog:[String:RefCard],inGame:Bool) {
        let prefs = SettingsCenterBackend.shared
        let book = store.book
        lastArea = area
        let scale = max(0.57,min(1.45,min(height/944,area.width*0.089/194))) * prefs.factor("arenaSessionWidgetScale") * prefs.factor("globalWidgetScale")
        let groups = prefs.flag(inGame ? "arenaSessionWidgetShowGroupInGame" : "arenaSessionWidgetShowGroup",!inGame)
        let recent = prefs.flag(inGame ? "arenaSessionWidgetShowMatchesInGame" : "arenaSessionWidgetShowMatches",!inGame)
        let desired: CGFloat = 113 + (groups ? 224 : 0) + (recent && !book.runs.isEmpty ? 123 : 0)
        let h = min(desired*scale,height-15)
        let view = ArenaRecap(inGame:inGame,book:book,catalog:catalog,close:{ [weak self] in self?.closed = true; self?.panels[1]?.orderOut(nil) })
            .frame(width:194,height:h/scale).scaleEffect(scale)
            .frame(width:194*scale,height:h)
        show(1,frame:Self.recapFrame(area:area,height:height,w:194*scale,h:h,legacy:recapKey == "arena.panel.1"),view:view)
    }
    // The recap belongs to the entire draft scene. OCR stages and the
    // availability of a complete deck only control the other panels.
    static func showsDraftRecap(enabled:Bool,closed:Bool) -> Bool {
        enabled && !closed
    }
    private func display(_ area:CGRect,catalog:[String:RefCard]) {
        lastArea = area
        var stage = scan.stage
        let book = store.book
        let run = store.current ?? DraftRun(id:"",season:book.season)
        if stage == .idle && !scan.isReady && book.editing { stage = .discard }
        let height = area.height - GameWindowLayout.trackerInset(for:area)
        let editing = stage == .discard
        let display = store.displayStats(run)
        let package = stage == .package
        let prefs = SettingsCenterBackend.shared
        if prefs.flag(stage == .hero ? "arenaShowHeroSelectionOverlay" : "arenaShowCardSelectionOverlay"), let layer = scan.metricLayer(for: book) {
            var metrics = ArenaMetricLayer(scan:layer,stats:display,run:run,choices:book.choices)
            metrics.metricScale = max(0.2,min(3,prefs.amount("arena-general::arenaDraftOverlayScale",50)/50))
            metrics.showHeroBar = prefs.flag("arenaShowHeroSelectionOverlay")
            let mouse = NSEvent.mouseLocation
            metrics.track(CGPoint(x:mouse.x-area.minX,y:area.maxY-mouse.y),size:area.size)
            if metrics != renderedMetrics || panels[0]?.isVisible != true || panels[0]?.frame != area {
                show(0,frame:area,pass:true,view:metrics)
                renderedMetrics = metrics
            }
        } else { panels[0]?.orderOut(nil) }
        let scale = min(1.35,max(0.54,height/922)) * prefs.factor("arenaOocTrackerScale") * prefs.factor("globalWidgetScale")
        if Self.showsDraftRecap(enabled:prefs.flag("arenaShowCurrentSessionWidget"),closed:closed) {
            showRecap(area,height:height,catalog:catalog,inGame:false)
        } else { panels[1]?.orderOut(nil) }
        let offered = ArenaMetricLayer.offer(scan,choices:book.choices)
        let opening = stage == .legendary || package ? book.opening : nil
        // Keep the lobby header stable if a scan misses the title for one frame.
        let ready = stage == .idle && (scan.isReady || scan.isRewards ||
            (!book.redrafting && (book.activeDeck == true || !run.cards.isEmpty)))
        let verifying = (book.activeDeck == true && !book.redrafting && run.cards.count != 30) ||
            (stage == .pick && (run.cards.isEmpty || (book.opening != nil && run.cards.count < 4))) ||
            (ready && (run.cards.count > 30 || book.opening?.hasEnteredPicks == true))
        var options = [String?]()
        if prefs.flag("arenaOocTrackerShowCurrentOptions") {
            if let opening, opening.leaders.count == 3 {
                options = opening.rows(for:run.heroClass)
            } else if [.pick,.legendary,.redraft].contains(stage), offered.count == 3 {
                options = offered
            }
        }
        if prefs.flag("arenaShowOocTracker") && stage != .hero && (editing || (!run.finished && (verifying || !run.cards.isEmpty || !options.isEmpty || (ready && store.current != nil)))) {
            let visible = editing || book.redrafting || !prefs.flag("arenaOocTrackerImpactOnlyOnRedraft",false)
            let pick = visible && prefs.flag("arenaOocTrackerShowPickRate")
            let impact = visible && prefs.flag("arenaOocTrackerShowImpact")
            let w:CGFloat = (139 + (pick ? 45 : 0) + (impact ? 42 : 0))*scale
            let extra:CGFloat = options.isEmpty ? 0 : CGFloat(options.count)*22+32
            let rows = CGFloat(run.counts.count)
            let h = min(height-18,(rows*22+51+extra)*scale)
            let counts = run.counts.map { "\($0.key)=\($0.value)" }.sorted().joined(separator:",")
            let deckSig = "\(ready)|\(verifying)|\(opening?.leaders ?? [])|\(h)|\(IndependentStats.shared.revision)|\(pick)|\(impact)|\(options)|\(scale)|\(run.id)|\(run.heroClass)|\(counts)|\(display.score(run)?.description ?? "-")|\(editing)|\(scan.editingCount ?? -1)"
            // Reassigning NSHostingView.rootView every poll while a row has hover state
            // made other rows flash; only rebuild when the displayed deck data changed.
            if renderedDeckSig != deckSig || panels[2]?.isVisible != true {
                let view = ArenaDeckPanel(run:run,stats:display,catalog:catalog,options:options,leaders:opening?.leaders ?? [],verifyingOpening:verifying,pickColumn:pick,impactColumn:impact,editingCount:editing ? scan.editingCount : nil,ready:ready)
                    .environment(\.trackerTheme,.arena)
                    .frame(width:w/scale,height:h/scale).scaleEffect(scale)
                    .frame(width:w,height:h)   // layout size must be the scaled size, or NSHostingView grows the window back
                show(2,frame:deckFrame(area:area,w:w,h:h),view:view)
                renderedDeckSig = deckSig
            } else if let p = panels[2] {
                p.place("arena.panel.2",base:deckFrame(area:area,w:w,h:h),in:area,pass:locked)
            }
        } else {
            panels[2]?.orderOut(nil)
            renderedDeckSig = ""
        }
    }
}
