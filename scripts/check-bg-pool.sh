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
    let rules = TavernRelations.shared
    let buddies = lib.minions.filter { rules.buddies.contains($0.id) }
    precondition(!buddies.isEmpty && buddies.allSatisfy { !$0.id.hasSuffix("_G") && !$0.isBaconPool })
    let links = rules.tribes.filter { lib.bgOfficial[$0.key]?.kind == 44 }
    precondition(!links.isEmpty)
    for (id,races) in links {
      for tribe in BGStore.tribes {
        let expected = races.map(BGStore.tribe).contains(tribe)
        precondition(rules.matchesTribe(id,tribe:tribe,isDuos:true) == expected)
        precondition(rules.matchesTribe(id,tribe:tribe,isDuos:false) == (expected && !rules.duos.contains(id)))
      }
    }
    print("PASS",buddies.count,"base buddies and",links.count,"linked trinkets, solos and duos")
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
        precondition(abs(row.rect.width-layout.viewport.width)<1,"card row narrower than header")
        for x in [10.0, 106, 180, 192, BGPool.designWidth-1] {
          let mouse = CGPoint(x:frame.minX+x*scale,y:frame.maxY-row.rect.midY*scale)
          precondition(layout.card(at:mouse,in:frame) == row.id, "wrong hit at x=\(x)")
          let detail = BGMinionDetailPair(id:row.id,library:lib,showGolden:false)
          precondition(detail.width == 224 && detail.goldenURL == nil && detail.normalURL == BGTavernCard.imageURL(lib.bgOfficial[row.id]?.normal))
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
    precondition(spell.width == 224 && spell.goldenURL == nil)
    print("PASS golden toggle and spell preview")
    let warped = ["BG34_Giant_001","BG34_PreMadeChamp_004","BG37_170"]
    precondition(BGTavernCard.localizedFace("../unknown") == nil)
    for id in warped {
      let source = BGMinionDetailPair(entry:nil,showGolden:false,id:id)
      precondition(source.normalURL?.host == "static.firestoneapp.com" &&
                   source.normalURL?.path == "/cards/bgs/zhCN/256/" + id + ".png")
    }
    func scroll(_ v:NSView) -> NSScrollView? {
      if let s = v as? NSScrollView { return s }
      return v.subviews.compactMap { scroll($0) }.first
    }
    if let sv = scroll(host), let doc = sv.documentView, doc.frame.height > sv.bounds.height {
      sv.scrollerStyle = .legacy
      try? await Task.sleep(for:.milliseconds(100))
      precondition(abs(sv.bounds.width-sv.contentSize.width)<1,"reserved scroll gutter")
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
    func checkSiblings() async {
      let counterBase = CGRect(x:-2370,y:735,width:139,height:53)
      let tribeBase = CGRect(x:-2370,y:560,width:146,height:94)
      let counter = OverlayPanel(contentRect:counterBase,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
      let tribes = OverlayPanel(contentRect:tribeBase,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
      var toggled = 0
      let row = BGCounterItem(id:"spell",name:"酒馆法术",value:"2",icon:"scroll.fill")
      counter.contentView = OverlayHost(rootView:BGCounterWidget(rows:[row],folded:false) { toggled += 1 }.hudWidth(139))
      tribes.contentView = OverlayHost(rootView:BGTribeCluster(tribes:["Mechs","Murlocs","Beasts","Undead","Pirates"]).hudWidth(146))
      let cKey = key + "-counter", tKey = key + "-tribes"
      defer {
        for k in [cKey,tKey] { OverlayPosition.shared.reset(k) }
        counter.close()
        tribes.close()
      }
      func placeAll() {
        place(base)
        counter.place(cKey,base:counterBase,in:area,pass:false,dragHeaderRatio:BGCounterWidget.dragHeaderRatio,dragTrailingRatio:BGCounterWidget.foldRatio)
        tribes.place(tKey,base:tribeBase,in:area,pass:false,freeMove:true)
      }
      placeAll()
      for win in [counter,tribes] {
        win.isReleasedWhenClosed = false
        win.orderBack(nil)
      }
      try? await Task.sleep(for:.milliseconds(160))
      func perform(_ win:OverlayPanel, x:CGFloat, y:CGFloat, dx:CGFloat = 0, dy:CGFloat = 0, count:Int = 1) {
        let a = CGPoint(x:win.frame.minX+x,y:win.frame.maxY-y)
        let b = CGPoint(x:a.x+dx,y:a.y+dy)
        func event(_ type:NSEvent.EventType, _ point:CGPoint) {
          win.sendEvent(NSEvent.mouseEvent(with:type,location:win.convertPoint(fromScreen:point),modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,
            eventNumber:1,clickCount:count,pressure:1)!)
        }
        event(.leftMouseDown,a)
        if dx != 0 || dy != 0 { precondition(win.moving); event(.leftMouseDragged,b) }
        event(.leftMouseUp,b)
        placeAll()
      }
      perform(counter,x:65,y:12,dx:-160,dy:20)
      let movedC = counterBase.offsetBy(dx:-160,dy:20)
      precondition(counter.frame == movedC && tribes.frame == tribeBase && p.frame == base && toggled == 0)
      perform(tribes,x:70,y:36,dx:-230,dy:-45)
      let movedT = tribeBase.offsetBy(dx:-230,dy:-45)
      precondition(counter.frame == movedC && tribes.frame == movedT && p.frame == base)
      perform(p,x:45,y:9,dx:-50,dy:5)
      precondition(counter.frame == movedC && tribes.frame == movedT && p.frame == base.offsetBy(dx:-50,dy:5))
      let saved = OverlayPosition(defaults:.standard)
      for k in [key,cKey,tKey] { precondition(saved.snapshot[k] != nil) }
      perform(counter,x:126,y:11)
      try? await Task.sleep(for:.milliseconds(100))
      precondition(toggled == 1 && counter.frame == movedC)
      perform(tribes,x:75,y:28,count:2)
      precondition(counter.frame == movedC && tribes.frame == tribeBase && p.frame != base)
      perform(counter,x:56,y:8,count:2)
      precondition(counter.frame == counterBase && tribes.frame == tribeBase && p.frame != base)
      perform(p,x:60,y:8,count:2)
      precondition(p.frame == base && toggled == 1)
      print("PASS independent counters, tribes and pool, offsets, fold control and individual resets")
    }
    await checkSiblings()
    if ProcessInfo.processInfo.environment["CHECK_BG_CDN"] == "1" {
      let id = "BG28_300"
      let tip = BGMinionDetailPair(id:id,library:lib,showGolden:false)
      let rect = CGRect(x:-2590,y:400,width:224,height:296)
      let win = OverlayPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
      win.isReleasedWhenClosed = false
      let face = OverlayHost(rootView:tip.hudWidth(tip.width))
      face.sizingOptions = []
      win.isOpaque = false
      win.backgroundColor = .clear
      win.contentView = face
      win.place("",base:rect,in:area,pass:true)
      win.orderBack(nil)
      func hasVisiblePixels() -> Bool {
        face.layoutSubtreeIfNeeded()
        let bitmap = face.bitmapImageRepForCachingDisplay(in:face.bounds)!
        face.cacheDisplay(in:face.bounds,to:bitmap)
        return stride(from:0,to:bitmap.pixelsWide,by:16).contains { x in
          stride(from:0,to:bitmap.pixelsHigh,by:16).contains { y in (bitmap.colorAt(x:x,y:y)?.alphaComponent ?? 0) > 0.1 }
        }
      }
      precondition(!hasVisiblePixels())
      let url = tip.normalURL!
      let layout = BGPoolLayout(viewport:rect,rows:[.init(id:id,rect:rect)])
      BGCardFaces.shared.warm(layout,catalog:lib.bgOfficial,golden:false)
      let image = await BGCardFaces.shared.load(url)
      precondition(image != nil && image === BGCardFaces.shared.cached(url))
      try? await Task.sleep(for:.milliseconds(200))
      precondition(hasVisiblePixels())
      face.rootView = BGMinionDetailPair(entry:nil,showGolden:false).hudWidth(224)
      try? await Task.sleep(for:.milliseconds(80))
      precondition(!hasVisiblePixels())
      face.rootView = tip.hudWidth(tip.width)
      try? await Task.sleep(for:.milliseconds(25))
      precondition(hasVisiblePixels())
      print("PASS first-frame transparency, official zhCN face, missing image and warm cache")
      for id in warped {
        let url = BGTavernCard.localizedFace(id)!
        let face = await BGCardFaces.shared.load(url)
        precondition(face != nil && face === BGCardFaces.shared.cached(url))
      }
      print("PASS zhCN full card fallback for timewarped minions")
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
