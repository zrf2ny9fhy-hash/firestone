#!/bin/bash
# Optional integration check for macOS with the full BG engine installed.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ln -s "$bin/FirestoneUIPrototype_FirestoneUIPrototype.bundle" "$tmp/"
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" > "$tmp/objects"
cat > "$tmp/Test.swift" <<'SWIFT'
import AppKit

@testable import FirestoneUIPrototype

enum TestError: Error { case engineUnavailable, unexpectedOutcome }
@main @MainActor struct Check {
  static func main() async throws {
    let dir = URL(fileURLWithPath: "/tmp/Hearthstone_2026_12_21_10_00_00")
    for plays in [0, 3] {
      var p = BGPower()
      func event(_ s: String) {
        p.consume("D 10:02:03.0000000 GameState.DebugPrintPower() - " + s, session: dir)
      }
      event("CREATE_GAME")
      event("GameEntity EntityID=1")
      event("Player EntityID=2")
      event("tag=PLAYER_ID value=2")
      p.consume(
        "D 10:02:03.0000000 GameState.DebugPrintGame() - GameType=GT_BATTLEGROUNDS", session: dir)
      event("TAG_CHANGE Entity=GameEntity tag=TURN value=4")
      for i in 0..<plays {
        event("FULL_ENTITY - Creating ID=\(114+i) CardID=BG28_168")
        event("tag=CARDTYPE value=SPELL")
        event("tag=CONTROLLER value=2")
        event("BLOCK_START BlockType=PLAY Entity=\(114+i) Target=0")
        event("BLOCK_END")
      }
      event("Player EntityID=3")
      event("tag=PLAYER_ID value=3")
      event("tag=BACON_DUMMY_PLAYER value=1")
      event("TAG_CHANGE Entity=GameEntity tag=BACON_IN_COMBAT_PHASE value=1")
      event("BLOCK_START BlockType=ATTACK Entity=114 Target=0")
      var round = p.frame!.game.rounds.last!
      round.rival = 3
      // The deathrattle produces a 2/2 at zero spells and an 8/8 at three.
      round.mine = [BGUnit(id: 11, card: "BG37_330", attack: 1, health: 1)]
      round.theirs = [BGUnit(id: 12, card: "BG36_098", attack: 5, health: 6)]
      let result = await BGEngine.shared.run(round, me: 2, trials: 64)
      guard result.engine.hasPrefix("Firestone ") else { throw TestError.engineUnavailable }
      guard (plays == 0 ? result.losses : result.wins) == 64 else {
        throw TestError.unexpectedOutcome
      }
      print("plays", plays, result.engine, "W/T/L", result.wins, result.ties, result.losses)
    }
  }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check
