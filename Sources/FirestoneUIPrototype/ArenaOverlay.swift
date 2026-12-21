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
        guard (stage == .legendary || stage == .redraft), previous.stage == stage, !anchors.isEmpty,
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
    private var panels = [Int:NSPanel]()
    private var scanner:ArenaVision?
    private var scan = ArenaScan()
    private var renderedMetrics:ArenaMetricLayer?
    private var task:Task<Void,Never>?
    private var token = UUID()
    private var last = Date.distantPast
    private var closed = false
    private var key = ""
    private var locked = false
    /// Right-side scored deck tracker: user drag offset from its default position.
    /// Shared across the draft -> ready -> back-to-draft screens of the same run.
    private var deckOffset = CGSize.zero
    private var deckDragStartOffset = CGSize.zero
    private var deckDragMouseStart: CGPoint?
    private var deckIdentity = ""
    private var lastArea: CGRect?
    private var lastCatalog: [String:RefCard] = [:]
    private var deckDragMonitor: Any?
    private var draggingDeck = false
    private var recapOffset = CGSize.zero
    private var recapDragStartOffset = CGSize.zero
    private var recapDragMouseStart: CGPoint?
    private var draggingRecap = false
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
        switch event.type {
        case .leftMouseDown:
            if let p = panels[2], event.window === p {
                draggingDeck = true
                beginDeckDrag()
            } else if let p = panels[1], event.window === p {
                draggingRecap = true
                recapDragStartOffset = recapOffset
                recapDragMouseStart = NSEvent.mouseLocation
            }
            return event
        case .leftMouseDragged:
            if draggingDeck { moveDeckDrag(); return nil }
            if draggingRecap { moveRecapDrag(); return nil }
            return event
        case .leftMouseUp:
            if draggingDeck { draggingDeck = false; endDeckDrag(); return event }
            if draggingRecap { draggingRecap = false; recapDragMouseStart = nil; return event }
            return event
        default:
            return event
        }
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
        let identity = state.session+"|"+(store.current?.id ?? "")
        if deckIdentity != identity { deckIdentity = identity; deckOffset = .zero; recapOffset = .zero }
        if key != identity {
            hide()
            key = identity
            closed = false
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
        let panel = panels[id] ?? NSPanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        if panels[id] == nil {
            panels[id] = panel
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.hasShadow = false
            panel.animationBehavior = .none
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            let host = NSHostingView(rootView:view)
            host.sizingOptions = []
            panel.contentView = host
        } else if let host = panel.contentView as? NSHostingView<V> { host.rootView = view }
        panel.ignoresMouseEvents = pass || locked
        if panel.frame != frame { panel.setFrame(frame,display:true) }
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
        // Default sits 40pt left of the previous flush-right position; drag offset adds on top.
        let baseX = area.maxX - w - 9 - 40, baseY = deckTop(area) - h
        let loX = area.minX + 4, hiX = max(loX, area.maxX - w - 4)
        let loY = area.minY + 4, hiY = max(loY, area.maxY - h - 4)
        let x = min(max(loX, baseX + deckOffset.width), hiX)
        let y = min(max(loY, baseY + deckOffset.height), hiY)
        return CGRect(x:x,y:y,width:w,height:h)
    }
    private func recapFrame(area:CGRect,w:CGFloat,h:CGFloat) -> CGRect {
        let baseX = area.minX + 8, baseY = deckTop(area) - h
        let loX = area.minX + 4, hiX = max(loX, area.maxX - w - 4)
        let loY = area.minY + 4, hiY = max(loY, area.maxY - h - 4)
        let x = min(max(loX, baseX + recapOffset.width), hiX)
        let y = min(max(loY, baseY + recapOffset.height), hiY)
        return CGRect(x:x,y:y,width:w,height:h)
    }
    private func moveRecapDrag() {
        guard let start = recapDragMouseStart else { return }
        let m = NSEvent.mouseLocation
        recapOffset = CGSize(width: recapDragStartOffset.width + m.x - start.x,
                             height: recapDragStartOffset.height + m.y - start.y)
        guard let area = lastArea, let p = panels[1] else { return }
        let f = recapFrame(area:area,w:p.frame.width,h:p.frame.height)
        if p.frame != f { p.setFrame(f,display:true) }
    }
    private func beginDeckDrag() {
        deckDragStartOffset = deckOffset
        deckDragMouseStart = NSEvent.mouseLocation
    }
    private func moveDeckDrag() {
        guard let start = deckDragMouseStart else { return }
        let m = NSEvent.mouseLocation
        deckOffset = CGSize(width: deckDragStartOffset.width + m.x - start.x,
                            height: deckDragStartOffset.height + m.y - start.y)
        guard let area = lastArea, let p = panels[2] else { return }
        let f = deckFrame(area:area,w:p.frame.width,h:p.frame.height)
        if p.frame != f { p.setFrame(f,display:true) }
    }
    private func endDeckDrag() { deckDragMouseStart = nil }
    private func display(_ area:CGRect,catalog:[String:RefCard]) {
        lastArea = area; lastCatalog = catalog
        var stage = scan.stage
        let book = store.book
        let run = store.current ?? DraftRun(id:"",season:book.season)
        if stage == .idle && book.editing { stage = .discard }
        // The recap and deck may remain visible outside the choice screen.
        let drafting = !run.finished && run.cards.count < 30 && (!run.hero.isEmpty || !run.cards.isEmpty)
        // After the final pick, the arena "准备好" screen (wins/losses/开始) is still
        // the DRAFT scene with scan.stage idle and a complete 30-card deck. Keep showing
        // the scored deck tracker there too (until the run ends or a game starts).
        let readyAfterDraft = stage == .idle && !book.redrafting && !run.finished && run.cards.count >= 30
        let visible = stage != .idle || drafting || book.choices.count == 3 ||
            (book.redrafting && book.replacements.count < 5 && run.cards.count >= 30) ||
            readyAfterDraft
        guard visible else { panels.values.forEach { $0.orderOut(nil) }; return }
        let fullscreen = NSScreen.screens.contains { area.contains($0.frame.insetBy(dx:1,dy:1)) }
        let height = area.height - (fullscreen ? 0 : 28)
        let top = area.minY+height-9
        let editing = stage == .discard
        let package = stage == .package
        if let layer = scan.metricLayer(for: book) {
            let metrics = ArenaMetricLayer(scan:layer,stats:store.stats,run:run,choices:book.choices)
            if metrics != renderedMetrics || panels[0]?.isVisible != true || panels[0]?.frame != area {
                show(0,frame:area,pass:true,view:metrics)
                renderedMetrics = metrics
            }
        } else { panels[0]?.orderOut(nil) }
        // At 2x backing scale the supplied panels are 303px, 311px and 481px wide.
        let scale = min(0.80,max(0.64,height/1082))
        if stage != .hero && !closed && !editing && !package && !readyAfterDraft {
            let h = min(425*scale,height-15)
            let view = ArenaRecap(book:book,catalog:catalog,close:{ [weak self] in self?.closed = true; self?.panels[1]?.orderOut(nil) })
                .frame(width:194,height:h/scale).scaleEffect(scale)
                .frame(width:194*scale,height:h)
            show(1,frame:recapFrame(area:area,w:194*scale,h:h),view:view)
        } else { panels[1]?.orderOut(nil) }
        if stage != .hero && !package && (editing || !run.cards.isEmpty) {
            let w:CGFloat = (editing ? 300 : 196)*scale
            let h = min(height-18,(CGFloat(max(1,run.counts.count))*(editing ? 20 : 22)+46)*scale)
            let counts = run.counts.map { "\($0.key)=\($0.value)" }.sorted().joined(separator:",")
            let deckSig = "\(run.id)|\(run.heroClass)|\(counts)|\(store.stats.score(run)?.description ?? "-")|\(editing)"
            // Reassigning NSHostingView.rootView every poll while a row has hover state
            // made other rows flash; only rebuild when the displayed deck data changed.
            if editing || renderedDeckSig != deckSig || panels[2]?.isVisible != true {
                let view = ArenaDeckPanel(run:run,stats:store.stats,catalog:catalog,discard:editing)
                    .frame(width:w/scale,height:h/scale).scaleEffect(scale)
                    .frame(width:w,height:h)   // layout size must be the scaled size, or NSHostingView grows the window back
                show(2,frame:deckFrame(area:area,w:w,h:h),view:view)
                renderedDeckSig = deckSig
            } else if let p = panels[2], p.frame != deckFrame(area:area,w:w,h:h) {
                p.setFrame(deckFrame(area:area,w:w,h:h),display:true)
            }
        } else {
            panels[2]?.orderOut(nil)
            renderedDeckSig = ""
        }
    }
}
