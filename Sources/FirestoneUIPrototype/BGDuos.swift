import Foundation

// The controller slot is reused when a team swaps in. Keep the original
// fighter's board immutable and index the second wave by actual player ID.
struct BGReserve: Codable, Equatable {
  var player: BGPlayer
  var board: [BGUnit]
  var effects: BGSideEffects
}

extension BGRound {
  var reserves: BGRound? {
    guard friendlyReserve != nil || enemyReserve != nil else { return nil }
    var seats = [BGPlayer]()
    if var p = friendlyReserve?.player { p.id = 9001; seats.append(p) }
    if var p = enemyReserve?.player { p.id = 9002; seats.append(p) }
    return BGRound(id:id,rival:9002,mine:friendlyReserve?.board ?? [],
      theirs:enemyReserve?.board ?? [],players:seats,cap:cap,
      friendlyEffects:friendlyReserve?.effects,enemyEffects:enemyReserve?.effects)
  }
}

extension BGSimulationSetup {
  static func replay(_ source:BGRound, owner:Int, tribes:[String] = []) -> Self {
    var r = source
    let first = r.firstFriendly ?? owner
    let backup = r.reserves
    // The editor owns its own editable reserve copy. Removing it must also
    // remove it from subsequent runs and exported setups.
    r.friendlyReserve = nil
    r.enemyReserve = nil
    r.firstFriendly = nil
    r.forecast = nil
    return Self(me:first,round:r,partners:backup,tribes:tribes)
  }
}
