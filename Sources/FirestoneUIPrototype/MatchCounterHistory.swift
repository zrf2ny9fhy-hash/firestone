import Foundation

/// Only facts seen during this game, never the identity of a concealed card.
struct MatchCounterHistory {
    static let playerTags:Set<String> = [
        "CORPSES_SPENT_THIS_GAME","OVERLOAD_THIS_GAME","OVERLOAD_OWED","OVERLOAD_LOCKED",
        "NUM_HERO_POWER_DAMAGE_THIS_GAME","NUM_FRIENDLY_MINIONS_THAT_DIED_THIS_GAME",
        "INVOKE_COUNTER","IMBUES_THIS_GAME","NUM_SPELLS_PLAYED_THIS_GAME","SPELLS_PLAYED_THIS_TURN",
        "RESOURCES","TEMP_RESOURCES","MAXRESOURCES","STARSHIP_LAUNCH_COST_DISCOUNT"
    ]
    var summoned = [Int:[String]](), dead = [Int:[String]]()
    var draws = [Int:Int](), shuffles = [Int:Int](), attacks = [Int:Int](), plagues = [Int:Int]()
    var shuffled = Set<Int>()
    var destroyedInDeck = 0
    var selfDamage = [Int:Int](), curses = [Int:Int](), launches = [Int:Set<Int>]()
    var choices = [Int:[String]](), choiceSource = [Int:(Int,String)]()
    struct Play {
        let id:String
        let turn:Int
        let cost:Int?
        let target:Int?
        let generated:Bool
        let kind:String
        let activation:Bool
    }
    var plays = [Int:[Play]]()
    mutating func play(_ e:LiveEntity,turn:Int,cost:Int?,target:Int?,local:Int?) {
        guard !e.card.isEmpty, !e.concealed, e.owner > 0, e.type != "HERO_POWER",
              e.zone != "SECRET" || e.owner == local || e.goal > 0 else { return }
        plays[e.owner,default:[]].append(Play(id:e.card,turn:turn,cost:cost,target:target,generated:e.generated,kind:e.type,activation:e.type == "LOCATION" && e.zone == "PLAY"))
    }
    mutating func revealShuffle(_ e:LiveEntity) {
        if ["TTN_450t","TTN_450t2","TTN_450t3"].contains(e.card), (1...2).contains(e.owner) {
            plagues[3-e.owner,default:0] += 1
        }
    }
    static let shared = """
    AbyssalCurse BonelordFrostwhisper CeaselessExpanse DamageTakenOnYourTurn DarkGifts Discovers RafaamTime
    AstralAutomaton EarthenGolem ElwynnBoar VolatileSkeleton Galakrond HeroPowerDamage Imbue JadeGolem Pogo Relic
    Watchpost AvianaElunesChosen CardsDrawn ChaoticTendril CorpseSpent DeadMinionsThisGame DiveTheGolakkaDepths
    DragonsSummoned ElementalStreak ElizaGoreblade Kiljaeden LibramReduction PiratesSummoned ProtossMinionReduction
    SeaShanty Shockspitter Tyrande WheelOfDeath RenferalTheMalignant WindrunnerSisters Anachronos
    """
    static let mine = """
    CardsPlayedFromAnotherClass LocationsUsed RuniTemporalGuardian
    Ysondre Bolner CardsShuffledIntoDeck ChainedGuardian DragoncallerAlanna Elemental GiftsPlayed Libram
    Lightray Overdraft OverloadThisGame Queensguard SpellsOnFriendlyCharacters ThirstyDrifter TreantDead Treant
    GardensGrace NagaGiant
    """
    static let ids:Set<String> = {
        var keys:Set<String> = ["opponentStarshipsLaunchedCounter","opponentProtossSpellsCounter","playerFriendlyDeadMinionsThisGameCounter2",
                                "opponentFriendlyDeadMinionsThisGameCounter","playerTableFlipCounter","opponentTableFlipCounter","opponentCardsShuffledIntoDeckCounter_",
                                "decktracker-your-deck::playerProtossSpellsCounter","decktracker-your-deck::playerProtossSpellsCounter#2"]
        for name in shared.split(whereSeparator:\.isWhitespace) {
            for side in ["player","opponent"] { keys.insert(side+name+"Counter") }
        }
        for name in mine.split(whereSeparator:\.isWhitespace) { keys.insert("player"+name+"Counter") }
        return keys
    }()

    func items(for p:Int, match:LiveMatch, catalog:[String:RefCard], enabled:(String)->Bool) -> [TrackerCounterSeed] {
        let local = match.me == p
        let prefix = local ? "player" : "opponent"
        var out = [TrackerCounterSeed]()
        func add(_ name:String,_ label:String,_ value:Int,_ card:String? = nil,_ detail:String? = nil,zero:Bool = false, display:String? = nil) {
            let key:String
            switch (local,name) {
            case (true,"ProtossSpells"): key = "decktracker-your-deck::playerProtossSpellsCounter"
            case (true,"NextLaunch"): key = "decktracker-your-deck::playerProtossSpellsCounter#2"
            case (false,"CardsShuffledIntoDeck"): key = "opponentCardsShuffledIntoDeckCounter_"
            default: key = prefix+name+"Counter"+(local && name == "FriendlyDeadMinionsThisGame" ? "2" : "")
            }
            guard Self.ids.contains(key),enabled(key),value > 0 || (zero && value == 0) else { return }
            out.append(.init(id:key,label:label,value:display ?? String(value),cardID:card,
                             icon:card == nil ? "sf.number" : nil,tooltip:detail ?? "\(label) · \(value)"))
        }
        func base(_ s:String) -> String { s.hasPrefix("CORE_") ? String(s.dropFirst(5)) : s }
        func ref(_ id:String) -> RefCard? { catalog[id] ?? catalog[base(id)] }
        func hasRace(_ id:String,_ race:String) -> Bool {
            ref(id)?.races?.contains { $0.uppercased() == race || $0.uppercased() == "ALL" } == true
        }
        func treant(_ id:String) -> Bool {
            let c = ref(id)
            return c?.name == "树人" || c?.nameEN == "Treant" || c?.name == "Treant" || c?.mechanics?.contains("TREANT") == true
        }
        let live = match.entities.values.filter { $0.owner == p && !$0.concealed }
        let effects = live.filter { $0.type == "ENCHANTMENT" && $0.zone == "PLAY" }
        let hand = live.filter { $0.zone == "HAND" }
        let tags = match.counters[p] ?? [:]
        let sums = (summoned[p] ?? []).map(base), deaths = (dead[p] ?? []).map(base)
        let used = (plays[p] ?? []).filter { !$0.activation }, ids = used.map { base($0.id) }
        let spells = used.filter { $0.kind == "SPELL" || ref($0.id)?.type.uppercased() == "SPELL" }
        for (name,label,id) in [("ElwynnBoar","野猪死亡","SW_075"),("VolatileSkeleton","骷髅死亡","REV_845"),("Ysondre","伊森德雷死亡","EDR_465")] {
            let n = deaths.filter { $0 == id }.count
            add(name,label,n,id,name == "ElwynnBoar" ? "艾尔文野猪死亡 \(n) / 7" : nil)
        }
        add("AstralAutomaton","星界自动机召唤",sums.filter { $0 == "TTN_401" }.count,"TTN_401")
        add("EarthenGolem","土灵召唤",sums.filter { $0 == "TTN_900t" }.count,"TTN_900t")
        add("Watchpost","哨所召唤",sums.filter { ["BAR_074","BAR_075","BAR_076"].contains($0) }.count,"BAR_074")
        add("JadeGolem","青玉魔像召唤",sums.filter { $0.hasPrefix("CFM_712_t") || $0.hasPrefix("JAIL_504tt") }.count,"CFM_712_t01")
        add("Treant","树人召唤",sums.filter(treant).count,sums.first(where:treant))
        add("TreantDead","树人死亡",deaths.filter(treant).count,deaths.first(where:treant))
        for (name,label,race) in [("DragonsSummoned","龙召唤","DRAGON"),("PiratesSummoned","海盗召唤","PIRATE")] {
            let list = sums.filter { hasRace($0,race) }
            add(name,label,list.count,list.last)
        }
        for (name,label,id) in [("Pogo","蹦蹦兔","BOT_283"),("ChaoticTendril","混乱触须","YOG_514"),("RenferalTheMalignant","雷弗拉尔","EDR_526")] {
            add(name,label,ids.filter { $0 == id }.count,id)
        }
        let sisters = ["TIME_609","TIME_609t1","TIME_609t2"].filter(ids.contains)
        add("WindrunnerSisters","风行者姐妹",sisters.count,"TIME_609",sisters.compactMap { ref($0)?.name }.joined(separator:"、"))
        let relics = ids.filter { ["REV_943","REV_508","REV_834"].contains($0) }
        if !relics.isEmpty { add("Relic","下一张圣物",relics.count+1,relics.last,"根据已观测到的圣物出牌计算，可能不含额外施放") }
        let librams = ids.filter { ["BT_011","BT_024","BT_025","YOP_011","GDB_137","GDB_138","GDB_139"].contains($0) }
        add("Libram","使用圣契",librams.count,librams.last)
        add("LibramReduction","圣契减费",effects.reduce(0) { n,e in
            n + (e.card == "BT_026e" ? 2 : ["BT_020e","GDB_726e"].contains(e.card) ? 1 : 0)
        },"BT_025")
        add("AbyssalCurse","深渊诅咒最高伤害",curses[p] ?? 0,"TSC_955t")
        add("StarshipsLaunched","星舰发射",launches[p]?.count ?? 0)
        let rafaams = ids.filter { id in id == "TIME_005" || (1...9).contains(where: { id == "TIME_005t"+String($0) }) }
        add("RafaamTime","不同拉法姆",Set(rafaams).count,"TIME_005","不同拉法姆 \(Set(rafaams).count) / 10，共打出 \(rafaams.count) 次")
        let gifts = Set(live.filter { $0.isGift && $0.type == "SPELL" && !["SETASIDE","REMOVEDFROMGAME"].contains($0.zone) }.map(\.card)).subtracting([""])
        add("DarkGifts","不同黑暗之赐",gifts.count,gifts.sorted().first)
        let discovers = (choices[p] ?? []).filter { ref($0)?.mechanics?.contains("DISCOVER") == true }
        add("Discovers","已确认发现",discovers.count,discovers.last)
        add("DamageTakenOnYourTurn","自己回合承伤",selfDamage[p] ?? 0,nil,"自己回合观察到的生命及护甲损失")
        if let hero = match.classes[p]?.uppercased() {
            let other = used.filter { play in
                guard let classes = ref(play.id)?.classes?.map({$0.uppercased()}), !classes.isEmpty else { return false }
                return !classes.contains(hero) && !classes.contains("NEUTRAL")
            }
            add("CardsPlayedFromAnotherClass","其他职业牌",other.count,other.last?.id)
        }
        let locations = (plays[p] ?? []).filter { $0.kind == "LOCATION" }
        add("LocationsUsed","地标激活",locations.filter { $0.activation }.count,locations.last?.id)
        if let last = used.last(where: { $0.id == "TIME_EVENT_998" }), last.turn < match.turn {
            let delta = (match.turn-last.turn+1)/2
            if delta <= 2 && live.contains(where:{ $0.card == "TIME_EVENT_998e1" && $0.zone == "PLAY" }) {
                add("RuniTemporalGuardian","露妮等待回合",delta,last.id)
            }
        }
        let countdown = effects.filter { ["RLK_591e","RLK_591e1"].contains($0.card) }.compactMap(\.script1).min()
        add("BonelordFrostwhisper","白骨领主剩余回合",countdown ?? 0,"RLK_591")
        add("GiftsPlayed","使用衍生卡",used.filter(\.generated).count)
        add("ChainedGuardian","洗入对方的疫病",plagues[p] ?? 0,"TTN_450t")
        add("CardsShuffledIntoDeck","加入牌库",shuffles[p] ?? 0)
        add("CardsDrawn","从牌库进入手牌",draws[p] ?? 0)
        add("Shockspitter","英雄攻击",attacks[p] ?? 0)
        func deathsOf(_ side:Int) -> Int { match.counters[side]?["NUM_FRIENDLY_MINIONS_THAT_DIED_THIS_GAME"] ?? dead[side]?.count ?? 0 }
        let actions = plays.values.reduce(0) { $0 + $1.filter { !$0.activation }.count }
        let total = actions + draws.values.reduce(0,+) + deathsOf(1) + deathsOf(2) + destroyedInDeck
        add("CeaselessExpanse","无界空宇已观测减费",total,"GDB_142","双方已知出牌、抽牌、死亡及从牌库摧毁的牌。隐藏事件可能不完整")
        add("FriendlyDeadMinionsThisGame","己方随从死亡",deathsOf(p))
        add("DeadMinionsThisGame","双方随从死亡",deathsOf(1)+deathsOf(2))
        add("CorpseSpent","已消耗残骸",tags["CORPSES_SPENT_THIS_GAME"] ?? 0)
        add("OverloadThisGame","累计过载",tags["OVERLOAD_THIS_GAME"] ?? 0)
        add("Overdraft","强行透支",(tags["OVERLOAD_OWED"] ?? 0)+(tags["OVERLOAD_LOCKED"] ?? 0))
        add("Galakrond","祈求",tags["INVOKE_COUNTER"] ?? 0)
        add("Imbue","灌注",tags["IMBUES_THIS_GAME"] ?? 0)
        add("HeroPowerDamage","英雄技能伤害",tags["NUM_HERO_POWER_DAMAGE_THIS_GAME"] ?? 0)
        add("Lightray","圣骑士牌",used.filter { ref($0.id)?.classes?.contains("PALADIN") == true }.count)
        let protoss = spells.filter { ref($0.id)?.mechanics?.contains("PROTOSS") == true }
        add("ProtossSpells","巨像伤害",protoss.count,protoss.last?.id,"已用星灵法术 \(protoss.count) 张",display:"2×\(1+protoss.count)")
        if local { add("NextLaunch","下一艘星舰发射减费",tags["STARSHIP_LAUNCH_COST_DISCOUNT"] ?? 0) }
        add("DragoncallerAlanna","高费法术",spells.filter { ($0.cost ?? -1) >= 5 }.count,nil,"按已知实际消耗统计至少 5 费的法术")
        add("ThirstyDrifter","一费牌",used.filter { $0.cost == 1 }.count)
        add("SeaShanty","以角色为目标的法术",spells.filter { $0.target != nil }.count,"VAC_558")
        add("SpellsOnFriendlyCharacters","对己方角色施法",spells.filter { $0.target == p }.count)
        if hand.contains(where:{$0.card == "TSC_213"}) {
            add("Queensguard","本回合法术",tags["SPELLS_PLAYED_THIS_TURN"] ?? spells.filter { $0.turn == match.turn }.count,"TSC_213")
        }
        if hand.contains(where:{$0.card == "SW_115"}),
           let first = used.first(where: { $0.turn == match.turn && ref($0.id)?.mechanics?.contains("BATTLECRY") == true }) {
            add("Bolner","首张战吼",1,first.id,ref(first.id)?.name)
        }
        for (name,label,id) in [("GardensGrace","花园惠景费用","TSC_061"),("NagaGiant","纳迦巨人费用","TSC_829"),("TableFlip","掀桌子费用","TOY_883")] {
            if let n = hand.filter({ base($0.card) == id }).compactMap(\.cost).min() { add(name,label,n,id,zero:true) }
        }
        let elementals = used.filter { hasRace($0.id,"ELEMENTAL") }
        if let active = match.activePlayer {
            let previous = match.turn - (active == p ? 2 : 1)
            add("Elemental","上回合元素",elementals.filter { $0.turn == previous }.count)
            let turns = Set(elementals.map(\.turn))
            var cursor = active == p && turns.contains(match.turn) ? match.turn : previous
            var streak = 0
            while cursor > 0 && turns.contains(cursor) { streak += 1; cursor -= 2 }
            add("ElementalStreak","连续元素回合",streak)
        }
        if !local, let cost = ref("TOY_883")?.cost,
           !hand.contains(where:{ base($0.card) == "TOY_883" && $0.cost != nil }) {
            let count = match.cards(p,"HAND").count
            if count > 0 {
                add("TableFlip","掀桌子估算费用",max(0,cost-count+1),"TOY_883","按对方手牌数量估算，不代表对方持有此牌，未计额外费用修正",zero:true)
            }
        }
        if let last = used.last(where: { $0.id == "RLK_919" }) {
            add("Anachronos","返回前剩余回合",(5-match.turn+last.turn)/2,"RLK_919")
        }
        for (name,label,id,art) in [("AvianaElunesChosen","艾维娜剩余回合","EDR_895t","EDR_895"),
            ("Tyrande","剩余双施","EDR_464e2","EDR_464"),("WheelOfDeath","轮盘倒计时","TOY_529e1","TOY_529"),
            ("Kiljaeden","恶魔增益","GDB_145e","GDB_145"),("ElizaGoreblade","伊丽扎攻击加成","VAC_426e","VAC_426")] {
            let relevant = effects.filter { $0.card == id }
            let n = relevant.reduce(0) { count,e in
                count + ((id == "GDB_145e" ? e.script2 : id == "VAC_426e" ? e.stacks : e.script1) ?? 0)
            }
            add(name,label,n,art)
        }
        let permanent = effects.filter { $0.card == "SC_755e" }.reduce(0) { $0+($1.stacks ?? 1) }
        let next = 3*effects.filter { $0.card == "SC_751e" }.count
        add("ProtossMinionReduction","星灵随从减费",permanent+next,"SC_754","整局减费 \(permanent)，下一张额外减费 \(next)")
        add("DiveTheGolakkaDepths","潜入葛拉卡",live.first { $0.zone == "SECRET" && $0.card == "TLC_426" }?.script1 ?? 0,"TLC_426")
        return out
    }
}
