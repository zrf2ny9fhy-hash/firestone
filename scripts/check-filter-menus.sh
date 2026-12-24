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
   let win = NSWindow(contentRect:NSRect(x:40,y:85,width:1160,height:660),styleMask:[.titled,.closable],backing:.buffered,defer:false)
   win.title = "Firestone · Filter QA"
   func popup() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0 != win && $0.frame.width >= 150 && $0.frame.width < 440 } }
   func expect(_ ok:Bool,_ label:String) {
     print(ok ? "PASS" : "FAIL", label)
     fflush(stdout)
     if !ok {exit(1)}
   }
   for tiers in [false,true] {
     let count = tiers ? 7 : 40
     let opts = (1...count).map { MetaMultiFilterOption(id:String($0),label:"Option \($0)",icon:nil) }
     let width:CGFloat = tiers ? 160 : 360
     let footer:CGFloat = min(CGFloat(count)*32+36,364)-12
     var single = "",multiple = Set<String>()
     let modes = tiers ? ["Battlegrounds","Battlegrounds Duos"] : ArenaCardStatsBackend().arenaOptions
     let menus = Group {
      HStack(spacing:0) {
        FSFilterMenu(selection:Binding(get:{single},set:{single=$0}),options:modes,width:180)
        MetaMultiFilterMenu(selection:Binding(get:{multiple},set:{multiple=$0}),options:opts,width:170,menuWidth:width,emptyLabel:"所有类型")
      }.frame(width:1160,height:660,alignment:.topLeading)
     }
     win.contentView=NSHostingView(rootView:menus.id(tiers))
     win.makeKeyAndOrderFront(nil)
     await wait(850)
     click(win,x:82,top:15)
     await wait()
     func hit(_ w:NSWindow,_ x:CGFloat,_ y:CGFloat) {
       click(w,x:x,top:y+(w.frame.midY < win.frame.midY ? 16 : 2))
     }
     guard let w = popup() else {expect(false,"arena popover");return}
     hit(w,60,45); await wait()
     expect(single==modes[1] && popup()==nil,"mode "+single)
     func open() async -> NSWindow {
       click(win,x:245,top:15)
       await wait(330)
       guard let w=popup() else {exit(2)}
       return w
     }
     let a = await open()
     func scrollIn(_ v:NSView) -> NSScrollView? {
       if let s=v as? NSScrollView {return s}
       return v.subviews.compactMap{scrollIn($0)}.first
     }
     guard let sc=scrollIn(a.contentView!),let doc=sc.documentView else {exit(3)}
     let y=CGFloat(opts.count)*32-16
     doc.scrollToVisible(NSRect(x:0,y:y-15,width:100,height:30));await wait(450)
     let p=doc.convert(NSPoint(x:90,y:y),to:nil)
     click(a,x:p.x,top:a.contentView!.frame.height-p.y);await wait()
     hit(a,width-40,footer);await wait()
     expect(multiple==[opts.last!.id] && popup()==nil,"multi last of "+String(opts.count))
     let b = await open()
     hit(b,40,footer);await wait()
     NSApp.sendEvent(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:b.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!);await wait(380)
     expect(multiple.count==1 && popup()==nil,"cancel")
     let c=await open()
     hit(c,40,footer);await wait()
     hit(c,width-40,footer);await wait()
     expect(multiple.isEmpty && popup()==nil,"reset")
   }
   win.orderOut(nil)
 }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check
