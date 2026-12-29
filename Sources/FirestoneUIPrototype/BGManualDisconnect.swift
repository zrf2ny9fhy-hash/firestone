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

  // Read bounded tails only on an explicit request. No polling of sockets,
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

// Authorization is local to this match. The confirmation is tied to the
// snapshot shown to the player, including the visible combat round.
struct BGDisconnectGate {
  struct Prompt: Equatable {
    let target: BGDisconnectTarget
    let until: Date
  }
  private(set) var prompt: Prompt?
  private var approvedGame: String?
  private var lastSegment: String?
  private var retryAfter: Date

  init(lastSegment: String? = nil, retryAfter: Date = .distantPast) {
    self.lastSegment = lastSegment
    self.retryAfter = retryAfter
  }

  func blocked(_ target: BGDisconnectTarget, now: Date) -> String? {
    if target.segment == lastSegment { return "等待炉石重连" }
    if retryAfter > now { return "冷却 · \(Int(ceil(retryAfter.timeIntervalSince(now)))) 秒" }
    return nil
  }

  mutating func cancel() { prompt = nil }

  mutating func request(_ target: BGDisconnectTarget, now: Date, confirmation: Prompt?) -> Bool {
    guard blocked(target, now: now) == nil else { return false }
    if let confirmation {
      guard prompt == confirmation, confirmation.target == target, confirmation.until > now else { return false }
      prompt = nil
      return true
    }
    if approvedGame == target.game { return true }
    prompt = Prompt(target: target, until: now.addingTimeInterval(10))
    return false
  }

  mutating func sent(_ target: BGDisconnectTarget, now: Date) {
    approvedGame = target.game
    lastSegment = target.segment
    retryAfter = now.addingTimeInterval(30)
    prompt = nil
  }

  func save(_ defaults: UserDefaults) {
    defaults.set(lastSegment, forKey:"bgManualLastSegment")
    defaults.set(retryAfter, forKey:"bgManualRetryAfter")
  }
}

@MainActor final class BGManualDisconnect {
  private var gate = BGDisconnectGate(
    lastSegment: UserDefaults.standard.string(forKey:"bgManualLastSegment"),
    retryAfter: UserDefaults.standard.object(forKey:"bgManualRetryAfter") as? Date ?? .distantPast)
  private var busy = false
  private var feedback: (text: String, until: Date)?
  var prompt: BGDisconnectGate.Prompt? { gate.prompt }
  func cancel() { gate.cancel() }

  func button(_ target: BGDisconnectTarget) -> some View {
    let now = Date()
    if let prompt, prompt.target != target || prompt.until <= now { cancel() }
    if let feedback, feedback.until <= now { self.feedback = nil }
    let blocked = gate.blocked(target, now:now)
    let title = busy ? "检查连接中" : feedback?.text ?? blocked ?? (prompt == nil ? "拔线重连" : "等待确认")
    return Button { self.request(target) } label: {
      Text(title).font(FSFont.ui(11,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal,4).frame(maxWidth:.infinity,maxHeight:.infinity)
        .foregroundStyle(blocked == nil ? TrackerColors.gold : Color(hex:0xD9A0BE))
        .background(Color(hex:0x310623).opacity(0.95)).contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(busy || blocked != nil || prompt != nil)
      .help("手动断开炉石的全部连接，可能导致掉线或赛后需重启。每局首次需确认。")
  }

  private func showFailure(_ text: String) {
    feedback = (text, Date().addingTimeInterval(3))
    gate.cancel()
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

  func request(_ target: BGDisconnectTarget, confirmation: BGDisconnectGate.Prompt? = nil) {
    guard !busy else { return }
    guard let app = foreground(target) else { showFailure("请返回战棋对局"); return }
    feedback = nil
    guard gate.request(target, now:Date(), confirmation:confirmation) else { return }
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
            foreground(target)?.processIdentifier == app.processIdentifier,
            gate.blocked(target, now:Date()) == nil else { showFailure("对局状态已变"); return }
      do {
        try BGSocketReset.disconnect(app.processIdentifier)
        gate.sent(target, now:Date())
        gate.save(.standard)
        BGStore.shared.markReconnect(gameID:target.game, round:target.turn)
      } catch BGSocketReset.Failure.denied {
        showFailure("系统拒绝拔线")
      } catch { showFailure("系统不支持拔线") }
    }
  }
}

struct BGDisconnectConfirmation: View {
  let confirm: () -> Void
  let cancel: () -> Void
  var body: some View {
    VStack(alignment:.leading,spacing:6) {
      Text("本局启用手动拔线？").font(FSFont.ui(13, weight:.semibold)).foregroundStyle(TrackerColors.gold)
      Text("会断开炉石全部连接，战网也可能掉线，赛后可能需要重启炉石。本局后续单击即拔线。")
        .font(FSFont.ui(11)).fixedSize(horizontal:false,vertical:true)
      HStack(spacing:12) {
        Button("取消",action:cancel)
        Spacer()
        Button(action:confirm) {
          Text("确认拔线").padding(.horizontal,12).padding(.vertical,4)
            .background(Color(hex:0x6B2043),in:RoundedRectangle(cornerRadius:4))
        }.foregroundStyle(TrackerColors.gold)
      }.font(FSFont.ui(12,weight:.semibold)).buttonStyle(.plain)
    }.padding(10).frame(width:246,height:116).foregroundStyle(BGInk.light)
      .background(BGInk.base.opacity(0.98)).overlay(Rectangle().stroke(BGInk.gold.opacity(0.5)))
  }
}
