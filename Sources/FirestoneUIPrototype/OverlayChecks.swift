import Darwin
import SwiftUI

enum OverlayChecks {
  // A child owns both ends, never connects to a remote host, and receives
  // no target identifier from the command line.
  static func peer() -> Int32 {
    func pair() -> (Int32, Int32)? {
      let listener = socket(AF_INET, SOCK_STREAM, 0)
      guard listener >= 0 else { return nil }
      defer { close(listener) }
      var addr = sockaddr_in()
      addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      addr.sin_family = sa_family_t(AF_INET)
      addr.sin_addr.s_addr = inet_addr("127.0.0.1")
      var length = socklen_t(addr.sin_len)
      return withUnsafeMutablePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { local in
          guard bind(listener, local, length) == 0, listen(listener, 1) == 0,
            getsockname(listener, local, &length) == 0
          else { return nil }
          let client = socket(AF_INET, SOCK_STREAM, 0)
          guard connect(client, local, length) == 0 else { return nil }
          let accepted = accept(listener, nil, nil)
          return accepted < 0 ? nil : (client, accepted)
        }
      }
    }
    for _ in 0..<3 {
      guard let (client, server) = pair() else { return 2 }
      var t = timeval(tv_sec: 5, tv_usec: 0)
      _ = setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout.size(ofValue: t)))
      FileHandle.standardOutput.write(Data([1]))
      var value: UInt8 = 0
      let result = recv(client, &value, 1, 0)
      let failure = errno
      guard
        result == 0
          || (result == -1 && [EBADF, ECONNRESET, ENOTCONN, ECONNABORTED].contains(failure))
      else { return 3 }
      close(client)
      close(server)
      guard let (a, b) = pair() else { return 4 }
      value = 42
      guard send(a, &value, 1, 0) == 1, recv(b, &value, 1, 0) == 1, value == 42 else { return 5 }
      FileHandle.standardOutput.write(Data([2]))
      _ = FileHandle.standardInput.readData(ofLength: 1)
      close(a)
      close(b)
    }
    return 0
  }

  static func loopback() throws {
    let peer = Process()
    let output = Pipe()
    let input = Pipe()
    peer.executableURL = Bundle.main.executableURL
    peer.arguments = ["--loopback-peer"]
    peer.standardOutput = output
    peer.standardInput = input
    try peer.run()
    defer { try? input.fileHandleForWriting.close() }
    for _ in 0..<3 {
      guard output.fileHandleForReading.readData(ofLength: 1) == Data([1]) else {
        throw CocoaError(.fileReadUnknown)
      }
      let pid = peer.processIdentifier
      guard peer.isRunning else { throw CocoaError(.fileReadUnknown) }
      try BGSocketReset.disconnect(pid)
      guard output.fileHandleForReading.readData(ofLength: 1) == Data([2])
      else {
        throw CocoaError(.fileReadCorruptFile)
      }
      input.fileHandleForWriting.write(Data([1]))
    }
    peer.waitUntilExit()
    precondition(peer.terminationStatus == 0)
    print(
      "PASS isolated loopback: three disconnects and data transfers in the same process"
    )
  }

  @MainActor static func run() async throws {
    try await LiveChecks.checkTrackerFeed()
    let suite = "hud-test-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let layout = OverlayPosition(defaults: defaults)
    let s = CGSize(width: 1280, height: 720)
    layout.save("a", delta: CGPoint(x: 32, y: -18), in: s)
    precondition(BGHover.rank(x: -0.605, y: 0.631) == 6)
    precondition(BGHover.rank(x: -0.605, y: 0.86) == nil)
    precondition(BGHover.curve(x: -0.16, y: 0.19))
    precondition(!BGHover.curve(x: 0, y: 0.19))
    precondition(layout.delta("b", in: s) == .zero)
    precondition(
      OverlayPosition(defaults: defaults).delta("a", in: CGSize(width: 2560, height: 1440))
        == CGPoint(x: 64, y: -36))
    layout.reset("a")
    precondition(layout.delta("a", in: s) == .zero)
    for size in [
      s, CGSize(width: 1440, height: 900), CGSize(width: 1920, height: 1080),
      CGSize(width: 960, height: 640),
    ] {
      let area = CGRect(origin: CGPoint(x: -500, y: 120), size: size)
      for n in [0, 15, 20, 30, 40] {
        for lobby in [false, true] {
          let f = OpeningLayout.frame(in: area, lobby: lobby, count: n, title: 28)
          let base = OpeningLayout.frame(in:area,lobby:lobby,count:0,title:28)
          for factor:CGFloat in [0.85, 1, 1.3] {
            let zoomed = f.zoomed(factor,in:area,alignTop:true)
            let reference = base.zoomed(factor,in:area,alignTop:true)
            precondition(zoomed.width == reference.width && (!lobby || abs(zoomed.maxY-reference.maxY) < 0.001))
          }
          precondition(area.contains(f) && (lobby ? f.midX > area.midX : f.midX < area.midX))
        }
      }
    }
    print("PASS 40 guide geometry cases, normalized positions, phase isolation and reset")
    for id in ["WW_001", "BE_013"] {
      let face = OfficialArt.url(id,face:true)
      let tile = OfficialArt.url(id,face:false)
      precondition(face?.host == "hs.res.netease.com" && tile?.host == face?.host && tile != face)
    }
    precondition(OfficialArt(["image":"https://example.org/card.png"]) == nil)
    precondition(OfficialArt(["crop_image":"https://hs.res.netease.com/8a60b28b4a9bb70748ce68815582bbde7a0c2ebfdf70988adb51da88c5d655fc.jpg"]) == nil)
    for (x,y) in [(0,24),(38,5),(0,0)] {
      let ctx = CGContext(data:nil,width:256,height:256,bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.setFillColor(NSColor.white.cgColor)
      ctx.fill(CGRect(x:0,y:0,width:256,height:256))
      ctx.setFillColor(NSColor.blue.cgColor)
      ctx.fill(CGRect(x:x,y:y,width:256-2*x,height:256-2*y))
      let input = NSImage(cgImage:ctx.makeImage()!,size:.zero)
      let icon = CounterPortrait.filled(input)
      precondition(icon.size.width <= CGFloat(256-2*x) && icon.size.height <= CGFloat(256-2*y))
      precondition(CounterPortrait.filled(input) === icon)
      if x == 0 && y == 0 { precondition(input === icon) }
    }
    print("PASS stable opening guide scaling, Chinese official image routing and counter padding")
    let dir = URL(fileURLWithPath: "/tmp/Hearthstone_2026_12_21_10_00_00")
    var power = BGPower()
    func event(_ s: String, playback: Bool = false) {
      power.consume(
        "D 10:02:03.0000000 " + (playback ? "PowerTaskList" : "GameState") + ".DebugPrintPower() - "
          + s, session: dir)
    }
    event("CREATE_GAME")
    event("GameEntity EntityID=1")
    event("Player EntityID=2")
    event("tag=PLAYER_ID value=2")
    for i in [2,1] {
      event("FULL_ENTITY - Creating ID=\(100+i) CardID=Hero\(i)")
      event("tag=ZONE_POSITION value=\(i)")
      event("tag=CARDTYPE value=HERO")
      event("tag=ZONE value=HAND")
      event("tag=CONTROLLER value=2")
    }
    power.consume(
      "D 10:02:03.0000000 GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS", session: dir)
    precondition(power.frame?.game.offers == ["Hero1","Hero2"])
    for id in [120,121] {
      event("FULL_ENTITY - Creating ID=\(id) CardID=BG27_Anomaly_000")
      event("tag=CARDTYPE value=BATTLEGROUND_ANOMALY")
      event("tag=ZONE value=HAND")
    }
    precondition(power.frame?.anomalies == [])
    for id in [120,121] { event("TAG_CHANGE Entity=\(id) tag=ZONE value=PLAY") }
    precondition(power.frame?.anomalies == ["BG27_Anomaly_000"])
    for id in [120,121] { event("TAG_CHANGE Entity=\(id) tag=ZONE value=REMOVEDFROMGAME") }
    precondition(power.frame?.anomalies == [])
    event("CHANGE_ENTITY - Updating Entity=101 CardID=NewHero")
    precondition(power.frame?.game.offers == ["NewHero","Hero2"])
    event("TAG_CHANGE Entity=GameEntity tag=TURN value=4")
    event("FULL_ENTITY - Creating ID=113 CardID=BG31_808pe")
    for tag in ["ZONE value=PLAY","CARDTYPE value=ENCHANTMENT","CONTROLLER value=2","ATTACHED value=2",
                "TAG_SCRIPT_DATA_NUM_1 value=3","TAG_SCRIPT_DATA_NUM_2 value=4"] { event("tag="+tag) }
    precondition(TavernCounters.special("Beetle",power.frame?.counters ?? [:]) == "+3/+4")
    event("TAG_CHANGE Entity=113 tag=ZONE value=REMOVEDFROMGAME")
    precondition(TavernCounters.special("Beetle",power.frame?.counters ?? [:]) == nil)
    var spellPower = power
    func spellEvent(_ s: String, playback: Bool = false) {
      let source = playback ? "PowerTaskList" : "GameState"
      spellPower.consume("D 10:02:03.0000000 \(source).DebugPrintPower() - "+s, session:dir)
    }
    func cast(_ id:Int, _ card:String, kind:String = "SPELL", owner:Int = 2) {
      spellEvent("FULL_ENTITY - Creating ID=\(id) CardID=\(card)")
      spellEvent("tag=CARDTYPE value=\(kind)")
      spellEvent("tag=CONTROLLER value=\(owner)")
      spellEvent("BLOCK_START BlockType=PLAY Entity=\(id) Target=[name=hero id=101 zone=HAND]")
      spellEvent("BLOCK_END")
    }
    cast(114,"BG28_168")
    spellEvent("BLOCK_START BlockType=PLAY Entity=114 Target=0")
    spellEvent("BLOCK_END")
    cast(115,"BG28_168")
    cast(116,"TB_BaconShop_Triples_01")
    cast(117,"BG28_168",owner:3)
    cast(118,"UnknownSpell",kind:"BATTLEGROUND_SPELL")
    spellEvent("BLOCK_START BlockType=PLAY Entity=116 Target=0",playback:true)
    precondition(spellPower.frame?.game.spellsByTurn?[2] == ["BG28_168","BG28_168","UnknownSpell"])
    precondition(spellPower.frame?.counters["TAVERN_CASTS"] == 3)
    spellEvent("Player EntityID=3")
    spellEvent("tag=PLAYER_ID value=3")
    spellEvent("tag=BACON_DUMMY_PLAYER value=1")
    spellEvent("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=1")
    spellEvent("BLOCK_START BlockType=ATTACK Entity=114 Target=0")
    let snapshot = spellPower.frame?.game.rounds.last
    precondition(snapshot?.friendlyEffects?.counters["TavernSpellsCastThisGame"] == 3)
    precondition(snapshot?.hud?.counters["TAVERN_CASTS"] == 3)
    spellEvent("TAG_CHANGE Entity=2 tag=TAVERN_SPELLS_PLAYED_THIS_GAME value=9")
    precondition(spellPower.frame?.counters["TAVERN_CASTS"] == 9)
    print("PASS tavern spell identity, ownership, HUD and simulation counts")
    event("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=1")
    event("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=1", playback: true)
    event("TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_END")
    event("TAG_CHANGE Entity=GameEntity tag=TURN value=5")
    event("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=0")
    guard let frame = power.frame, frame.combatBegan != nil else {
      throw CocoaError(.fileReadCorruptFile)
    }
    precondition(frame.turn == 3 && !frame.combat && frame.visibleTurn == 2)
    event("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=0",playback:true)
    precondition(power.frame?.visibleTurn == 3 && power.frame?.showingCombat == false)
    print("PASS combat animation holds the displayed round until playback returns to recruit")
    try checkManualDisconnect(frame,session:dir.path)
    try loopback()
    var a = BGUnit(id: 11, card: "BG36_098", attack: 8, health: 8)
    a.enchantments = [BGEffect(id: 303, card: "BG31_816e", values: [1: 2])]
    let b = BGUnit(id: 12, card: "BG33_886", attack: 1, health: 1)
    var r = BGRound(id: 1, rival: 2, mine: [a], theirs: [b], players: [], cap: 0)
    r.enemyEffects = BGSideEffects(powers: [
      BGEffect(id: 48, card: "BG33_HERO_001p_ALT", values: [1: 10], used: true)
    ])
    let source = BGEngine.side(r, seat: 1, friendly: true)
    let target = BGEngine.side(r, seat: 2, friendly: false)
    let pieces = source["board"] as! [[String: Any]]
    let effects = pieces[0]["enchantments"] as! [[String: Any]]
    let hero = target["player"] as! [String: Any]
    let powers = hero["heroPowers"] as! [[String: Any]]
    precondition(
      effects.first?["tagScriptDataNum1"] as? Int == 2 && powers.first?["used"] as? Bool == true)
    let mixed = BGOddsView(odds:BGForecast(wins:40,losses:50,ties:10,kills:8,deaths:15))
    precondition(mixed.enemyLethal == "8.0%" && mixed.ownLethal == "15.0%")
    let safe = BGOddsView(odds:BGForecast(wins:1))
    precondition(safe.enemyLethal == "0.0%" && safe.ownLethal == "–")
    let players = [BGPlayer(id:1,hero:"",health:1,rank:1,tier:1),BGPlayer(id:2,hero:"",health:1,rank:2,tier:1)]
    let duel = BGRound(id:1,rival:2,mine:[a],theirs:[],players:players,cap:1)
    let won = BGForecast.run(duel,me:1,trials:8)
    var reversed = duel
    reversed.mine = []
    reversed.theirs = [a]
    let lost = BGForecast.run(reversed,me:1,trials:8)
    precondition(won.kills == 8 && won.deaths == 0 && lost.kills == 0 && lost.deaths == 8)
    print("PASS lethal direction, damage threshold, denominator, zero and unavailable")
    let odds = await BGEngine.shared.run(r, me: 1, trials: 75_000)
    precondition(odds.count > 0 && odds.count <= 49_999)
    print("PASS effects, powers and simulation cap:", odds.engine, odds.count)
  }
}

extension OverlayChecks {
  static func checkManualDisconnect(_ frame: BGFrame, session: String) throws {
    let target = BGDisconnectTarget(frame)!
    let snapshot = LiveSnapshot(scene:"GAMEPLAY", battleground:frame, session:session)
    precondition(target.matches(snapshot, live:frame))
    for scene in ["BACON", "HUB", "LOADING", "LOGIN"] {
      var lobby = snapshot
      lobby.scene = scene
      precondition(!target.matches(lobby, live:frame))
    }
    var wrong = snapshot
    wrong.session += "-old"
    precondition(!target.matches(wrong, live:frame))
    var other = frame
    other.game.mode = "GT_RANKED"
    precondition(BGDisconnectTarget(other) == nil)
    other = frame
    other.game.ended = true
    precondition(BGDisconnectTarget(other) == nil)
    other = frame
    other.game.me = 0
    precondition(BGDisconnectTarget(other) == nil)
    var selection = frame
    selection.turn = 0
    selection.animationTurn = nil
    precondition(BGDisconnectTarget(selection)?.turn == 0)
    other = frame
    other.game.conceded = true
    precondition(BGDisconnectTarget(other) == nil)
    var next = frame
    next.segmentID += "-new"
    next.game.segments = [frame.game.id, next.segmentID]
    let updated = BGDisconnectTarget(next)!
    precondition(!target.matches(snapshot,live:next))
    var resumed = snapshot
    resumed.battleground = next
    precondition(updated.matches(resumed,live:next))
    checkCombatDisconnect(frame)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:root) }
    let scene = root.appendingPathComponent("LoadingScreen.log")
    let login = root.appendingPathComponent("Login.log")
    let net = root.appendingPathComponent("GameNetLogger.log")
    precondition(!BGDisconnectTarget.connected(folder:root.path))
    try Data("currMode=GAMEPLAY\n".utf8).write(to:scene)
    try Data("We are now logged in\n".utf8).write(to:login)
    try Data("Network.SendGameServerHandshake()\n".utf8).write(to:net)
    precondition(!BGDisconnectTarget.connected(folder:root.path))
    try Data("GameMgr.OnGameSetup()\n".utf8).write(to:net)
    precondition(BGDisconnectTarget.connected(folder:root.path))
    try Data("currMode=GAMEPLAY\nnextMode=BACON\n".utf8).write(to:scene)
    precondition(!BGDisconnectTarget.connected(folder:root.path))
    try Data("currMode=GAMEPLAY\n".utf8).write(to:scene)
    try Data("GameMgr.OnGameSetup()\nNetwork.OnGameServerDisconnectEvent()\n".utf8).write(to:net)
    precondition(!BGDisconnectTarget.connected(folder:root.path))
    try Data("GameMgr.OnGameSetup()\n".utf8).write(to:net)
    try Data("We are now logged in\nGLOBAL_ERROR_NETWORK_LOGIN_FAILURE\n".utf8).write(to:login)
    precondition(!BGDisconnectTarget.connected(folder:root.path))
    print("PASS one-click disconnect, current match, segment, scene and login guards")
  }

  static func checkCombatDisconnect(_ frame: BGFrame) {
    var policy = BGCombatDisconnect()
    var live = frame
    func advance(_ mode: BGDisconnectMode) -> Bool {
      policy.advance(live,target:BGDisconnectTarget(live)!,mode:mode)
    }
    // Launch mid-fight, replay the same frame and toggle mid-fight.
    precondition(!advance(.start) && !advance(.off) && !advance(.start))
    live.animationTurn = nil
    live.turn = 3
    precondition(!advance(.board))
    live.combat = true
    let unit = BGUnit(id:55,card:"test",attack:1,health:1)
    live.game.rounds = [BGRound(id:2,rival:4,mine:[],theirs:[unit],players:[],cap:0)]
    precondition(!advance(.board))
    live.game.rounds.append(BGRound(id:3,rival:4,mine:[],theirs:[],players:[],cap:0))
    precondition(!advance(.board))
    live.game.rounds[1].theirs = [unit]
    precondition(advance(.board) && !advance(.board))
    live.segmentID += "-new"
    precondition(!advance(.start))
    live.combat = false
    precondition(!advance(.start))
    live.combat = true
    precondition(!advance(.start))
    live.combat = false
    live.turn = 4
    precondition(!advance(.start))
    live.combat = true
    precondition(advance(.start) && !advance(.start))
    live.combat = false
    live.turn = 5
    precondition(!advance(.board))
    live.combat = true
    precondition(!advance(.board))
    policy.mark(BGDisconnectTarget(live)!) // Manual click cancels a pending automatic action.
    live.game.rounds[1].id = 5
    precondition(!advance(.board))
    live.combat = false
    live.turn = 6
    precondition(!advance(.board))
    live.combat = true
    precondition(!advance(.board))
    live.segmentID += "-rejoined"
    live.game.rounds[1].id = 6
    precondition(!advance(.board))
    live.combat = false
    live.turn = 7
    precondition(!advance(.start))
    policy.pause()
    live.combat = true
    precondition(!advance(.start))
    live.combat = false
    live.turn = 8
    precondition(!advance(.off))
    live.combat = true
    precondition(!advance(.off) && !advance(.start))
    live.combat = false
    live.turn = 9
    precondition(!advance(.board))
    live.combat = true
    precondition(!advance(.board) && !advance(.start))
    live.combat = false
    live.turn = 10
    precondition(!advance(.board))
    live.game.rounds[1].id = 10
    live.animationTurn = 10
    live.turn = 11
    precondition(advance(.board) && !advance(.board))
    print("PASS opt-in combat disconnect, current rival board, manual override, resume and duplicate guards")
  }
}
