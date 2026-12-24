import AppKit
import SwiftUI

extension SettingsShortcut {
  static let defaults = ["mainShortcut":"C","bgShortcut":"B","liveShortcut":"Tab","poolShortcut":"Shift","hudShortcut":"H"]
  static var recording = false
  static let codes:[String:UInt16] = [
    "A":0,"S":1,"D":2,"F":3,"H":4,"G":5,"Z":6,"X":7,"C":8,"V":9,"B":11,
    "Q":12,"W":13,"E":14,"R":15,"Y":16,"T":17,"1":18,"2":19,"3":20,"4":21,"6":22,"5":23,
    "9":25,"7":26,"8":28,"0":29,"O":31,"U":32,"I":34,"P":35,"L":37,"J":38,"K":40,"N":45,"M":46,"Tab":48
  ]
  static let modifiers:[(String,NSEvent.ModifierFlags)] = [("Ctrl",.control),("Alt",.option),("Shift",.shift)]
  static func key(_ id:String) -> String { SettingsCenterBackend.shared.choices[id] ?? defaults[id] ?? "" }
  static func parts(_ value:String) -> [String] {
    codes[value] != nil && value != "Tab" ? ["Alt",value] : value.split(separator:"+").map(String.init)
  }
  static func display(_ id:String) -> String {
    parts(key(id)).map { $0 == "Alt" ? "⌥" : $0 }.joined(separator:" + ")
  }
  static func valid(_ value:String,for id:String) -> Bool {
    guard defaults[id] != nil else { return false }
    if value.isEmpty { return true }
    if id == "poolShortcut" { return modifiers.contains { $0.0 == value } }
    if value == "Tab" { return id == "liveShortcut" }
    let keys = parts(value)
    guard let k = keys.last, codes[k] != nil, keys.count > 1 else { return false }
    let flags = modifiers.map(\.0).filter { keys.contains($0) }
    return flags + [k] == keys && (flags != ["Shift"] || k == "Tab") &&
      (value == (flags == ["Alt"] && k != "Tab" ? k : keys.joined(separator:"+")))
  }
  static func combination(_ e:NSEvent,for id:String) -> String? {
    guard !e.modifierFlags.contains(.command) else { return nil }
    let flags = modifiers.filter { e.modifierFlags.contains($0.1) }.map(\.0)
    if id == "poolShortcut" { return flags.count == 1 ? flags.first : nil }
    guard let k = codes.first(where: { $0.value == e.keyCode })?.key else { return nil }
    if flags.isEmpty && k != "Tab" { return nil }
    let value = flags == ["Alt"] && k != "Tab" ? k : (flags + [k]).joined(separator:"+")
    return valid(value,for:id) ? value : nil
  }
  static func matches(_ event:NSEvent,_ id:String) -> Bool {
    !recording && !event.isARepeat && !key(id).isEmpty && combination(event,for:id) == key(id)
  }
  static var poolModifier:NSEvent.ModifierFlags? { modifiers.first { $0.0 == key("poolShortcut") }?.1 }
}

struct ShortcutRows:View {
  @ObservedObject var backend:SettingsCenterBackend
  @State private var current = ""
  @State private var monitor:Any?
  @State private var hint = ""
  private let ids = ["mainShortcut","bgShortcut","liveShortcut","poolShortcut","hudShortcut"]
  private let labels = ["显示/隐藏主窗口","显示/隐藏酒馆战棋窗口","显示实时信息","滚动卡池","显示/隐藏全部浮窗"]
  private func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    current = ""
    hint = ""
    SettingsShortcut.recording = false
  }
  private func record(_ id:String) {
    stop()
    current = id
    SettingsShortcut.recording = true
    hint = id == "poolShortcut" ? "按 Shift、Ctrl 或 Option" : "按 Option 或 Ctrl 加字母或数字"
    monitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.flagsChanged]) { event in
      let consumed = MainActor.assumeIsolated {
        guard current == id, event.window == nil || NSApp.keyWindow == event.window else { return false }
        if event.keyCode == 53 { stop(); return true }
        guard (id == "poolShortcut") == (event.type == .flagsChanged) else { return event.type == .keyDown }
        guard let key = SettingsShortcut.combination(event,for:id) else { return true }
        backend.chooseShortcut(id,key)
        stop()
        return true
      }
      return consumed ? nil : event
    }
  }
  var body:some View {
    VStack(alignment:.leading,spacing:14) {
      ForEach(ids.indices,id:\.self) { n in
        let id = ids[n]
        let parts = SettingsShortcut.parts(SettingsShortcut.key(id))
        VStack(alignment:.leading,spacing:6) {
          Text(labels[n]).help(n == 2 ? "战棋对局中按住查看实时阵容和战力。" : n == 3 ? "战棋中按住此键，用滚轮滚动右侧卡池。" : labels[n])
          HStack(spacing:7) {
            if current == id { Text(hint).foregroundStyle(SC.gold) }
            else if parts.isEmpty { Text("未设置").foregroundStyle(SC.dim) }
            else {
              ForEach(parts.indices,id:\.self) { j in
                if j > 0 { Text("+") }
                Text(parts[j]).padding(.horizontal,5).frame(minWidth:28,minHeight:22).border(SC.dim)
              }
            }
            Spacer(minLength:2)
            Button { if current == id { stop() } else { record(id) } } label: {
              Text(current == id ? "取消" : "修改").frame(width:59,height:28).border(SC.dim)
            }
            Button { stop(); backend.chooseShortcut(id,SettingsShortcut.defaults[id] ?? "") } label: {
              Text("重置").frame(width:59,height:28).border(SC.dim)
            }
            Button { stop(); backend.chooseShortcut(id,"") } label: {
              Text("清除").frame(width:59,height:28).border(SC.dim)
            }
          }.font(FSFont.ui(14))
        }
      }
      Link("macOS 辅助功能权限",destination:URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        .foregroundStyle(SC.gold)
    }.padding(14).onDisappear { stop() }
      .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) { _ in if !current.isEmpty { stop() } }
  }
}
