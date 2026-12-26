import SwiftUI
import AppKit

extension ArenaScan {
    // Confirm a dropped frame before tearing down a visible overlay. A
    // recognized navigation event (including rewards) takes effect at once.
    func needsRetry(after previous:ArenaScan) -> Bool {
        if isRewards { return false }
        if stage == .idle { return !previous.anchors.isEmpty }
        return stage == .legendary && previous.stage != .legendary && ids.contains(nil)
    }

    func stabilized(after previous:ArenaScan, size:CGSize) -> ArenaScan {
        guard (stage == .legendary || stage == .redraft), previous.stage == stage, progress == previous.progress, !anchors.isEmpty,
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
        var layer = self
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
    private var scan = ArenaScan()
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

    func invalidate() { scanner = nil; key = "" }
    func hide() {
        if task != nil { task?.cancel(); task = nil; token = UUID() }
        panels.values.forEach { if $0.isVisible { $0.orderOut(nil) } }
        scan = ArenaScan()
        renderedMetrics = nil
        key = ""
    }
    func update(area:CGRect?,state:LiveSnapshot,catalog:[String:RefCard],locked:Bool) {
        guard let area else { hide(); return }
        store.reload()
        self.locked = locked
        let identity = state.session+"|"+(store.current?.id ?? "")+(state.drafting ? "|draft" : state.gameKey)
        if key != identity {
            hide()
            key = identity
            closed = false
        }
        if !state.drafting {
            let prefs = SettingsCenterBackend.shared
            guard !closed, state.isArenaRecapPhase, prefs.flag("decktrackerShowArena"),
                  prefs.flag("arenaShowCurrentSessionWidget"), prefs.flag("arenaShowCurrentSessionWidgetInGame",false)
            else { panels[1]?.orderOut(nil); return }
            showRecap(area,height:area.height-28,catalog:catalog,inGame:true)
            return
        }
        display(area,catalog:catalog)
        guard task == nil,Date().timeIntervalSince(last) > 0.75 else { return }
        if scanner == nil && !catalog.isEmpty { scanner = ArenaVision(catalog:catalog) }
        guard let scanner else { return }
        let expected = token
        DeckSelectOCR.requestPermissionIfNeeded()
        last = Date()
        let previous = scan
        task = Task { [weak self] in
            for attempt in 0...1 {
                guard !Task.isCancelled else { return }
                let value = await Task.detached(priority:.utility) {
                    guard let cg = await DeckSelectOCR.captureWindow() else { return ArenaScan() }
                    return scanner.read(cg)
                }.value
                guard let self,self.token == expected else { return }
                guard LiveOverlay.gameRect() == area else { hide(); return }
                if attempt == 0 && value.needsRetry(after:previous) { continue }
                task = nil
                scan = value.stabilized(after:previous,size:area.size)
                store.observe(scan)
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
            panel.level = .floating
            panel.hasShadow = false
            panel.animationBehavior = .none
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            let host = OverlayHost(rootView:view)
            host.sizingOptions = []
            panel.contentView = host
        } else if let host = panel.contentView as? NSHostingView<V> { host.rootView = view }
        panel.place(id == 0 ? "" : "arena.panel.\(id)",base:frame,in:lastArea ?? frame,pass:pass || locked)
        if id == 0 { panel.level = .init(rawValue:NSWindow.Level.floating.rawValue-1) }
        if !panel.isVisible {
            // Finish laying out the new content before reusing the window.
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            panel.orderFrontRegardless()
        }
    }
    private func deckTop(_ area:CGRect) -> CGFloat {
        let fullscreen = NSScreen.screens.contains { area.contains($0.frame.insetBy(dx:1,dy:1)) }
        let height = area.height - (fullscreen ? 0 : 28)
        return area.minY + height - 9
    }
    private func deckFrame(area:CGRect,w:CGFloat,h:CGFloat) -> CGRect {
        let baseX = area.maxX - w - area.height*0.052, baseY = deckTop(area) - h
        return CGRect(x:baseX,y:baseY,width:w,height:h)
    }
    private func recapFrame(area:CGRect,w:CGFloat,h:CGFloat) -> CGRect {
        CGRect(x:area.minX+area.width*0.74,y:deckTop(area)-h,width:w,height:h)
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
        show(1,frame:recapFrame(area:area,w:194*scale,h:h),view:view)
        panels[1]?.alphaValue = prefs.factor("arenaSessionWidgetOpacity") * prefs.factor("globalWidgetOpacity")
    }
    // Keep the season recap alongside hero choices, independent of the deck list.
    static func showsDraftRecap(stage:ArenaStage,ready:Bool,enabled:Bool,closed:Bool) -> Bool {
        enabled && !closed && !ready && stage != .discard && stage != .package
    }
    private func display(_ area:CGRect,catalog:[String:RefCard]) {
        lastArea = area
        var stage = scan.stage
        let book = store.book
        let run = store.current ?? DraftRun(id:"",season:book.season)
        if stage == .idle && book.editing { stage = .discard }
        // After the final pick, the arena "准备好" screen (wins/losses/开始) is still
        // the DRAFT scene with scan.stage idle and a complete 30-card deck. Keep showing
        // the scored deck tracker there too (until the run ends or a game starts).
        let readyAfterDraft = stage == .idle && !book.redrafting && !run.finished && run.cards.count >= 30
        let fullscreen = NSScreen.screens.contains { area.contains($0.frame.insetBy(dx:1,dy:1)) }
        let height = area.height - (fullscreen ? 0 : 28)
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
        if Self.showsDraftRecap(stage:stage,ready:readyAfterDraft,enabled:prefs.flag("arenaShowCurrentSessionWidget"),closed:closed) {
            showRecap(area,height:height,catalog:catalog,inGame:false)
        } else { panels[1]?.orderOut(nil) }
        let offered = ArenaMetricLayer.offer(scan,choices:book.choices).compactMap { $0 }
        let options = prefs.flag("arenaOocTrackerShowCurrentOptions") && [.pick,.legendary,.redraft].contains(stage)
            && offered.count == 3 ? offered : []
        if prefs.flag("arenaShowOocTracker") && stage != .hero && !package && (editing || (!run.finished && (!run.cards.isEmpty || !options.isEmpty))) {
            let visible = editing || book.redrafting || !prefs.flag("arenaOocTrackerImpactOnlyOnRedraft",false)
            let pick = visible && prefs.flag("arenaOocTrackerShowPickRate")
            let impact = visible && prefs.flag("arenaOocTrackerShowImpact")
            let w:CGFloat = (139 + (pick ? 45 : 0) + (impact ? 42 : 0))*scale
            let extra:CGFloat = options.isEmpty ? 0 : CGFloat(options.count)*22+32
            let rows = CGFloat(run.counts.count)
            let h = min(height-18,(rows*22+51+extra)*scale)
            let counts = run.counts.map { "\($0.key)=\($0.value)" }.sorted().joined(separator:",")
            let deckSig = "\(h)|\(IndependentStats.shared.revision)|\(pick)|\(impact)|\(options)|\(scale)|\(run.id)|\(run.heroClass)|\(counts)|\(display.score(run)?.description ?? "-")|\(editing)"
            // Reassigning NSHostingView.rootView every poll while a row has hover state
            // made other rows flash; only rebuild when the displayed deck data changed.
            if renderedDeckSig != deckSig || panels[2]?.isVisible != true {
                let view = ArenaDeckPanel(run:run,stats:display,catalog:catalog,options:options,pickColumn:pick,impactColumn:impact)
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
