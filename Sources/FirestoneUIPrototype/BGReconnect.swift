import AppKit
import CoreGraphics
import Darwin
import SwiftUI
import Vision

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
    } else if line.contains("Failed to get token to respond to login challenge")
                || line.contains("GLOBAL_ERROR_NETWORK_LOGIN_FAILURE") {
      ready = false
      failed = true
    }
  }
}

struct BGReturnGate {
  let baseline: Int
  var connections = 0
  var stableTicks = 0
  var required: Int { 1 }
  mutating func advance(confirmed: Bool, elapsed: TimeInterval) -> Bool {
    stableTicks = confirmed && connections >= required ? stableTicks+1 : 0
    return stableTicks >= 6 && elapsed >= 30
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
  private var failedGame: String?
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
    failedGame = nil
    guard let current = BGStore.shared.live ?? LiveOverlay.shared.state.battleground,
          Self.eligible(current,gameID:gameID) else {
      feedback("未确认战棋对局"); return
    }
    guard current.segmentID != blockedSegment else { feedback("等待新的对局快照"); return }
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
      let requireLogin = tail.offset > 0
      try BGSocketReset.disconnect(app.processIdentifier)
      blockedSegment = frame.segmentID
      var started = Date()
      retryAfter = started.addingTimeInterval(30)
      BGStore.shared.markReconnect(gameID:id,round:round)
      label = "等待回到酒馆"
      var gate = BGReturnGate(baseline:baseline)
      var activeApp = app
      var activePID = pid
      var restarted = false
      for tick in 0..<320 {
        try await Task.sleep(nanoseconds:500_000_000)
        let state = LiveOverlay.shared.state
        let scene = state.scene
        for line in (try? tail.lines(loginURL)) ?? [] { login.consume(line) }
        let connected = scene == "GAMEPLAY" && Self.resumed(BGStore.shared.live,id:id,segment:frame.segmentID,round:round)
        if BGStore.shared.live?.game.ended == true || scene == "BACON" {
          feedback("对局已结束"); return
        }
        // Logs may claim GAMEPLAY (scene=GAMEPLAY) while the client is still stuck
        // on its reconnect dialog, so OCR prompt detection must run even when connected.
        let prompt = !restarted && tick >= 8 && tick % 8 == 0
          ? await Self.restartPromptVisible() : false
        if !restarted && (activeApp.isTerminated || login.failed || scene == "FATAL_ERROR" || scene == "LOGIN" || prompt) {
          restarted = true
          label = "正在重启炉石"
          guard let newApp = await Self.relaunchAfterDisconnect(activeApp) else {
            failedGame = id
            blockedSegment = nil
            feedback("重启炉石失败")
            return
          }
          activeApp = newApp
          activePID = newApp.processIdentifier
          started = Date()
          gate = BGReturnGate(baseline: 1)
          label = "已重启 · 等待回到酒馆"
          continue
        }
        if restarted && activeApp.isTerminated {
          failedGame = id
          blockedSegment = nil
          feedback("重连失败，请检查游戏")
          return
        }
        if connected && tick % 4 == 0 {
          let observed = await Task.detached { BGSocketReset.connectionCount(activePID) }.value
          gate.connections = observed ?? 0
        }
        let elapsed = Date().timeIntervalSince(started)
        // Login.log may not contain a new "logged in" line after a socket reset while
        // the game is already back at the table. Only an explicit in-progress/failed
        // state should block the confirmation gate.
        let signedIn = restarted || (login.ready ?? true)
        if gate.advance(confirmed:connected && signedIn, elapsed:elapsed) {
          blockedSegment = nil
          failedGame = nil
          retryAfter = Date()
          label = "单击重新连接"
          busy = false
          return
        }
        if !connected { label = restarted ? "已重启 · 等待回到酒馆" : "等待回到酒馆" }
        else if !signedIn { label = "已回桌 · 等待战网" }
        else if gate.connections < gate.required { label = "已回桌 · 等待联网" }
        else if elapsed < 30 { label = "已回桌 · " + String(Int(ceil(30-elapsed))) + "s" }
        else { label = "正在确认连接" }
      }
      failedGame = id
      blockedSegment = nil
      feedback(login.ready == false ? "未确认战网登录" : "未确认回桌")
    } catch BGSocketReset.Failure.denied(let code) {
      feedback("断开失败 \(code)")
    } catch { feedback("系统不支持") }
  }

  private static func restartPromptVisible() async -> Bool {
    guard let cg = await DeckSelectOCR.captureWindow() else { return false }
    return await Task.detached { () -> Bool in
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .fast
      request.recognitionLanguages = ["zh-Hans", "en-US"]
      request.usesLanguageCorrection = false
      try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
      let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
      let lower = text.lowercased()
      return text.contains("重新启动") || text.contains("重新連線") || text.contains("正在重新连接")
        || text.contains("退出游戏") || lower.contains("restart") || lower.contains("reconnecting")
    }.value
  }

  private static func relaunchAfterDisconnect(_ app: NSRunningApplication) async -> NSRunningApplication? {
    // The socket reset leaves Hearthstone on its "游戏进度已保存！请重新启动" dialog.
    // Press its default 确定 button, then relaunch the game and keep the reconnect gate alive.
    for down in [true, false] {
      CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: down)?.post(tap: .cghidEventTap)
      try? await Task.sleep(nanoseconds: 30_000_000)
    }
    try? await Task.sleep(nanoseconds: 400_000_000)
    if !app.isTerminated { app.terminate() }
    for _ in 0..<20 {
      if app.isTerminated { break }
      try? await Task.sleep(nanoseconds: 250_000_000)
    }
    if !app.isTerminated {
      app.forceTerminate()
      try? await Task.sleep(nanoseconds: 500_000_000)
    }
    guard let url = app.bundleURL else { return nil }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    return try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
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
