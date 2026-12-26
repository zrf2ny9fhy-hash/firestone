import Foundation
@testable import FirestoneUIPrototype

// Opt-in network check. Query public aggregates only, never the user's game history.
@main struct HeroFeeds {
  enum Failure: Error { case invalidRate, noHeroes, failedScopes(Int) }
  static func main() async throws {
    UserDefaults.standard.register(defaults:["stats.source":"Firestone"])
    var failures = 0
    var checked = 0
    for duo in [false, true] {
      for period in ["最新补丁", "Past 3 days", "Past 7 days"] {
        await withTaskGroup(of: (Bool, String).self) { group in
          for rank in BGHeroScope.groups.keys {
            group.addTask {
              let key = BGHeroScope(duo: duo, rank: rank, time: period)
              let name = "\(duo ? "duo" : "solo") \(period) \(rank)"
              do {
                let snapshot = try await key.fetch()
                guard let heroes = snapshot.stats.heroes, !heroes.isEmpty, let date = snapshot.updated
                else { throw Failure.noHeroes }
                for hero in heroes {
                  if let n = hero.totalOffered, n > 0, let p = hero.totalPicked {
                    guard let actual = hero.pickRate, abs(actual - Double(p) / Double(n) * 100) < 1e-9
                    else { throw Failure.invalidRate }
                  } else if hero.pickRate != nil {
                    throw Failure.invalidRate
                  }
                }
                let count = heroes.reduce(0) { $0 + ($1.games ?? 0) }
                return (true, "PASS \(name) \(heroes.count) heroes \(count) games \(date)")
              } catch { return (false, "FAIL \(name) \(error)") }
            }
          }
          for await (ok, message) in group {
            checked += 1
            if !ok { failures += 1 }
            print(message)
          }
        }
      }
    }
    print("Checked \(checked) scopes, \(failures) failures")
    if failures > 0 { throw Failure.failedScopes(failures) }
  }
}
