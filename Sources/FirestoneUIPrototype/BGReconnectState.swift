import Foundation

/// Read only local login markers. A preserved login won't emit a new login
/// success, so establish a baseline before the request and watch for changes.
actor BGLoginMonitor {
  private let url:URL
  private var tail:LogTail
  private let battleNet:URL
  private var battleTail:LogTail
  private var login:BGLoginState
  init(folder:String) throws {
    let file = URL(fileURLWithPath:folder).appendingPathComponent("Login.log")
    var reader = LogTail(), state = BGLoginState()
    let bytes = (try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
    reader.offset = UInt64(max(0,bytes-65536))
    for line in (try? reader.lines(file)) ?? [] { state.consume(line) }
    guard state.ready == true, !state.failed else { throw BGReconnectBridge.Issue.login }
    state.resetChanges()
    // This optional log may first appear on disconnection. Skip past events.
    let network = file.deletingLastPathComponent().appendingPathComponent("BattleNet.log")
    var cursor = LogTail()
    cursor.offset = UInt64((try? network.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0)
    battleNet = network
    battleTail = cursor
    url = file
    tail = reader
    login = state
  }
  func observe() throws -> BGLoginState {
    for line in try tail.lines(url) { login.consume(line) }
    for line in try battleTail.lines(battleNet) where line.contains("Bnet_OnDisconnected") {
      login.consume(line)
    }
    return login
  }
}

/// A post-match result and a usable lobby are separate milestones.
struct BGReconnectJourney {
  let session:String
  let gameID:String
  var returned = false
  var loginInterrupted = false
  var ended = false

  mutating func observe(session:String,scene:String,game:String?,ended:Bool) -> String? {
    if !session.isEmpty && session != self.session { return "炉石会话已更换，未确认返回大厅" }
    if scene == "FATAL_ERROR" || scene == "LOGIN" { return "炉石出现错误或重新登录，未确认返回大厅" }
    guard !session.isEmpty else { return nil }
    if let game, game != gameID { return "对局已切换，未确认上局返回大厅" }
    if game == gameID && ended { self.ended = true }
    guard ["BACON","HUB"].contains(scene) else { return nil }
    let lobby = scene == "BACON" ? "战棋大厅" : "主界面"
    if loginInterrupted { return "已返回\(lobby)，期间战网登录发生变化" }
    guard returned else { return "已返回\(lobby)，未确认回桌" }
    return self.ended ? "已回桌、完成结算并返回\(lobby)" : "已回桌并返回\(lobby)，未确认结算"
  }
}
