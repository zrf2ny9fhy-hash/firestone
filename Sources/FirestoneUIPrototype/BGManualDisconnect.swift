import Darwin
import SwiftUI

// This macOS symbol is not a public API. It affects every existing socket in
// one process, including the Battle.net session. Never substitute a network
// interface change, a process restart or an automatic retry.
enum BGSocketReset {
  enum Failure: Error { case unavailable, denied(Int32) }

  static func disconnect(_ pid: pid_t) throws {
    typealias Shutdown = @convention(c) (pid_t, Int32) -> Int32
    guard pid > 1, pid != getpid(),
          let handle = dlopen("/usr/lib/libSystem.B.dylib", RTLD_LOCAL | RTLD_LAZY)
    else { throw Failure.unavailable }
    defer { dlclose(handle) }
    guard let symbol = dlsym(handle, "pid_shutdown_sockets") else { throw Failure.unavailable }
    let shutdown = unsafeBitCast(symbol, to: Shutdown.self)
    guard shutdown(pid, 2) == 0 else { throw Failure.denied(errno) }
  }
}

struct BGDisconnectTarget: Equatable {
  let game: String
  let segment: String
  let turn: Int

  init?(_ frame: BGFrame) {
    guard frame.game.me > 0, !frame.game.ended, frame.game.conceded != true,
          frame.game.mode.hasPrefix("GT_BATTLEGROUNDS"), !frame.game.id.isEmpty,
          !frame.segmentID.isEmpty else { return nil }
    game = frame.game.id
    segment = frame.segmentID
    turn = frame.visibleTurn
  }

  func matches(_ snapshot: LiveSnapshot, live: BGFrame?) -> Bool {
    guard snapshot.scene == "GAMEPLAY", !snapshot.session.isEmpty,
          let live, BGDisconnectTarget(live) == self,
          let raw = snapshot.battleground, BGDisconnectTarget(raw) != nil,
          raw.segmentID == segment, raw.game.id == segment || raw.game.segments?.last == segment,
          segment.hasPrefix(URL(fileURLWithPath:snapshot.session).lastPathComponent + "-")
    else { return false }
    return raw.game.id == game || raw.game.resumes(live.game)
  }

  // Read bounded tails only when an action is triggered. No polling of sockets,
  // external utilities, packet capture or log changes.
  static func connected(folder: String) -> Bool {
    func lines(_ file: String) -> [String] {
      let url = URL(fileURLWithPath:folder).appendingPathComponent(file)
      guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize else { return [] }
      var tail = LogTail()
      tail.offset = UInt64(max(0, size - 65536))
      return (try? tail.lines(url)) ?? []
    }
    let scene = lines("LoadingScreen.log").last { $0.contains("currMode=") || $0.contains("nextMode=") }
    guard scene?.split(whereSeparator: \.isWhitespace).contains("currMode=GAMEPLAY") == true else { return false }
    var loggedIn = false
    for line in lines("Login.log") {
      if line.contains("We are now logged in") { loggedIn = true }
      if line.contains("Beginning processing login challenges") ||
          line.contains("GLOBAL_ERROR_NETWORK_LOGIN_FAILURE") ||
          line.contains("Failed to get token") || line.contains("A repeated token") { loggedIn = false }
    }
    guard loggedIn else { return false }
    var inGame = false
    for line in lines("GameNetLogger.log") {
      if line.contains("GameMgr.OnGameSetup()") || line.contains("state: SERVER_GAME_STARTED") { inGame = true }
      if line.contains("Network.DisconnectFromGameServer()") ||
          line.contains("Network.OnGameServerDisconnectEvent()") ||
          line.contains("Network.OnFatalBnetError()") || line.contains("Network.GotoGameServe()") ||
          line.contains("Player conceded the game") { inGame = false }
    }
    return inGame
  }
}

enum BGDisconnectMode {
  case off, start, board

  // New keys keep previously retired automatic preferences from opting anyone in.
  static let automaticKey = "bgDisconnectOnCombat"
  static let boardKey = "bgDisconnectWaitForBoard"

  @MainActor static var current: Self {
    let settings = SettingsCenterBackend.shared
    guard settings.flag(automaticKey,false) else { return .off }
    return settings.flag(boardKey,false) ? .board : .start
  }

  func ready(_ frame: BGFrame, turn: Int) -> Bool {
    guard frame.skipRound == turn else { return false }
    switch self {
    case .off: return false
    case .start: return true
    case .board:
      return frame.game.rounds.last(where: { $0.id == turn }).map {
        $0.rival > 0 && !$0.theirs.isEmpty
      } ?? false
    }
  }
}

// Only a recruit-to-combat transition seen on the same connection can arm
// automation. Manual clicks never consult this per-combat limit.
struct BGCombatDisconnect {
  private var previous: BGDisconnectTarget?
  private var recruiting = false
  private var pending: BGDisconnectTarget?
  private var attempted = 0

  mutating func pause() {
    recruiting = false
    pending = nil
  }

  mutating func advance(_ frame: BGFrame, target: BGDisconnectTarget, mode: BGDisconnectMode) -> Bool {
    if previous?.game != target.game { attempted = 0 }
    let sameConnection = previous?.game == target.game && previous?.segment == target.segment
    previous = target
    let start = sameConnection && recruiting && frame.showingCombat
    recruiting = !frame.showingCombat && frame.turn > 0 && mode != .off
    guard mode != .off, frame.showingCombat, target.turn > attempted else {
      pending = nil
      return false
    }
    // Unchecking the wait option mid-combat must not itself trigger a reset.
    if start { pending = target }
    else if mode != .board { pending = nil }
    guard pending == target else { pending = nil; return false }
    guard mode.ready(frame,turn:target.turn) else { return false }
    mark(target)
    return true
  }

  mutating func mark(_ target: BGDisconnectTarget) {
    pending = nil
    attempted = max(attempted,target.turn)
  }
}

@MainActor final class BGManualDisconnect {
  private var automation = BGCombatDisconnect()
  private var busy = false
  private var feedback: (text: String, until: Date)?

  func pause() { automation.pause() }

  func observe(_ frame: BGFrame, target: BGDisconnectTarget) {
    let mode = BGDisconnectMode.current
    if automation.advance(frame,target:target,mode:mode) {
      request(target,automatic:mode)
    }
  }

  func button(_ target: BGDisconnectTarget) -> some View {
    if let feedback, feedback.until <= Date() { self.feedback = nil }
    let title = busy ? "检查连接中" : feedback?.text ?? "单击重新连接"
    return BGManualDisconnectButton(title:title,disabled:busy) {
      self.request(target)
    }
  }

  private func showFailure(_ text: String) {
    feedback = (text, Date().addingTimeInterval(3))
  }

  private func foreground(_ target: BGDisconnectTarget) -> NSRunningApplication? {
    let snapshot = LiveOverlay.shared.state
    let settings = SettingsCenterBackend.shared
    guard LiveOverlay.shared.enabled, BGStore.shared.overlays, settings.flag("bgsUseOverlay"),
          settings.flag("bgManualDisconnect"), !OverlayPosition.shared.editing,
          target.matches(snapshot, live:BGStore.shared.live),
          let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated,
          app.bundleIdentifier == "unity.Blizzard Entertainment.Hearthstone",
          app.bundleURL?.lastPathComponent == "Hearthstone.app",
          app.executableURL?.lastPathComponent == "Hearthstone",
          let launched = app.launchDate, let session = LiveFeed.date(URL(fileURLWithPath:snapshot.session)),
          abs(session.timeIntervalSince(launched)) < 30, LiveOverlay.gameRect() != nil else { return nil }
    return app
  }

  private func request(_ target: BGDisconnectTarget, automatic: BGDisconnectMode? = nil) {
    guard !busy else { return }
    guard let app = foreground(target) else { showFailure("请返回战棋对局"); return }
    feedback = nil
    if automatic == nil, BGStore.shared.live?.showingCombat == true { automation.mark(target) }
    busy = true
    let folder = LiveOverlay.shared.state.session
    let started = ProcessInfo.processInfo.systemUptime
    Task {
      defer { busy = false }
      let online = await Task.detached(priority:.userInitiated) {
        BGDisconnectTarget.connected(folder:folder)
      }.value
      guard online else { showFailure("未确认游戏连接"); return }
      guard ProcessInfo.processInfo.systemUptime - started < 2,
            !app.isTerminated, LiveOverlay.shared.state.session == folder,
            foreground(target)?.processIdentifier == app.processIdentifier
      else { showFailure("对局状态已变"); return }
      if let automatic {
        guard automatic == BGDisconnectMode.current, let live = BGStore.shared.live,
              automatic.ready(live,turn:target.turn) else { return }
      }
      do {
        try BGSocketReset.disconnect(app.processIdentifier)
        automation.pause()
        feedback = ("已请求重连", Date().addingTimeInterval(1))
        BGStore.shared.markReconnect(gameID:target.game, round:target.turn)
      } catch BGSocketReset.Failure.denied {
        showFailure("系统拒绝拔线")
      } catch { showFailure("系统不支持拔线") }
    }
  }
}

struct BGManualDisconnectButton: View {
  let title: String
  let disabled: Bool
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action:action) {
      Text(title).font(FSFont.ui(11, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.7).padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(hover ? TrackerColors.gold : Color(hex: 0xD9A0BE))
        .background(Color(hex: hover ? 0x57113D : 0x310623).opacity(0.94))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(disabled)
      .onHover { hover = $0 }
      .help("单击立即断开炉石的全部连接，由游戏尝试重连。战网也可能掉线，对局中或赛后可能需要重启炉石。")
  }
}

struct BGReconnectOptions: View {
  @ObservedObject private var settings = SettingsCenterBackend.shared
  var body: some View {
    VStack(alignment:.leading,spacing:5) {
      option("战斗开始时自动重连",BGDisconnectMode.automaticKey)
      option("获取对手的阵容后自动重连",BGDisconnectMode.boardKey)
        .disabled(!settings.flag(BGDisconnectMode.automaticKey,false))
    }.toggleStyle(.checkbox).controlSize(.mini).font(FSFont.ui(10)).foregroundStyle(BGInk.light)
      .padding(7).frame(width:173,alignment:.leading).background(BGInk.glass.opacity(0.98))
      .help("默认关闭。勾选第二项后会等到看到本轮对方随从再触发。每场战斗最多自动拔线一次。战网可能掉线，对局中也可能需要重启炉石。")
  }
  private func option(_ label:String,_ key:String) -> some View {
    Toggle(label,isOn:Binding(get:{settings.flag(key,false)},set:{settings.setFlag(key,$0)}))
  }
}
