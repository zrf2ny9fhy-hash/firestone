import SwiftUI
import AppKit

@MainActor
final class ArenaOverlay {
    private var panels = [Int:NSPanel]()
    private var scanner:ArenaVision?
    private var scan = ArenaScan()
    private var task:Task<Void,Never>?
    private var token = UUID()
    private var last = Date.distantPast
    private var closed = false
    private var key = ""
    private var locked = false
    private var store:ArenaStore { .shared }

    func invalidate() { scanner = nil; key = "" }
    func hide() {
        if task != nil { task?.cancel(); task = nil; token = UUID() }
        panels.values.forEach { if $0.isVisible { $0.orderOut(nil) } }
        scan = ArenaScan()
        key = ""
    }
    func update(area:CGRect?,state:LiveSnapshot,catalog:[String:RefCard],locked:Bool) {
        guard let area else { hide(); return }
        store.reload()
        self.locked = locked
        let identity = state.session+"|"+(store.current?.id ?? "")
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
        task = Task { [weak self] in
            let value = await Task.detached(priority:.utility) {
                guard let cg = await DeckSelectOCR.captureWindow() else { return ArenaScan() }
                return scanner.read(cg)
            }.value
            guard let self,self.token == expected else { return }
            task = nil
            guard LiveOverlay.gameRect() == area else { hide(); return }
            store.observe(value)
            scan = value
            display(area,catalog:catalog)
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
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            let host = NSHostingView(rootView:view)
            host.sizingOptions = []
            panel.contentView = host
        } else if let host = panel.contentView as? NSHostingView<V> { host.rootView = view }
        panel.ignoresMouseEvents = pass || locked
        if panel.frame != frame { panel.setFrame(frame,display:true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }
    private func display(_ area:CGRect,catalog:[String:RefCard]) {
        var stage = scan.stage
        let book = store.book
        let run = store.current ?? DraftRun(id:"",season:book.season)
        // An authoritative snapshot or an explicit prompt wins over the loss count.
        if stage == .idle && book.editing { stage = .discard }
        if stage == .pick && (book.redrafting || book.awaitingRedraft) { stage = .redraft }
        let hasOffer = !run.hero.isEmpty && run.cards.count < 30 && !run.finished
        if stage == .idle && (hasOffer || book.choices.count == 3 || (book.redrafting && book.replacements.count < 5 && run.cards.count >= 30)) {
            stage = book.redrafting ? .redraft : .pick
        }
        let visible = stage != .idle || (!run.cards.isEmpty && run.cards.count < 30 && !run.finished)
        guard visible else { panels.values.forEach { $0.orderOut(nil) }; return }
        let fullscreen = NSScreen.screens.contains { area.contains($0.frame.insetBy(dx:1,dy:1)) }
        let height = area.height - (fullscreen ? 0 : 28)
        let top = area.minY+height-9
        let editing = stage == .discard
        let package = stage == .package
        if stage == .hero || stage == .legendary || stage == .pick || stage == .redraft || package {
            var layer = scan
            if layer.stage == .idle {
                layer.stage = stage
                layer.spacing = height*0.267/area.width
                layer.anchors = [-1.0,0.0,1.0].map { CGPoint(x:0.5+($0*0.267-0.135)*height/area.width,y:0.69) }
                layer.ids = [nil,nil,nil]
            }
            layer.stage = stage
            show(0,frame:area,pass:true,view:ArenaMetricLayer(scan:layer,stats:store.stats,run:run,choices:book.choices))
        } else { panels[0]?.orderOut(nil) }
        // At 2x backing scale the supplied panels are 303px, 311px and 481px wide.
        let scale = min(0.80,max(0.64,height/1082))
        if stage != .hero && !closed && !editing && !package {
            let h = min(425*scale,height-15)
            let view = ArenaRecap(book:book,catalog:catalog,close:{ [weak self] in self?.closed = true; self?.panels[1]?.orderOut(nil) })
                .frame(width:194,height:h/scale).scaleEffect(scale)
            show(1,frame:CGRect(x:area.minX+8,y:top-h,width:194*scale,height:h),view:view)
        } else { panels[1]?.orderOut(nil) }
        if stage != .hero && !package && (editing || !run.cards.isEmpty) {
            let w:CGFloat = (editing ? 300 : 196)*scale
            let h = min(height-18,(CGFloat(max(1,run.counts.count))*(editing ? 20 : 22)+46)*scale)
            let view = ArenaDeckPanel(run:run,stats:store.stats,catalog:catalog,discard:editing)
                .frame(width:w/scale,height:h/scale).scaleEffect(scale)
            show(2,frame:CGRect(x:area.maxX-w-9,y:top-h,width:w,height:h),view:view)
        } else { panels[2]?.orderOut(nil) }
    }
}
