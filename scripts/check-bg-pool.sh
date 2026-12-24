#!/bin/bash
# Offscreen AppKit regression test for the Battlegrounds pool and preview.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ln -s "$bin/FirestoneUIPrototype_FirestoneUIPrototype.bundle" "$tmp/"
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" > "$tmp/objects"
cat > "$tmp/Test.swift" <<'SWIFT'
import AppKit
import SwiftUI
@testable import FirestoneUIPrototype

@main @MainActor struct PoolCheck {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      await check()
      exit(0)
    }
    app.run()
  }
  static func check() async {
    let settings = SettingsCenterBackend.shared
    settings.bools["lockWidgetPositions"] = false
    settings.bools["bgsMinionsListKeepInBounds"] = true
    settings.bools["bgsEnableTurnNumbertOverlay"] = true
    let key = "bg.qa-\(UUID().uuidString).pool"
    defer { OverlayPosition.shared.reset(key) }
    let lib = ReferenceLibraryBackend()
    await lib.loadIfNeeded()
    let area = CGRect(x:-3000,y:100,width:1280,height:850)
    let base = CGRect(x:-2100,y:200,width:214,height:650)
    let p = OverlayPanel(contentRect:base,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    p.isReleasedWhenClosed = false
    defer { p.close() }
    var layout = BGPoolLayout()
    func view(_ turn:Int) -> some View {
      BGPool(store:BGStore.shared,browsing:true,turn:turn,races:["Pirates","Undead","Beasts","Demons","Mechs"],currentTier:5,layoutChanged:{ layout = $0 })
        .environmentObject(lib).hudWidth(BGPool.designWidth)
    }
    let host = OverlayHost(rootView:view(9))
    host.sizingOptions = []
    p.contentView = host
    func place(_ rect:CGRect, pass:Bool = false) {
      p.place(key,base:rect,in:area,pass:pass,dragHeaderRatio:BGPool.dragHeaderRatio)
    }
    place(base)
    p.orderBack(nil)
    try? await Task.sleep(for:.milliseconds(700))
    func hover(_ frame:CGRect) {
      let scale = frame.width/BGPool.designWidth
      let visible = layout.rows.filter { layout.viewport.contains($0.rect) }
      precondition(visible.count > 5, "no visible rows")
      for row in visible {
        for x in [10.0, 106, 180, 192] {
          let mouse = CGPoint(x:frame.minX+x*scale,y:frame.maxY-row.rect.midY*scale)
          precondition(layout.card(at:mouse,in:frame) == row.id, "wrong hit at x=\(x)")
          let detail = BGMinionDetailPair(id:row.id,library:lib,showGolden:false)
          precondition(detail.width == 224 && detail.goldenURL == nil && (detail.official != nil || detail.card != nil))
          let tip = layout.previewFrame(width:detail.width,anchor:frame,mouse:mouse,area:area,zoom:1)
          precondition(!tip.intersects(frame) && area.contains(tip))
        }
      }
      precondition(layout.card(at:CGPoint(x:frame.midX,y:frame.maxY-12),in:frame) == nil)
      print("PASS",visible.count,"visible rows, art and names at scale",scale)
    }
    hover(p.frame)
    let gold = lib.bgOfficial.first { $0.value.kind == 4 && BGTavernCard.imageURL($0.value.gold) != nil }!
    let pair = BGMinionDetailPair(id:gold.key,library:lib,showGolden:true)
    precondition(pair.width == 452)
    let spell = BGMinionDetailPair(id:lib.bgSpells.first!.id,library:lib,showGolden:true)
    precondition(spell.width == 224 && spell.official?.kind == 42)
    print("PASS golden toggle and spell fallback")
    func scroll(_ v:NSView) -> NSScrollView? {
      if let s = v as? NSScrollView { return s }
      return v.subviews.compactMap { scroll($0) }.first
    }
    if let sv = scroll(host), let doc = sv.documentView, doc.frame.height > sv.bounds.height {
      let old = layout
      sv.contentView.scroll(to:CGPoint(x:0,y:min(114,doc.frame.height-sv.contentView.frame.height)))
      sv.reflectScrolledClipView(sv.contentView)
      try? await Task.sleep(for:.milliseconds(300))
      let changed = (120...620).contains { y in
        let pt = CGPoint(x:p.frame.midX,y:p.frame.maxY-CGFloat(y))
        guard let a = old.card(at:pt,in:p.frame), let b = layout.card(at:pt,in:p.frame) else { return false }
        return a != b
      }
      precondition(changed, "scroll did not update hover")
      hover(p.frame)
      print("PASS scroll")
    } else { preconditionFailure("Expected scrollable pool") }
    func send(_ type:NSEvent.EventType, _ point:CGPoint, count:Int = 1, option:Bool = false) {
      let e = NSEvent.mouseEvent(with:type,location:p.convertPoint(fromScreen:point),
        modifierFlags:option ? [.option] : [],timestamp:ProcessInfo.processInfo.systemUptime,
        windowNumber:p.windowNumber,context:nil,eventNumber:1,clickCount:count,pressure:1)!
      p.sendEvent(e)
    }
    do {
      let id = layout.rows.first(where:{layout.viewport.contains($0.rect)})!.id
      let tip = BGMinionDetailPair(id:id,library:lib,showGolden:false)
      let rect = layout.previewFrame(width:tip.width,anchor:p.frame,mouse:CGPoint(x:p.frame.minX+10,y:p.frame.midY),area:area,zoom:1)
      let win = OverlayPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
      win.isReleasedWhenClosed = false
      let face = OverlayHost(rootView:tip.id(id).hudWidth(tip.width))
      face.sizingOptions = []
      win.isOpaque = false
      win.backgroundColor = .clear
      win.contentView = face
      win.place("",base:rect,in:area,pass:true)
      win.orderBack(nil)
      precondition(win.ignoresMouseEvents && !win.isKeyWindow)
      win.close()
    }
    let start = CGPoint(x:p.frame.midX,y:p.frame.maxY-10)
    let end = CGPoint(x:start.x-220,y:start.y+38)
    send(.leftMouseDown,start)
    precondition(p.moving)
    send(.leftMouseDragged,CGPoint(x:start.x-60,y:start.y+5))
    host.rootView = view(10)
    place(base)
    precondition(p.frame.minX == base.minX-60)
    send(.leftMouseDragged,end)
    send(.leftMouseUp,end)
    place(base)
    precondition(!p.moving && p.frame.origin == base.offsetBy(dx:-220,dy:38).origin)
    let saved = OverlayPosition(defaults:.standard).delta(key,in:area.size)
    precondition(abs(saved.x+220)<0.01 && abs(saved.y-38)<0.01)
    print("PASS header drag, refresh, new turn and position reload")
    let tab = CGPoint(x:p.frame.midX,y:p.frame.maxY-34)
    send(.leftMouseDown,tab)
    precondition(!p.moving)
    send(.leftMouseUp,tab)
    try? await Task.sleep(for:.milliseconds(350))
    precondition(p.frame.minX == base.minX-220)
    settings.bools["lockWidgetPositions"] = true
    send(.leftMouseDown,end)
    precondition(!p.moving)
    send(.leftMouseUp,end)
    settings.bools["lockWidgetPositions"] = false
    send(.leftMouseDown,end,count:2)
    send(.leftMouseUp,end,count:2)
    precondition(p.frame == base && OverlayPosition.shared.snapshot[key] == nil)
    print("PASS tab, lock and double-click reset")
    settings.bools["bgsEnableTurnNumbertOverlay"] = false
    host.rootView = view(0)
    for factor in [0.65,1.0,1.22] {
      let scaled = CGRect(x:base.minX,y:base.minY,width:base.width*factor,height:base.height*factor)
      place(scaled)
      try? await Task.sleep(for:.milliseconds(150))
      hover(p.frame)
      let pt = CGPoint(x:p.frame.maxX-9,y:p.frame.maxY-16*factor)
      send(.leftMouseDown,pt)
      precondition(p.moving)
      send(.leftMouseUp,CGPoint(x:area.maxX+100,y:area.maxY+100))
      precondition(p.frame.maxX<=area.maxX && p.frame.maxY<=area.maxY)
      OverlayPosition.shared.reset(key)
    }
    place(base)
    try? await Task.sleep(for:.milliseconds(250))
    send(.leftMouseDown,tab,option:true)
    precondition(p.moving)
    send(.leftMouseUp,tab,option:true)
    place(base,pass:true)
    precondition(p.ignoresMouseEvents)
    print("PASS zoom, clamping, hidden turn, Option drag and click-through")
  }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check
