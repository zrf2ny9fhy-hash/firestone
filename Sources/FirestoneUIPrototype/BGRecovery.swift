import Foundation

// Only reopen sessions associated with an earlier explicit reconnect. Original
// SQLite rows remain intact. Their keys become aliases of the recovered game.
enum BGRecovery {
  static func recover(_ games:[BGGame],root:URL) -> [BGGame] {
    let pending = games.filter { $0.reconnectRound != nil && !$0.ended && $0.seed == nil }
    guard !pending.isEmpty else { return [] }
    let related = games.filter { game in
      pending.contains { abs(game.start.timeIntervalSince($0.start)) < 7200 }
    }
    let ids = Set(related.map(\.id))
    let directories = (try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? []
    var found = [BGGame]()
    for dir in directories.sorted(by:{ $0.lastPathComponent < $1.lastPathComponent }) where
      dir.lastPathComponent.hasPrefix("Hearthstone_") && ids.contains(where: { $0.hasPrefix(dir.lastPathComponent+"-") }) {
      var tail = LogTail()
      guard let lines = try? tail.lines(dir.appendingPathComponent("Power.log")) else { continue }
      var parser = BGPower()
      func collect() {
        guard let game = parser.frame?.game, game.seed != nil,ids.contains(game.id) else { return }
        if let i = found.firstIndex(where:{ game.resumes($0) && !$0.ended }) {
          if found[i].id == game.id { found[i] = game }
          else {
            var combined = game
            combined.appendTo(found[i])
            found[i] = combined
          }
        } else { found.append(game) }
      }
      for line in lines {
        if line.contains("GameState.DebugPrintPower() - CREATE_GAME") { collect() }
        parser.consume(line,session:dir)
      }
      collect()
    }
    return found.compactMap { game in
      guard let keys = game.segments, keys.count > 1, game.ended, game.finalPlaceConfirmed == true,
            pending.contains(where: { keys.contains($0.id) }) else { return nil }
      var output = game
      for part in related where keys.contains(part.id) {
        output.before = output.before ?? part.before
        output.after = output.after ?? part.after
        output.resultDelta = output.resultDelta ?? part.resultDelta
        output.reconnectRound = max(output.reconnectRound ?? 0,part.reconnectRound ?? 0)
        if output.tribes.isEmpty { output.tribes = part.tribes }
        for r in part.rounds {
          if let i = output.rounds.firstIndex(where: { $0.id == r.id && $0.rival == r.rival }) {
            output.rounds[i].forecast = r.forecast ?? output.rounds[i].forecast
          }
        }
      }
      return output
    }
  }
}
