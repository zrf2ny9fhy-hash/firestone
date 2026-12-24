import AppKit

@MainActor enum CounterChecks {
    static func run() throws {
        func check(_ ok:Bool,_ message:String) throws {
            if !ok { throw NSError(domain:"counter check "+message,code:1) }
        }
        let prefs = SettingsCenterBackend.shared
        let items = prefs.pages.flatMap(\.sections).flatMap(\.items)
        let keys = MatchCounterHistory.ids.union(TavernCounters.ids)
        let missing = keys.subtracting(items.map(\.id))
        try check(missing.isEmpty,"missing settings \(missing)")
        try check(items.filter { keys.contains($0.id) }.allSatisfy(SettingsCenterBackend.supported),"unbound option")
        for league in LadderInferenceEngine.leagues {
            for n in 1...10 {
                let name = "RankedPlay_Medal_Portrait_"+league+String(format:"_%02d",n)
                try check(LadderMedal.asset(name)?.isValid == true && LadderMedal.asset("Ranked_Medal_Frame_"+league)?.isValid == true,name)
            }
        }
        for name in ["legend","Medal_Wild","battlegrounds","battlegrounds-duo","timewarped_tier_1","timewarped_tier_2"] + (0...12).map({ "arena\($0)wins" }) {
            try check(LadderMedal.asset(name)?.isValid == true,name)
        }
        for name in ["arena_new","arena_underground"] { try check(LadderMedal.asset(name,ext:"webp")?.isValid == true,name) }
        try check(BGTierArtStore.images.count == 7,"tavern tiers")
        try check(LadderMedal.parts("钻石 5 · 2星")?.number == "5" && LadderMedal.parts("Legend 12345")?.number == "12345" && LadderMedal.parts("Unknown") == nil,"rank parse")
        var m = LiveMatch()
        func log(_ s:String) { m.consume("D 10:02:03.0000000 GameState.DebugPrintPower() - "+s) }
        func unit(_ id:Int,_ name:String,_ owner:Int,_ zone:String,_ kind:String = "MINION") {
            log("FULL_ENTITY - Creating ID=\(id) CardID=\(name)")
            log("tag=ZONE value="+zone)
            log("tag=CARDTYPE value="+kind)
            log("tag=CONTROLLER value=\(owner)")
        }
        func move(_ id:Int,_ zone:String) { log("TAG_CHANGE Entity=\(id) tag=ZONE value="+zone) }
        func counters(_ p:Int) -> [String:String] {
            Dictionary(uniqueKeysWithValues:m.tracked.items(for:p,match:m,catalog:[:],enabled:{_ in true}).map { ($0.id,$0.value) })
        }
        log("CREATE_GAME")
        log("Player EntityID=2 PlayerID=1")
        log("Player EntityID=3 PlayerID=2")
        m.me = 1
        log("TAG_CHANGE Entity=GameEntity tag=STEP value=MAIN_ACTION")
        unit(10,"TTN_401",1,"PLAY")
        move(10,"PLAY")
        try check(counters(1)["playerAstralAutomatonCounter"] == "1" && m.tracked.plays.isEmpty,"summon once")
        move(10,"HAND")
        log("BLOCK_START BlockType=PLAY Entity=10 Target=0")
        move(10,"PLAY")
        log("BLOCK_END")
        try check(counters(1)["playerAstralAutomatonCounter"] == "2" && m.tracked.plays[1]?.count == 1,"replay")
        unit(11,"SW_075",2,"HAND"); move(11,"GRAVEYARD")
        try check(counters(2)["opponentElwynnBoarCounter"] == nil,"discard")
        move(11,"PLAY"); move(11,"GRAVEYARD"); move(11,"GRAVEYARD")
        try check(counters(2)["opponentElwynnBoarCounter"] == "1" && counters(1)["playerElwynnBoarCounter"] == nil,"deaths")
        unit(12,"REV_845",1,"PLAY"); move(12,"REMOVEDFROMGAME")
        try check(counters(1)["playerVolatileSkeletonCounter"] == nil,"banish")
        log("TAG_CHANGE Entity=2 tag=CORPSES_SPENT_THIS_GAME value=7")
        log("TAG_CHANGE Entity=2 tag=CORPSES_SPENT_THIS_GAME value=7")
        try check(counters(1)["playerCorpseSpentCounter"] == "7","absolute tag")
        unit(13,"TSC_829",1,"HAND"); log("tag=COST value=0")
        try check(counters(1)["playerNagaGiantCounter"] == "0","actual zero")
        unit(14,"EDR_464e2",2,"PLAY","ENCHANTMENT");log("tag=TAG_SCRIPT_DATA_NUM_1 value=3")
        try check(counters(2)["opponentTyrandeCounter"] == "3","enchantment")
        move(14,"REMOVEDFROMGAME")
        try check(counters(2)["opponentTyrandeCounter"] == nil,"expired")
        unit(15,"TEST_LOCATION",1,"PLAY","LOCATION")
        log("BLOCK_START BlockType=PLAY Entity=15 Target=0")
        log("BLOCK_END")
        try check(counters(1)["playerLocationsUsedCounter"] == "1","location activation")
        log("TAG_CHANGE Entity=2 tag=STARSHIP_LAUNCH_COST_DISCOUNT value=3")
        let discount = "decktracker-your-deck::playerProtossSpellsCounter#2"
        try check(counters(1)[discount] == "3" && counters(1)["decktracker-your-deck::playerProtossSpellsCounter"] == nil,"independent launch")
        unit(16,"TEST_HERO",1,"PLAY","HERO")
        log("tag=HEALTH value=40")
        log("TAG_CHANGE Entity=2 tag=MAXRESOURCES value=10")
        let caps = m.resourceCaps(1,always:false)
        try check(caps.health == 40 && caps.mana == nil && m.resourceCaps(1,always:true).mana == 10,"resource caps")
        try check(m.tracked.items(for:1,match:m,catalog:[:],enabled:{_ in false}).isEmpty,"disabled")
        log("CREATE_GAME")
        try check(counters(1).isEmpty && counters(2).isEmpty,"reset")
        var play = TavernPlayCounts()
        play.record("BG31_816",kind:"MINION",target:nil)
        play.record("BG26_502t",kind:"SPELL",target:nil)
        play.record("BG26_502t",kind:"SPELL",target:nil)
        try check(play.spells.count == 1 && play.minions == 1 && play.elementals == 1,"distinct spells")
        play.nextTurn()
        try check(play.spells.isEmpty && play.minions == 0 && play.elementals == 0,"new turn")
        try check(TavernCounters.special("BloodGem",["BACON_BLOODGEMBUFFATKVALUE":3]) == "+4/+1","gem base")
        try check(TavernCounters.special("Magmaloc",["magmalocFactor":2,"minionPlays":3]) == "+8/+8","golden")
        try check(TavernCounters.special("FreeRefresh",["BACON_FREE_REFRESH_COUNT":0]) == nil,"consumed")
        try check(TavernCounters.special("SpellsPlayed",["NUM_SPELLS_PLAYED_THIS_GAME":7]) == "2组 1/3","spell groups")
        print("PASS rank art, replay badges, counter registry",keys.count,"settings, play / summon / death / zero / reset")
    }
}
