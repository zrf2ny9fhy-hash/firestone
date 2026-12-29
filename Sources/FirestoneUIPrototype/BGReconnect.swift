import SwiftUI

// A new game snapshot can arrive before Battle.net has recovered.
// Only retain the login state, never the log entries.
struct BGLoginState {
  private(set) var ready: Bool?
  private(set) var failed = false
  private(set) var changed = false
  mutating func resetChanges() { changed = false }
  mutating func consume(_ line: String) {
    if line.contains("Bnet_OnDisconnected") {
      changed = true
    } else if line.contains("Beginning processing login challenges") {
      changed = true
      ready = false
      failed = false
    } else if line.contains("We are now logged in") {
      changed = true
      ready = true
      failed = false
    } else if line.contains("A repeated token was retrieved when disallowed")
                || line.contains("Failed to get token to respond to login challenge")
                || line.contains("GLOBAL_ERROR_NETWORK_LOGIN_FAILURE") {
      changed = true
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
  var stableTicks = 0
  mutating func advance(confirmed: Bool, elapsed: TimeInterval) -> Bool {
    stableTicks = confirmed ? stableTicks+1 : 0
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
  static let shared = BGReconnect()
  @Published private(set) var status = "尚未请求重连"
  private var journey:BGReconnectJourney?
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
      feedback("本局暂停重连"); return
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
    label = "正在检查重连"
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
      let folder = snapshot.session
      let (command, monitor) = try await Task.detached(priority:.utility) {
        let command = try BGReconnectBridge.prepare()
        let monitor = try BGLoginMonitor(folder:folder)
        return (command,monitor)
      }.value
      let latest = LiveOverlay.shared.state
      guard LiveOverlay.shared.enabled, BGStore.shared.overlays,
            SettingsCenterBackend.shared.flag("bgReconnect",true),
            latest.session == folder, latest.scene == "GAMEPLAY",
            let now = BGStore.shared.live, Self.eligible(now,gameID:id),
            now.segmentID == frame.segmentID, now.visibleTurn == round,
            latest.battleground?.segmentID == frame.segmentID,
            latest.battleground?.game.ended == false, !app.isTerminated,
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        feedback("对局已变化"); return
      }
      // Reserve the attempt before AXPress. Even a timeout might have reached the provider.
      retryAfter = Date().addingTimeInterval(30)
      do { try await Task.detached(priority:.userInitiated) { try command.perform() }.value }
      catch BGReconnectBridge.Issue.uncertain {
        failedGame = id
        failedProcess = pid
        throw BGReconnectBridge.Issue.uncertain
      }
      journey = BGReconnectJourney(session:folder,gameID:id)
      status = "已请求重连，等待同局新快照"
      var interrupted = false
      blockedSegment = frame.segmentID
      let started = Date()
      retryAfter = started.addingTimeInterval(30)
      label = "等待回到酒馆"
      var gate = BGReturnGate()
      var recorded = false
      for tick in 0..<320 {
        try await Task.sleep(nanoseconds:500_000_000)
        let state = LiveOverlay.shared.state
        let scene = state.scene
        let login = try await monitor.observe()
        if login.changed {
          interrupted = true
          failedGame = id
          failedProcess = pid
          journey?.loginInterrupted = true
        }
        let connected = scene == "GAMEPLAY" && Self.resumed(BGStore.shared.live,id:id,segment:frame.segmentID,round:round)
        if connected && !recorded {
          BGStore.shared.markReconnect(gameID:id,round:round)
          recorded = true
        }
        // A normal reconnect dialog is not a request to restart the client.
        // Never send system-wide keystrokes or terminate a running game.
        if app.isTerminated || (!state.session.isEmpty && state.session != snapshot.session) {
          failedGame = id
          failedProcess = nil
          blockedSegment = nil
          status = "炉石会话已更换，未确认返回大厅"
          journey = nil
          feedback("炉石会话已更换")
          return
        }
        if login.failed || scene == "FATAL_ERROR" || scene == "LOGIN" {
          status = "战网登录异常或炉石出现错误，本局已暂停"
          failedGame = id
          failedProcess = pid
          feedback("本局暂停重连")
          return
        }
        if scene == "BACON" || scene == "HUB" || BGStore.shared.live?.game.ended == true || journey?.ended == true {
          observeScene(state)
          feedback("对局已结束"); return
        }
        if let current = BGStore.shared.live, current.game.id != id {
          observeScene(state)
          feedback("对局已变化"); return
        }
        if tick >= 40 && !recorded && !connected {
          failedGame = id
          failedProcess = pid
          status = "未确认同局重连，本局已暂停"
          feedback("未确认重连"); return
        }
        let elapsed = Date().timeIntervalSince(started)
        let progressed = gate.observe(connected ? BGStore.shared.live : nil)
        let signedIn = login.ready == true
        if gate.advance(confirmed:connected && signedIn && progressed, elapsed:elapsed) {
          blockedSegment = nil
          if !interrupted { failedGame = nil }
          journey?.returned = true
          status = interrupted ? "已回桌，战网连接发生变化，本局暂停重连" : "已回桌，等待赛后返回大厅"
          retryAfter = Date()
          label = "单击重新连接"
          busy = false
          return
        }
        let nextLabel:String
        if !connected { nextLabel = "等待回到酒馆" }
        else if !signedIn { nextLabel = "等待战网确认" }
        else if !progressed { nextLabel = "等待对局响应" }
        else if elapsed < 30 { nextLabel = "确认中 · " + String(Int(ceil(30-elapsed))) + "s" }
        else { nextLabel = "正在确认连接" }
        if label != nextLabel { label = nextLabel }
      }
      failedGame = id
      failedProcess = pid
      status = "回桌未确认，本局已暂停"
      feedback("未确认回桌")
    } catch let issue as BGReconnectBridge.Issue {
      status = issue.rawValue
      feedback(issue.rawValue)
    } catch {
      failedGame = id
      failedProcess = pid
      status = "登录状态读取失败，本局暂停重连"
      feedback("登录状态未知")
    }
  }

  func observeScene(_ snapshot:LiveSnapshot) {
    guard var current = journey else { return }
    let game = BGStore.shared.live?.game
    if snapshot.bgCompleted.contains(where: { $0.id == current.gameID && $0.ended }) { current.ended = true }
    let outcome = current.observe(session:snapshot.session,scene:snapshot.scene,
      game:game?.id,ended:game?.ended == true)
    if let outcome { status = outcome; journey = nil }
    else {
      if current.ended && journey?.ended != true { status = "对局已结束，等待进入战棋大厅" }
      journey = current
    }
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
      .help("通过 HS Reconnect 请求重连。需要先在设置中确认网络扩展及辅助功能。仍有掉线风险。")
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

struct BGReconnectSettings:View {
  @ObservedObject private var reconnect = BGReconnect.shared
  @State private var issue:BGReconnectBridge.Issue?
  @State private var checking = true
  @State private var launchError = false
  var body:some View {
    VStack(alignment:.leading,spacing:10) {
      Text("HS Reconnect · 网络扩展").foregroundStyle(SC.gold).font(FSFont.ui(15,weight:.semibold))
      Text(checking ? "正在检查…" : (issue?.rawValue ?? "已检测到网络扩展和重连控件"))
        .foregroundStyle(issue == nil ? SC.text : SC.gold)
      Text(reconnect.status).foregroundStyle(SC.text).fixedSize(horizontal:false,vertical:true)
      HStack(spacing:14) {
        Button("检查连接") { Task { await check() } }.disabled(checking)
        Button("打开重连工具") {
          Task {
            let url = await Task.detached(priority:.utility) { BGReconnectBridge.verifiedURL() }.value
            guard let url else { launchError = true; return }
            do { _ = try await NSWorkspace.shared.openApplication(at:url,configuration:.init()) }
            catch { launchError = true }
          }
        }
        if issue == .permission {
          Button("打开辅助功能") {
            if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
              NSWorkspace.shared.open(url)
            }
          }
        }
        Link("项目说明",destination:URL(string:"https://github.com/kulibabkaaa/Hearthstone-Reconnect-MacOS")!)
      }.foregroundStyle(SC.gold)
      if launchError { Text("未找到可用的签名版本，请检查安装。").foregroundStyle(SC.gold) }
      Text("请先在 HS Reconnect 完成网络扩展和代理设置并保持运行，在系统辅助功能中允许 Firestone。检查连接不会触发重连。")
      Text("工具未就绪时停止操作。重连仍可能掉线，检测到战网连接变化时本局暂停。第三方工具包含无法关闭的使用统计。")
      Link("查看第三方隐私说明",destination:URL(string:"https://github.com/kulibabkaaa/Hearthstone-Reconnect-MacOS/blob/main/PRIVACY.md")!)
        .foregroundStyle(SC.gold)
    }.fixedSize(horizontal:false,vertical:true).padding(12)
      .frame(maxWidth:.infinity,alignment:.leading).background(SC.panel.opacity(0.8))
      .task { await check() }
  }
  private func check() async {
    checking = true
    launchError = false
    issue = await BGReconnectBridge.check()
    checking = false
  }
}
