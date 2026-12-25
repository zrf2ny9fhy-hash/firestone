import AppKit
import CoreGraphics
import Darwin
import SwiftUI

// Only the existing sockets of the foreground game. No interface, firewall,
// process suspension or persistent network configuration is involved.
enum BGSocketReset {
  enum Failure: Error { case unavailable, denied(Int32) }

  static func connected(_ pid: pid_t) -> Bool { (connectionCount(pid) ?? 0) > 0 }

  // Request file descriptor numbers only. Do not keep endpoints or account metadata.
  static func connectionCount(_ pid:pid_t) -> Int? {
    guard pid > 1 else { return nil }
    let task = Process()
    let pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    task.arguments = ["-nP","-a","-p",String(pid),"-iTCP","-sTCP:ESTABLISHED","-Ff"]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { return nil }
    let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { return nil }
    return String(decoding:bytes,as:UTF8.self).split(separator:"\n").filter { $0.first == "f" }.count
  }

  static func disconnect(_ pid: pid_t) throws {
    typealias Shutdown = @convention(c) (pid_t, Int32) -> Int32
    guard pid > 1, pid != getpid(),
      let handle = dlopen("/usr/lib/libSystem.B.dylib", RTLD_LOCAL | RTLD_LAZY)
    else { throw Failure.unavailable }
    defer { dlclose(handle) }
    guard let symbol = dlsym(handle, "pid_shutdown_sockets") else { throw Failure.unavailable }
    let shutdown = unsafeBitCast(symbol, to: Shutdown.self)
    let disconnectAll: Int32 = 2  // Darwin SHUTDOWN_SOCKET_LEVEL_DISCONNECT_ALL
    guard shutdown(pid, disconnectAll) == 0 else { throw Failure.denied(errno) }
  }
}

// A new game snapshot can arrive before Battle.net has recovered.
// Only retain the login state, never the log entries.
struct BGLoginState {
  private(set) var ready: Bool?
  private(set) var failed = false
  mutating func consume(_ line: String) {
    if line.contains("Beginning processing login challenges") {
      ready = false
      failed = false
    } else if line.contains("We are now logged in") {
      ready = true
      failed = false
    } else if line.contains("A repeated token was retrieved when disallowed")
                || line.contains("Failed to get token to respond to login challenge")
                || line.contains("GLOBAL_ERROR_NETWORK_LOGIN_FAILURE") {
      ready = false
      failed = true
    }
  }
}

struct BGReturnGate {
  private var initial: (segment:String, turn:Int, actions:Int)?
  private var progressed = false
  mutating func observe(_ frame:BGFrame?) -> Bool {
    guard let frame else { initial = nil; progressed = false; return false }
    guard let initial, initial.segment == frame.segmentID else {
      self.initial = (frame.segmentID,frame.turn,frame.actions)
      progressed = false
      return false
    }
    // A freshly replayed board can still be hidden behind the reconnect dialog.
    if frame.turn > initial.turn || frame.actions > initial.actions { progressed = true }
    return progressed
  }
  var connections = 0
  var stableTicks = 0
  var required: Int { 1 }
  mutating func advance(confirmed: Bool, elapsed: TimeInterval) -> Bool {
    stableTicks = confirmed && connections >= required ? stableTicks+1 : 0
    return stableTicks >= 6 && elapsed >= 30
  }
}

// Arm only on a new combat transition observed in the same live game.
// Never cascade on repeated snapshots, app launch during combat or a late board.
struct BGReconnectPolicy {
  private var id = ""
  private var turn = 0
  private var armed = false
  private var combat = false
  private var attempted = 0

  mutating func mark(_ frame:BGFrame) {
    attempted = max(attempted,frame.visibleTurn)
    armed = false
  }

  mutating func advance(_ frame:BGFrame, enabled:Bool, start:Bool, waitForBoard:Bool) -> Bool {
    let round = frame.visibleTurn
    if frame.game.id != id {
      id = frame.game.id
      combat = frame.showingCombat
      attempted = 0
      turn = round
      armed = false
    }
    defer { combat = frame.showingCombat; turn = round }
    guard enabled, start, !frame.game.ended, frame.showingCombat, round > attempted,
          frame.game.me > 0, frame.game.mode.hasPrefix("GT_BATTLEGROUNDS"),
          !frame.segmentID.isEmpty else { armed = false; return false }
    if !combat { armed = true }
    else if turn != round { armed = false }
    guard armed else { return false }
    if waitForBoard && !frame.game.rounds.contains(where: { $0.id == round && $0.rival > 0 && !$0.theirs.isEmpty }) { return false }
    mark(frame)
    return true
  }
}

@MainActor
final class BGReconnect: ObservableObject {
  @Published private(set) var label = "单击重新连接"
  @Published private(set) var busy = false
  private var blockedSegment: String?
  private var retryAfter:Date {
    get { UserDefaults.standard.object(forKey:"bgReconnectAfter") as? Date ?? .distantPast }
    set { UserDefaults.standard.set(newValue,forKey:"bgReconnectAfter") }
  }
  private var policy = BGReconnectPolicy()
  private var failedGame: String?
  private var failedProcess: pid_t?
  func observe(_ frame:BGFrame, enabled:Bool) {
    let settings = SettingsCenterBackend.shared
    let ready = enabled && !busy && failedGame != frame.game.id && retryAfter <= Date()
    if policy.advance(frame, enabled:ready, start:settings.flag("bgAutoReconnect",false),
                       waitForBoard:settings.flag("bgReconnectAfterBoard",false)) {
      click(gameID:frame.game.id)
    }
  }
  private var message: Task<Void, Never>?

  static func eligible(_ frame:BGFrame?, gameID:String) -> Bool {
    guard let frame, !gameID.isEmpty, frame.game.id == gameID, !frame.game.ended,
          frame.game.me > 0, frame.game.mode.hasPrefix("GT_BATTLEGROUNDS") else { return false }
    return !frame.segmentID.isEmpty
  }

  static func resumed(_ frame:BGFrame?, id:String, segment:String, round:Int) -> Bool {
    guard let frame, eligible(frame,gameID:id), frame.segmentID != segment,
          frame.turn >= round else { return false }
    return !frame.game.hero.isEmpty || !frame.game.offers.isEmpty || !frame.board.isEmpty
  }

  func click(gameID:String) {
    guard !busy else { return }
    guard retryAfter <= Date() else { feedback("请等待连接稳定"); return }
    guard failedGame != gameID || failedProcess != NSWorkspace.shared.frontmostApplication?.processIdentifier else {
      feedback("登录失败，请先重启炉石"); return
    }
    guard let current = BGStore.shared.live ?? LiveOverlay.shared.state.battleground,
          Self.eligible(current,gameID:gameID) else {
      feedback("未确认战棋对局"); return
    }
    guard current.segmentID != blockedSegment else { feedback("等待新的对局快照"); return }
    policy.mark(current)
    busy = true
    message = Task { [weak self] in
      await self?.disconnect(current,round:current.visibleTurn)
    }
  }

  private func disconnect(_ frame:BGFrame,round:Int) async {
    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "unity.Blizzard Entertainment.Hearthstone"
    else { feedback("请返回炉石"); return }
    let baseline = await Task.detached { BGSocketReset.connectionCount(pid) }.value
    let snapshot = LiveOverlay.shared.state
    let id = frame.game.id
    guard snapshot.scene == "GAMEPLAY", LiveOverlay.shared.enabled, BGStore.shared.overlays,
      UserDefaults.standard.object(forKey:"bgReconnect") as? Bool != false,
      let raw = snapshot.battleground, !raw.segmentID.isEmpty,
      raw.game.id == id || raw.game.resumes(frame.game),
      raw.segmentID == frame.segmentID,
      Self.eligible(raw,gameID:raw.game.id),
      let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated, app.processIdentifier == pid,
      app.bundleIdentifier == "unity.Blizzard Entertainment.Hearthstone",
      app.bundleURL?.lastPathComponent == "Hearthstone.app",
      app.executableURL?.lastPathComponent == "Hearthstone",
      let launched = app.launchDate, let session = LiveFeed.date(URL(fileURLWithPath:snapshot.session)),
      session >= launched.addingTimeInterval(-10), LiveOverlay.gameRect() != nil
    else { feedback("未确认战棋对局"); return }
    do {
      guard let baseline, baseline > 0 else { feedback("等待炉石联网"); return }
      let loginURL = URL(fileURLWithPath:snapshot.session).appendingPathComponent("Login.log")
      var tail = LogTail()
      let attr = try? FileManager.default.attributesOfItem(atPath:loginURL.path)
      tail.offset = (attr?[.size] as? NSNumber)?.uint64Value ?? 0
      tail.inode = (attr?[.systemFileNumber] as? NSNumber)?.uint64Value
      var login = BGLoginState()
      try BGSocketReset.disconnect(app.processIdentifier)
      blockedSegment = frame.segmentID
      let started = Date()
      retryAfter = started.addingTimeInterval(30)
      BGStore.shared.markReconnect(gameID:id,round:round)
      label = "等待回到酒馆"
      var gate = BGReturnGate()
      for tick in 0..<320 {
        try await Task.sleep(nanoseconds:500_000_000)
        let state = LiveOverlay.shared.state
        let scene = state.scene
        for line in (try? tail.lines(loginURL)) ?? [] { login.consume(line) }
        let connected = scene == "GAMEPLAY" && Self.resumed(BGStore.shared.live,id:id,segment:frame.segmentID,round:round)
        if BGStore.shared.live?.game.ended == true || scene == "BACON" {
          feedback("对局已结束"); return
        }
        // A normal reconnect dialog is not a request to restart the client.
        // Never send system-wide keystrokes or terminate a running game.
        if app.isTerminated || (!state.session.isEmpty && state.session != snapshot.session) {
          failedGame = id
          failedProcess = nil
          blockedSegment = nil
          feedback("炉石会话已更换")
          return
        }
        if login.failed || scene == "FATAL_ERROR" {
          failedGame = id
          failedProcess = pid
          feedback("登录失败，请先重启炉石")
          return
        }
        if connected && tick % 4 == 0 {
          let observed = await Task.detached { BGSocketReset.connectionCount(pid) }.value
          gate.connections = observed ?? 0
        }
        let elapsed = Date().timeIntervalSince(started)
        let progressed = gate.observe(connected ? BGStore.shared.live : nil)
        let signedIn = login.ready == true
        if gate.advance(confirmed:connected && signedIn && progressed, elapsed:elapsed) {
          blockedSegment = nil
          failedGame = nil
          retryAfter = Date()
          label = "单击重新连接"
          busy = false
          return
        }
        if !connected { label = "等待回到酒馆" }
        else if !signedIn { label = "等待战网确认" }
        else if gate.connections < gate.required { label = "等待网络稳定" }
        else if !progressed { label = "等待对局响应" }
        else if elapsed < 30 { label = "确认中 · " + String(Int(ceil(30-elapsed))) + "s" }
        else { label = "正在确认连接" }
      }
      failedGame = id
      failedProcess = nil
      blockedSegment = nil
      feedback(login.ready == false ? "未确认战网登录" : "未确认回桌")
    } catch BGSocketReset.Failure.denied(let code) {
      feedback("断开失败 \(code)")
    } catch { feedback("系统不支持") }
  }

  private func feedback(_ text:String) {
    label = text
    busy = true
    message = Task { [weak self] in
      do { try await Task.sleep(nanoseconds:3_000_000_000) } catch { return }
      self?.label = "单击重新连接"
      self?.busy = false
    }
  }
}

struct BGReconnectButton: View {
  @ObservedObject var action: BGReconnect
  let gameID: String
  @State private var hover = false
  var body: some View {
    Button {
      action.click(gameID:gameID)
    } label: {
      Text(action.label).font(FSFont.ui(11, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.7).padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(hover ? TrackerColors.gold : Color(hex: 0xD9A0BE))
        .background(Color(hex: hover ? 0x57113D : 0x310623).opacity(0.94))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(action.busy)
      .onHover { hover = $0 }
      .help("断开炉石进程全部现有网络连接，由游戏尝试重连。回桌稳定且距上一次至少 30 秒后可再点，仍可能掉线。")
  }
}

struct BGReconnectOptions: View {
  @ObservedObject private var settings = SettingsCenterBackend.shared
  var body: some View {
    VStack(alignment:.leading,spacing:5) {
      option("战斗开始时自动重连","bgAutoReconnect")
      option("获取对手的阵容后自动重连","bgReconnectAfterBoard")
        .disabled(!settings.flag("bgAutoReconnect",false))
    }.toggleStyle(.checkbox).controlSize(.mini).font(FSFont.ui(10)).foregroundStyle(BGInk.light)
      .padding(7).frame(width:173,alignment:.leading).background(BGInk.glass.opacity(0.98))
      .help("默认关闭。自动重连可能导致掉线，勾选第二项时需先看到对方随从。两项同时开启也只触发一次。")
  }
  private func option(_ label:String,_ key:String) -> some View {
    Toggle(label,isOn:Binding(get:{settings.flag(key,false)},set:{settings.setFlag(key,$0)}))
  }
}
