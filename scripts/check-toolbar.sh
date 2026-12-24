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
 }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check
