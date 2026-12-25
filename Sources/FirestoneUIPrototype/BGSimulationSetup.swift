import Foundation

struct BGSimulationSetup: Codable, Equatable {
  var me = 1
  var round = BGRound(id: 1, rival: 2, mine: [], theirs: [], players: [
    BGPlayer(id:1,hero:"",health:30,rank:0,tier:6),
    BGPlayer(id:2,hero:"",health:40,rank:0,tier:6)
  ], cap:0)
  var partners: BGRound?
  var tribes = [String]()

  var valid:Bool {
    func validRound(_ r:BGRound) -> Bool {
      let board = r.mine + r.theirs
      let units = board + (r.friendlyEffects?.hand ?? []) + (r.enemyEffects?.hand ?? [])
      guard r.players.count <= 16, Set(r.players.map(\.id)).count == r.players.count,
        (r.friendlyEffects?.hand.count ?? 0) <= 10, (r.enemyEffects?.hand.count ?? 0) <= 10 else { return false }
      return (1...100).contains(r.id) && r.mine.count <= 7 && r.theirs.count <= 7
        && (1...10000).contains(r.rival)
        && Set(units.map(\.id)).count == units.count
        && board.allSatisfy { $0.health > 0 }
        && units.allSatisfy { (1...100_000_000).contains($0.id) && (0...1_000_000).contains($0.attack) && (0...1_000_000).contains($0.health) && (1...7).contains($0.tier) && !$0.card.isEmpty }
        && r.players.allSatisfy { (1...10000).contains($0.id) && (1...7).contains($0.tier) && (0...1000000).contains($0.health) }
    }
    guard (1...8999).contains(me), round.rival < 9000, me != round.rival, validRound(round) else { return false }
    guard let partners else { return true }
    let seats = Set(partners.players.map(\.id))
    return partners.rival == 9002 && seats.isSubset(of:[9001,9002]) && !seats.isEmpty
      && (seats.contains(9001) || partners.mine.isEmpty)
      && (seats.contains(9002) || partners.theirs.isEmpty) && validRound(partners)
  }
  static func candidates(_ board:[BGUnit]) -> [[BGUnit]] {
    guard board.count > 1 else { return [board] }
    var options = [board]
    for i in board.indices {
      for j in board.indices where j > i {
        var copy = board
        copy.swapAt(i,j)
        options.append(copy)
      }
    }
    return options
  }
  func evaluate(search:Bool) async -> (BGRound,BGForecast,Int) {
    guard valid else { return (round,BGForecast(),0) }
    let options = search ? Self.candidates(round.mine) : [round.mine]
    let trials = BGEngine.limit / options.count
    var best = round, outcome = BGForecast(), total = 0
    var score = -1.0
    for board in options {
      if Task.isCancelled { break }
      var r = round
      r.mine = board
      let result = await BGEngine.shared.run(r, me:me, tribes:tribes, trials:trials,
        maxSeconds:search ? 1.5 : 12, partners:partners, allowBasic:false)
      guard result.count > 0 else { continue }
      total += result.count
      let value = Double(result.wins)/Double(result.count)
      if value > score { score = value; best = r; outcome = result }
    }
    return (best,outcome,total)
  }
}

struct BGSimCard: Identifiable {
  var id:String
  var kind:String
  var name:String
  var text:String
  var unit:BGUnit?
  var power:String?
  var health:Int?
  static func read(_ url:URL) -> [String:BGSimCard] {
    guard let data = try? Data(contentsOf:url),
          let rows = try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] else { return [:] }
    var byNumber = [Int:String]()
    for row in rows {
      if let n = row["dbfId"] as? Int, let id = row["id"] as? String { byNumber[n] = id }
    }
    // Some cosmetic rows omit HERO_POWER. Resolve only known playable bases,
    // independently of the order in which they occur in the card database.
    var powers = [String:String]()
    for row in rows where row["type"] as? String == "Hero" && row["battlegroundsHero"] as? Bool == true {
      if let id = row["id"] as? String, let dbf = (row["tags"] as? [String:Any])?["HERO_POWER"] as? Int {
        powers[id] = byNumber[dbf]
      }
    }
    var cards = [String:BGSimCard]()
    for row in rows {
      guard let id = row["id"] as? String, let kind = row["type"] as? String,
            row["set"] as? String == "Battlegrounds" || row["techLevel"] != nil || row["battlegroundsHero"] as? Bool == true else { continue }
      let name = row["name"] as? String ?? id
      let text = refPlainText(row["text"] as? String)
      let health = row["health"] as? Int
      var power = ((row["tags"] as? [String:Any])?["HERO_POWER"] as? Int).flatMap { byNumber[$0] }
      if kind == "Hero", power == nil, let suffix = id.range(of:"_SKIN_") {
        power = powers[String(id[..<suffix.lowerBound])]
      }
      var unit:BGUnit?
      let normalSpell = kind == "Spell" && (row["mechanics"] as? [String])?.contains("SECRET") != true
      if kind == "Battleground_spell" || normalSpell { unit = BGUnit(id:0,card:id,attack:0,health:0) }
      if kind == "Minion" {
        let m = RefMinion(id:id,name:name,text:text,tier:min(7,max(1,row["techLevel"] as? Int ?? 1)),
          attack:row["attack"] as? Int ?? 0,health:max(1,health ?? 1),races:nil,
          isBaconPool:true,mechanics:row["mechanics"] as? [String])
        unit = BGUnit(m,id:0)
        unit?.golden = row["premium"] as? Bool == true
      }
      if kind == "Hero" && power == nil && row["battlegroundsHero"] as? Bool != true { continue }
      cards[id] = Self(id:id,kind:normalSpell ? "HandSpell" : kind,name:name,text:text,unit:unit,power:power,
        health:health.map { $0 + (row["armor"] as? Int ?? 0) })
    }
    return cards
  }
}
