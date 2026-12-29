import AppKit
import ApplicationServices
import Security

/// Use the signed companion's public Reconnect menu action. No keyboard events,
/// proxy credentials, private IPC or changes to the user's network configuration.
enum BGReconnectBridge {
  static let identifier = "io.github.kulibabkaaa.HSReconnect"
  static let team = "D8KUYWS8JN"
  enum Issue: String, Error {
    case missing = "请打开 HS Reconnect"
    case signature = "重连工具签名不符"
    case permission = "请允许辅助功能"
    case setup = "请启用重连扩展"
    case unavailable = "重连菜单不可用"
    case disabled = "代理未就绪或冷却中"
    case uncertain = "请求未确认，已暂停"
    case login = "未确认战网登录"
  }

  static func activeExtension(_ output:String) -> Bool {
    output.split(separator:"\n").contains { line in
      let fields = line.split(whereSeparator:\.isWhitespace)
      return fields.count >= 6 && fields[0] == "*" && fields[1] == "*" &&
        fields[2] == Substring(team) && fields[3] == Substring(identifier+".ProxyExtension") &&
        line.contains("[activated enabled]")
    }
  }

  private static func extensionReady() -> Bool {
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath:"/usr/bin/systemextensionsctl")
    task.arguments = ["list"]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { return false }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return task.terminationStatus == 0 && activeExtension(String(decoding:data,as:UTF8.self))
  }

  private static var requirement: SecRequirement? {
    var result:SecRequirement?
    let rule = "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    guard SecRequirementCreateWithString(rule as CFString,[],&result) == errSecSuccess else { return nil }
    return result
  }

  static func verifiedURL() -> URL? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:identifier),
          let requirement else { return nil }
    var code:SecStaticCode?
    guard SecStaticCodeCreateWithPath(url as CFURL,[],&code) == errSecSuccess, let code,
          SecStaticCodeCheckValidity(code,[],requirement) == errSecSuccess else { return nil }
    return url
  }

  static func signedProcess(_ pid:pid_t) -> Bool {
    var code:SecCode?
    let attrs = [kSecGuestAttributePid as String: NSNumber(value:pid)]
    guard let requirement, SecCodeCopyGuestWithAttributes(nil,attrs as CFDictionary,[],&code) == errSecSuccess,
          let code else { return false }
    return SecCodeCheckValidity(code,[],requirement) == errSecSuccess
  }

  private static func attribute(_ item:AXUIElement,_ key:String) -> CFTypeRef? {
    var result:CFTypeRef?
    guard AXUIElementCopyAttributeValue(item,key as CFString,&result) == .success else { return nil }
    return result
  }
  private static func children(_ item:AXUIElement) -> [AXUIElement] {
    attribute(item,kAXChildrenAttribute) as? [AXUIElement] ?? []
  }

  struct Command {
    fileprivate let pid:pid_t
    fileprivate let item:AXUIElement
    fileprivate let title:String

    func perform() throws {
      guard signedProcess(pid), attribute(item,kAXTitleAttribute) as? String == title,
            attribute(item,kAXEnabledAttribute) as? Bool == true else { throw Issue.unavailable }
      // An AX timeout can mean the action already ran. Never send a second press.
      guard AXUIElementPerformAction(item,kAXPressAction as CFString) == .success else { throw Issue.uncertain }
    }
  }

  static func menu(pid:pid_t) throws -> Command {
    guard signedProcess(pid) else { throw Issue.signature }
    guard AXIsProcessTrusted() else { throw Issue.permission }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app,0.4)
    // When the command window exists, its native button also exposes whether
    // proxy setup has completed. Otherwise use the companion's status menu.
    let windows = attribute(app,kAXWindowsAttribute) as? [AXUIElement] ?? []
    let buttons = windows.filter { attribute($0,kAXTitleAttribute) as? String == "HS Reconnect" }
      .flatMap(children).filter {
        attribute($0,kAXRoleAttribute) as? String == kAXButtonRole &&
        attribute($0,kAXTitleAttribute) as? String == "Reconnect Now"
      }
    if let button = buttons.first {
      guard buttons.count == 1, attribute(button,kAXEnabledAttribute) as? Bool == true else { throw Issue.disabled }
      return Command(pid:pid,item:button,title:"Reconnect Now")
    }
    guard let bar = attribute(app,kAXExtrasMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID()
      else { throw Issue.unavailable }
    let menus = children(bar as! AXUIElement).flatMap(children)
    let items = menus.flatMap(children).filter {
      attribute($0,kAXRoleAttribute) as? String == kAXMenuItemRole &&
      attribute($0,kAXTitleAttribute) as? String == "Reconnect"
    }
    guard items.count == 1, let item = items.first else { throw Issue.unavailable }
    guard attribute(item,kAXEnabledAttribute) as? Bool == true else { throw Issue.disabled }
    return Command(pid:pid,item:item,title:"Reconnect")
  }

  static func check() async -> Issue? {
    await Task.detached(priority:.utility) {
      do { _ = try prepare(); return nil as Issue? }
      catch { return (error as? Issue) ?? .unavailable }
    }.value
  }

  static func prepare() throws -> Command {
    let apps = NSRunningApplication.runningApplications(withBundleIdentifier:identifier)
    guard apps.count == 1, let pid = apps.first?.processIdentifier else { throw Issue.missing }
    guard extensionReady() else { throw Issue.setup }
    return try menu(pid:pid)
  }
}
