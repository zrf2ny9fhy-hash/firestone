import Foundation

// GameNetLogger describes the local player's action. Power sometimes stops after
// the final leaderboard update without a PLAYSTATE or a COMPLETE event.
struct BGConcessionLog {
  private var times = [Date]()

  static func timestamp(_ line:String, session:Date) -> Date? {
    let stamp = line.dropFirst(2).prefix(16)
    guard stamp.count == 16, stamp.prefix(8).split(separator:":").count == 3,
          let fraction = Double("0" + stamp.dropFirst(8)) else { return nil }
    var clock = LiveMatch()
    clock.sessionDate = session
    return clock.logDate(line).addingTimeInterval(fraction)
  }

  mutating func consume(_ line:String, session:Date) {
    guard line.dropFirst(18).trimmingCharacters(in:.whitespacesAndNewlines) == "Player conceded the game",
          let at = Self.timestamp(line,session:session) else { return }
    times.append(at)
  }

  func concession(from start:Date, until end:Date?) -> Date? {
    times.last { $0 >= start && $0 < (end ?? .distantFuture) && $0.timeIntervalSince(start) < 7200 }
  }

  // Replay only known, unfinished segments from this machine. Bound each search
  // by the next CREATE_GAME, including non-BG games and reconnect snapshots.
  static func recover(_ games:[BGGame], root:URL) -> [BGGame] {
    let pending = games.filter { !$0.ended && $0.mode.hasPrefix("GT_BATTLEGROUNDS") && $0.me > 0 }
    guard !pending.isEmpty else { return [] }
    let dirs = (try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? []
    var results = [BGGame]()
    for dir in dirs {
      guard let session = LiveFeed.date(dir) else { continue }
      let targets = pending.filter { ($0.segments?.last ?? $0.id).hasPrefix(dir.lastPathComponent+"-") }
      guard !targets.isEmpty else { continue }
      var log = Self(), network = LogTail(), power = LogTail()
      for line in (try? network.lines(dir.appendingPathComponent("GameNetLogger.log"))) ?? [] {
        log.consume(line,session:session)
      }
      guard !log.times.isEmpty,
            let lines = try? power.lines(dir.appendingPathComponent("Power.log")) else { continue }
      var parser = BGPower()
      var match: BGGame?
      func collect(before next:Date?) {
        guard var saved = match, parser.resolveConcession(log,until:next),
              let parsed = parser.frame?.game, parsed.me == saved.me, parsed.mode == saved.mode,
              parsed.hero.isEmpty || saved.hero.isEmpty || parsed.hero == saved.hero,
              saved.seed == nil || parsed.seed == saved.seed else { return }
        saved.ended = true
        saved.conceded = true
        saved.placement = parsed.placement
        saved.finalPlaceConfirmed = parsed.finalPlaceConfirmed
        saved.duration = max(0,Int(parsed.start.timeIntervalSince(saved.start))+parsed.duration)
        saved.lastTurn = max(saved.lastTurn ?? 0, parsed.lastTurn ?? 0)
        results.append(saved)
      }
      for line in lines {
        if line.contains("GameState.DebugPrintPower() - CREATE_GAME") {
          collect(before:timestamp(line,session:session))
          let key = dir.lastPathComponent + "-" + String(line.dropFirst(2).prefix(16))
          match = targets.first { ($0.segments?.last ?? $0.id) == key }
          parser = BGPower()
        }
        if match != nil { parser.consume(line,session:dir) }
      }
      collect(before:nil)
    }
    return results
  }
}
