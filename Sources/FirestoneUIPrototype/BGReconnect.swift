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
  private var lastRound = ""
  private var lastClick = Date.distantPast
  private var message: Task<Void, Never>?

  static func eligible(_ frame: BGFrame?, gameID: String, round: Int, now: Date = Date()) -> Bool {
    guard let frame, round > 0, frame.skipRound == round, let start = frame.combatBegan,
      (-2...180).contains(now.timeIntervalSince(start))
    else { return false }
    return !gameID.isEmpty && frame.game.id == gameID && !frame.game.ended
      && frame.game.me > 0 && frame.game.mode.hasPrefix("GT_BATTLEGROUNDS")
  }

  func alreadyUsed(_ gameID: String, _ round: Int?) -> Bool {
    guard let round else { return false }
    let current = BGStore.shared.live?.game
    return lastRound == gameID + "|" + String(round)
      || (current?.id == gameID && current?.reconnectRound == round)
  }
  func click(gameID: String, round: Int) {
    let snapshot = LiveOverlay.shared.state
    guard !busy, !alreadyUsed(gameID, round), Date().timeIntervalSince(lastClick) > 5 else {
      return
    }
    guard snapshot.scene == "GAMEPLAY", LiveOverlay.shared.enabled, BGStore.shared.overlays,
      UserDefaults.standard.object(forKey: "bgReconnect") as? Bool != false,
      Self.eligible(snapshot.battleground, gameID: gameID, round: round),
      Self.eligible(BGStore.shared.live, gameID: gameID, round: round),
      let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated,
      app.bundleIdentifier == "unity.Blizzard Entertainment.Hearthstone",
      app.bundleURL?.lastPathComponent == "Hearthstone.app",
      app.executableURL?.lastPathComponent == "Hearthstone",
      let launched = app.launchDate,
      let session = LiveFeed.date(URL(fileURLWithPath: snapshot.session)),
      session >= launched.addingTimeInterval(-10),
      LiveOverlay.gameRect() != nil
    else {
      feedback("未确认战棋对局")
      return
    }
    do {
      lastClick = Date()
      try BGSocketReset.disconnect(app.processIdentifier)
      lastRound = gameID + "|" + String(round)
      BGStore.shared.markReconnect(gameID: gameID, round: round)
      feedback("已断开，等待重连", watching: app.processIdentifier)
    } catch BGSocketReset.Failure.denied(let code) {
      feedback("断开失败 \(code)")
    } catch {
      feedback("系统不支持")
    }
  }

  private func feedback(_ text: String, watching pid: pid_t? = nil) {
    message?.cancel()
    label = text
    busy = true
    message = Task { [weak self] in
      if let pid {
        var observed = false
        for _ in 0..<16 {
          do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
          observed = await Task.detached(priority: .utility) { BGSocketReset.connected(pid) }.value
          if Task.isCancelled { return }
          if observed { break }
        }
        self?.label = observed ? "检测到新连接" : "尚未确认重连"
      }
      do { try await Task.sleep(nanoseconds: 5_100_000_000) } catch { return }
      self?.label = "单击重新连接"
      self?.busy = false
    }
  }
}

struct BGReconnectButton: View {
  @ObservedObject var action: BGReconnect
  let gameID: String
  let round: Int?
  @State private var hover = false
  var body: some View {
    let used = action.alreadyUsed(gameID, round)
    Button {
      if let round { action.click(gameID: gameID, round: round) }
    } label: {
      Text(!action.busy && used ? "本轮已拔线" : action.label).font(FSFont.ui(11, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.7).padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(hover ? TrackerColors.gold : Color(hex: 0xD9A0BE))
        .background(Color(hex: hover ? 0x57113D : 0x310623).opacity(0.94))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(action.busy || round == nil || used)
      .onHover { hover = $0 }
      .help(round == nil ? "战斗动画期间可单击拔线，尝试提前进入下一轮招募" : "手动拔线，会断开炉石进程的全部现有网络连接，由游戏尝试重连。可能错过回合或重连失败。")
  }
}
