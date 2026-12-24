#!/bin/bash
# Dispatch only within the test app. Requires a macOS desktop session.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ln -s "$bin/FirestoneUIPrototype_FirestoneUIPrototype.bundle" "$tmp/"
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" > "$tmp/objects"
cat > "$tmp/Test.swift" <<'SWIFT'
import SwiftUI
import AppKit
@testable import FirestoneUIPrototype

@main @MainActor struct Test {
 static func main() {
   let app = NSApplication.shared
   app.setActivationPolicy(.accessory)
   Task { @MainActor in
     await check()
     exit(0)
   }
   app.run()
 }
 static func wait(_ ms:Int = 240) async { try? await Task.sleep(for:.milliseconds(ms)) }
 static func click(_ w:NSWindow,x:CGFloat,top:CGFloat) {
   let y = w.contentView!.frame.height - top
   for t in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
      let e=NSEvent.mouseEvent(with:t,location:NSPoint(x:x,y:y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:w.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:t == .leftMouseDown ? 1 : 0)!
      NSApp.sendEvent(e)
   }
 }
 static func check() async {
   FSFonts.registerAll()
   let win = NSWindow(contentRect:NSRect(x:30,y:100,width:900,height:450),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
   win.title = "Firestone"
   win.titleVisibility = .hidden
   win.titlebarAppearsTransparent = true
   win.isReleasedWhenClosed = false
   let lib = ReferenceLibraryBackend()
   let meta = ConstructedMetaBackend()
   let replays = ReplaysBackend()
   let store = PrototypeStore()
   store.openSettings = { SettingsWindow.show(lib,meta,replays) }
   for scale:CGFloat in [1,0.75] {
     let width = 900 * scale
     win.setContentSize(NSSize(width:width,height:450))
     let host = NSHostingView(rootView:DesktopZoom {
       GeometryReader { geo in
       VStack(spacing:0) {
         FirestoneToolbar { store.select(section:.general) }
         Spacer()
       }.frame(width:900,height:geo.size.height/scale,alignment:.topLeading).scaleEffect(scale,anchor:.topLeading)
       }
     })
     host.sizingOptions = []
     win.contentView = host
     win.makeKeyAndOrderFront(nil)
     await wait(380)
     let inset = win.frame.height-win.contentLayoutRect.height
     for i in [2,2,0,1,3,4,5] {
       let tool = FirestoneToolbar.Tool.allCases[i]
       let x = width - (27.5+38*CGFloat(5-i))*scale
       let y = inset + 16.5*scale
       var verified = false
       for attempt in 1...3 {
       // Transient popovers dismiss when the test application loses focus.
       if !NSApp.isActive { NSApp.activate(ignoringOtherApps:true); win.makeKeyAndOrderFront(nil); await wait(200) }
       let prior = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
       click(win,x:x,top:y)
       await wait(tool == .gear ? 450 : 200)
       if tool == .gear {
         guard let w = SettingsWindow.window, w.isVisible, !w.isMiniaturized else {
           if !NSApp.isActive && attempt < 3 { continue }
           print("FAIL gear",scale,x,y,inset,host.frame);exit(1)
         }
         w.close()
       } else {
         guard let popup = NSApp.windows.first(where: { $0.isVisible && !prior.contains($0.windowNumber) && $0.frame.width >= 300 && $0.frame.width < 420 }) else {
           if !NSApp.isActive && attempt < 3 { continue }
           print("FAIL",scale,tool,x,y,NSApp.isActive,win.isKeyWindow,NSApp.windows.filter(\.isVisible).map{$0.frame.size});exit(1)
         }
         click(win,x:30,top:200)
         await wait(700)
         if popup.isVisible { popup.close() }
       }
       verified = true
       break
       }
       precondition(verified)
       print("PASS",scale,tool);fflush(stdout)
       win.makeKeyAndOrderFront(nil)
       await wait(250)
     }
     click(win,x:width-300*scale,top:inset+16.5*scale)
     await wait(850)
     guard win.isMiniaturized else { print("FAIL minimize",scale); exit(1) }
     SettingsShortcut.toggleMain()
     await wait(850)
     guard win.isVisible && !win.isMiniaturized else { print("FAIL restore"); exit(1) }
     print("PASS",scale,"minimize and restore")
   }
   win.orderOut(nil)
   await checkFullShell()
 }
 // Exercise the actual navigation and window callback, not just the toolbar in isolation.
 static func checkFullShell() async {
    let store = PrototypeStore()
    let decks = ConstructedBackend()
    let metaDecks = ConstructedMetaBackend()
    let stats = ConstructedStatsBackend()
    let ranking = ConstructedRankingBackend()
    let builder = ConstructedDeckbuilderBackend()
    let cardUsage = CardUsageBackend()
    let bgHeroes = BattlegroundsHeroesBackend()
    let bgQuests = BattlegroundsQuestsBackend()
    let bgYourStats = BattlegroundsYourStatsBackend()
    let bgRating = BattlegroundsRatingBackend()
    let bgCards = BattlegroundsCardsBackend()
    let bgPerfect = BattlegroundsPerfectGamesBackend()
    let arenaRuns = ArenaRunsBackend()
    let arenaStats = ArenaStatsBackend()
    let arenaTier = ArenaTierListBackend()
    let arenaCards = ArenaCardStatsBackend()
    let arenaHighWins = ArenaHighWinsBackend()
    let replays = ReplaysBackend()
    let achievements = AchievementsBackend()
    let tavernBrawl = TavernBrawlMetaBackend()
    let streams = StreamsBackend()
    let mercenaries = MercenariesBackend()
    let bgSimulator = BattlegroundsSimulatorBackend()
    let duels = DuelsBackend()
    let duelPersonal = DuelsPersonalBackend()
    let duelTreasures = DuelsTreasuresBackend()
    let duelHighWins = DuelsHighWinsBackend()
    let duelBuckets = DuelsBucketsBackend()
    let duelDeckbuilder = DuelsDeckbuilderBackend()
    let collectionCards = CollectionCardsBackend()
    let collectionExtras = CollectionExtrasBackend()
    let referenceLibrary = ReferenceLibraryBackend()
    await referenceLibrary.loadIfNeeded()
    let view = DesktopZoom { ShellView() }
        .environmentObject(store)
        .environmentObject(decks)
        .environmentObject(metaDecks)
        .environmentObject(stats)
        .environmentObject(ranking)
        .environmentObject(builder)
        .environmentObject(cardUsage)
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
        .preferredColorScheme(.dark)
    let host=NSHostingView(rootView:view)
    host.sizingOptions=[]
    let win=NSWindow(contentRect:NSRect(x:40,y:80,width:1134,height:700),styleMask:[.titled,.closable,.fullSizeContentView,.resizable],backing:.buffered,defer:false)
    win.title="Firestone";win.isReleasedWhenClosed=false;win.titleVisibility = .hidden;win.titlebarAppearsTransparent=true
    win.contentView=host
    win.makeKeyAndOrderFront(nil)
    try? await Task.sleep(for:.milliseconds(700))
    for section in AppSection.rail {
      store.select(section:section)
      NSApp.activate(ignoringOtherApps:true)
      win.makeKeyAndOrderFront(nil)
      try? await Task.sleep(for:.milliseconds(320))
      let inset=win.frame.height-win.contentLayoutRect.height
      let width=host.frame.width
      let scale=min(width/1512,1)
      click(win,x:width-141.5*scale,top:inset+16.5*scale)
      try? await Task.sleep(for:.milliseconds(340))
      guard let popup=SettingsWindow.window,popup.isVisible,popup.isMiniaturized == false,store.section == section else {
        print("FAIL",section.id,host.frame,inset,scale,store.section.id,store.openSettings==nil);exit(2)
      }
      print("PASS",section.id,"settings");fflush(stdout)
      popup.close()
    }
    win.orderOut(nil)
 }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check
