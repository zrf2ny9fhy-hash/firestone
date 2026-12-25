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

@main @MainActor struct Check {
  static func main() async throws {
    var config=BGSimulationSetup()
    let a=BGUnit(id:501,card:"BGS_031",attack:1,health:1)
    let b=BGUnit(id:502,card:"BGS_031",attack:10,health:10)
    config.round.mine=[a]; config.round.theirs=[b]
    var result=await BGEngine.shared.run(config.round,me:1,trials:20,allowBasic:false)
    print("blank hero",result.engine,result.count,result.losses)
    precondition(result.losses == 20)
    let other=BGUnit(id:40001,card:"BGS_031",attack:50,health:50)
    config.partners=BGRound(id:1,rival:9002,mine:[other],theirs:[],players:[BGPlayer(id:9001,hero:"",health:30,rank:0,tier:6)],cap:0)
    result=await BGEngine.shared.run(config.round,me:1,trials:20,partners:config.partners,allowBasic:false)
    print("duos",result.engine,result.count,result.wins,result.ties,result.losses)
    precondition(result.wins == 20)
    let items = BGSimCard.read(ReferenceLibraryCache.directoryURL.appendingPathComponent("bg-engine/cards.json"))
    precondition(!items.isEmpty, "Missing combat engine card database")
    // Same fixed board, enabling each effect in isolation.
    func verify(_ name:String,_ unit:BGUnit,_ rival:BGUnit,hero:String? = nil,expected:[Int]) async {
      var test = BGSimulationSetup()
      test.round.mine = [unit]
      test.round.theirs = [rival]
      if let hero {
        test.round.players[0].hero = hero
        let power = items[hero]!.power!
        var effects = BGSideEffects()
        effects.powers = [BGEffect(id:10100,card:power)]
        test.round.friendlyEffects = effects
      }
      let f = await BGEngine.shared.run(test.round,me:1,trials:32,allowBasic:false)
      precondition([f.wins,f.ties,f.losses] == expected, name)
      print("PASS",name,expected)
    }
    let cat = BGUnit(id:501,card:"BG_CFM_315t",attack:1,health:1)
    var foe = cat
    foe.id = 502
    var piece = cat
    await verify("no effect",cat,foe,expected:[0,32,0])
    piece.shield = true
    await verify("shield",piece,foe,expected:[32,0,0])
    piece = cat
    piece.reborn = true
    await verify("reborn",piece,foe,expected:[32,0,0])
    piece = cat
    piece.card = "BG_CFM_316"
    await verify("deathrattle",piece,foe,expected:[32,0,0])
    foe.health = 2
    await verify("no power",cat,foe,expected:[0,0,32])
    await verify("Illidan",cat,foe,hero:"TB_BaconShop_HERO_08",expected:[32,0,0])
    piece = cat
    piece.venom = true
    foe.health = 300
    await verify("venomous",piece,foe,expected:[0,32,0])

    foe.shield = true
    await verify("shield absorbs venom",piece,foe,expected:[0,0,32])
    foe.health = 1
    piece = cat
    piece.reborn = true
    await verify("reborn against shield",piece,foe,expected:[0,32,0])
    for id in ["TB_BaconShop_HERO_76_SKIN_F","BG34_HERO_004_SKIN_B"] {
      let base = id.components(separatedBy:"_SKIN_")[0]
      precondition(items[id]?.power != nil && items[id]?.power == items[base]?.power)
    }
    var hidden = foe
    hidden.card = "hidden"
    hidden.stealth = true
    hidden.taunt = true
    hidden.attack = 0
    var fallback = BGSimulationSetup()
    fallback.round.mine = [cat,cat,cat]
    fallback.round.theirs = [hidden,foe]
    let first = BGForecast.run(fallback.round,me:1,trials:1).example.first
    precondition(first?.contains("→ " + foe.card) == true)
    print("PASS stealth target selection and inherited hero powers")

    // One battle per selectable entry exercises the bridge, not every rule or combination.

    var counts = [String:Int](),errors = [String]()
    for card in items.values.sorted(by: { $0.id < $1.id }) {
      var x=BGSimulationSetup()
      x.round.mine=[a];x.round.theirs=[b]
      var e=BGSideEffects()
      let effect=BGEffect(id:10100,card:card.id)
      switch card.kind {
      case "Minion":
        var u=card.unit!
        u.id=501;x.round.mine=[u]
      case "Hero":
        x.round.players[0].hero=card.id
        if let power=card.power { e.powers=[BGEffect(id:10100,card:power,used:true)] }
      case "Hero_power":
        e.powers=[BGEffect(id:10100,card:card.id,used:true)]
      case "Battleground_quest_reward": e.rewards=[effect]
      case "Battleground_trinket": e.trinkets=[effect]
      case "Battleground_anomaly": x.round.anomalies=[card.id]
      case "Enchantment": e.enchantments=[effect]
      case "Spell": e.secrets=[effect]
      case "Battleground_spell","HandSpell":
        var u=card.unit!
        u.id=503;e.hand=[u]
      default: continue
      }
      x.round.friendlyEffects=e
      let f=await BGEngine.shared.run(x.round,me:1,trials:1,allowBasic:false)
      if !x.valid || f.count != 1 {errors.append(card.id)} else {counts[card.kind,default:0]+=1}
    }
    print("tested",counts,counts.values.reduce(0,+),"failures",errors.count,errors.prefix(15))
    precondition(errors.isEmpty && counts.count == 10)
  }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check
