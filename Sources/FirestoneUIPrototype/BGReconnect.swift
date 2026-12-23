import AppKit
import Darwin
import SwiftUI

// Only the existing sockets of the foreground game. No interface, firewall,
// process suspension or persistent network configuration is involved.
enum BGSocketReset {
  enum Failure: Error { case unavailable, denied(Int32) }

  // Only return a Boolean. No endpoints are stored or logged.
  static func connected(_ pid: pid_t) -> Bool {
    guard pid > 1 else { return false }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    task.arguments = ["-nP", "-a", "-p", String(pid), "-iTCP", "-sTCP:ESTABLISHED", "-t"]
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { return false }
    task.waitUntilExit()
    return task.terminationStatus == 0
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

@MainActor
final class BGReconnect: ObservableObject {
  @Published private(set) var label = "单击重新连接"
  @Published private(set) var busy = false
  private var lastClick = Date.distantPast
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
    guard !busy, Date().timeIntervalSince(lastClick) > 5 else { return }
    guard let current = BGStore.shared.live, Self.eligible(current,gameID:gameID) else {
      feedback("未确认战棋对局"); return
    }
    busy = true
    message = Task { [weak self] in
      await self?.disconnect(current,round:current.visibleTurn)
    }
  }

  private func disconnect(_ frame:BGFrame,round:Int) async {
    let snapshot = LiveOverlay.shared.state
    let id = frame.game.id
    guard snapshot.scene == "GAMEPLAY", LiveOverlay.shared.enabled, BGStore.shared.overlays,
      UserDefaults.standard.object(forKey:"bgReconnect") as? Bool != false,
      let raw = snapshot.battleground,raw.segmentID == frame.segmentID,
      raw.game.id == id || raw.game.resumes(frame.game),
      Self.eligible(raw,gameID:raw.game.id),
      let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated,
      app.bundleIdentifier == "unity.Blizzard Entertainment.Hearthstone",
      app.bundleURL?.lastPathComponent == "Hearthstone.app",
      app.executableURL?.lastPathComponent == "Hearthstone",
      let launched = app.launchDate, let session = LiveFeed.date(URL(fileURLWithPath:snapshot.session)),
      session >= launched.addingTimeInterval(-10), LiveOverlay.gameRect() != nil
    else { feedback("未确认战棋对局"); return }
    do {
      lastClick = Date()
      try BGSocketReset.disconnect(app.processIdentifier)
      BGStore.shared.markReconnect(gameID:id,round:round)
      label = "等待回到酒馆"
      var consecutive = 0
      for _ in 0..<60 {
        try await Task.sleep(nanoseconds:500_000_000)
        let scene = LiveOverlay.shared.state.scene
        if app.isTerminated || scene == "FATAL_ERROR" || scene == "LOGIN" {
          feedback("重连失败，请检查游戏"); return
        }
        let connected = scene == "GAMEPLAY" && Self.resumed(BGStore.shared.live,id:id,segment:frame.segmentID,round:round)
        consecutive = connected ? consecutive+1 : 0
        if consecutive >= 6 { feedback("已返回对局"); return }
      }
      feedback("未确认回桌")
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
      .help("手动拔线，会断开炉石进程的全部现有网络连接，由游戏尝试重连。可能错过回合或重连失败。")
  }
}
