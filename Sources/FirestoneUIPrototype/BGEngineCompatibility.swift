import Foundation

// The existing optional engine is installed outside the application bundle.
// Adapt only the known 2.1.7 build in memory. A changed build must not end up
// partially patched. Keep fixtures for both orientations in check-combat-combos.
enum BGEngineCompatibility {
  static func source(_ original: String) -> String? {
    guard original.contains("version: \"2.1.7\"") else { return original }
    var edits: [(String, String, Int)] = [
      ("applyDamageCap: ((_a2 = input.options)",
       "explicitCap: input.options?.explicitCap, applyDamageCap: ((_a2 = input.options)", 1),
      ("{ applyDamageCap: true }", "{ applyDamageCap: true, explicitCap: input.options.explicitCap }", 1),
      ("capDamage(damage) {",
       "capDamage(damage) { if (this.gameState.explicitCap > 0) return Math.min(damage, this.gameState.explicitCap);", 1),
      // Both simplified spawn helpers hard-code useKhadgar to false.
      ("input.deadEntity.friendly, false, false, false, boardEntityToSpawn);",
       "input.deadEntity.friendly, false, false, true, boardEntityToSpawn);", 2)
    ]
    for suffix in ["","2"] {
      let damage = "damage" + suffix
      let test = "this.gameState.applyIceBlock && " + damage + " > 0 &&"
      edits.append((test, test + " " + damage + " >= losingHero" + suffix + ".hpLeft &&", 1))
    }
    var source = original
    for (before, after, count) in edits {
      let parts = source.components(separatedBy: before)
      guard parts.count == count + 1 else { return nil }
      source = parts.joined(separator: after)
    }
    return source
  }
}
