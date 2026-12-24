import Foundation

/// Card tags and races projected from the reference data. A shop purchase is not a play.
enum TavernCounters {
    static let rules: [String:[String:Int]] = {
        for root in FSResources.roots {
            if let bytes = try? Data(contentsOf:root.appendingPathComponent("CounterRules.json")),
               let values = try? JSONDecoder().decode([String:[String:Int]].self,from:bytes) { return values }
        }
        return [:]
    }()
    static let group = max(1,rules["BG31_035"]?["TAG_SCRIPT_DATA_NUM_1"] ?? 3)
    static let tags:Set<String> = [
        "TAVERN_SPELLS_PLAYED_THIS_GAME","BACON_FREE_REFRESH_COUNT","BACON_ELEMENTAL_BUFFATKVALUE",
        "BACON_ELEMENTAL_BUFFHEALTHVALUE","TAVERN_SPELL_ATTACK_INCREASE","TAVERN_SPELL_HEALTH_INCREASE",
        "BACON_VOLUMIZER_ATTACK_BUFF","BACON_VOLUMIZER_HEALTH_BUFF","BACON_PIRATES_PLAYED_THIS_GAME",
        "NUM_MINIONS_PLAYED_THIS_TURN"
    ]
    static let cards:[String:(String,String)] = [
        "Baller":("投球手","BG31_816"), "Beetle":("甲虫","BG28_603t"), "BloodGem":("鲜血宝石","BG20_GEM"),
        "DeepBlue":("深沉蓝调","BG26_502t"), "ElementalPowersBuff":("元素增益","BG32_841"),
        "ElementalTavernBuff":("酒馆元素","BGS_104"), "FreeRefresh":("免费刷新","BGS_116"),
        "LordOfGains":("本回合法术种类","BG27_083"), "Magmaloc":("熔岩鱼人","BG25_046"),
        "Majordomo":("本回合元素","BGS_105"), "RightmostBuff":("最右随从","BG34_857"),
        "Southsea":("购买海盗","BGS_048"), "SpellsPlayed":("法术进度","BG31_035"),
        "TavernSpellsBuff":("酒馆法术增益","BG28_168"), "TavernBuff":("酒馆随从","BG25_041"),
        "TuskarrRaider":("打出海盗","TB_BaconShop_HERO_18_Buddy"), "UndeadArmy":("亡灵攻击","BG25_007"),
        "VolumizerBuff":("扩音机","BG34_173")
    ]
    static var ids: Set<String> { Set(cards.keys.map { "playerBgs"+$0+"Counter" }) }
    static func special(_ key:String,_ v:[String:Int]) -> String? {
        func pair(_ a:String,_ b:String, base:Int = 0) -> String? {
            let x = v[a] ?? 0, y = v[b] ?? 0
            guard x > 0 || y > 0 else { return nil }
            return "+\(x+base)/+\(y+base)"
        }
        func positive(_ n:Int) -> String? { n > 0 ? String(n) : nil }
        switch key {
        case "BloodGem":
            let a = v["BACON_BLOODGEMBUFFATKVALUE"] != nil ? "BACON_BLOODGEMBUFFATKVALUE" : "BLOOD_GEM_ATTACK_BUFF"
            let b = v["BACON_BLOODGEMBUFFHEALTHVALUE"] != nil ? "BACON_BLOODGEMBUFFHEALTHVALUE" : "BLOOD_GEM_HEALTH_BUFF"
            return pair(a,b,base:1)
        case "Baller":
            guard let sold = v["BG31_816pe.1"], sold > 0 else { return nil }
            return "+\(sold + (rules["BG31_816"]?["TAG_SCRIPT_DATA_NUM_1"] ?? 1))"
        case "Beetle": return pair("BG31_808pe.1","BG31_808pe.2")
        case "DeepBlue":
            guard let n = v["BG26_502pe.1"], n > 0, let tags = rules["BG26_502t"],
                  let a = tags["TAG_SCRIPT_DATA_NUM_1"], let b = tags["TAG_SCRIPT_DATA_NUM_2"] else { return nil }
            return "+\(n*a)/+\(n*b)"
        case "UndeadArmy": return positive(v["BG25_011pe.1"] ?? 0).map { "+"+$0 }
        case "TavernBuff": return pair("BG_ShopBuff.1","BG_ShopBuff.1")
        case "RightmostBuff": return pair("BG34_854pe.1","BG34_854pe.2")
        case "ElementalTavernBuff":
            let n = (v["BG_ShopBuff_Elemental.1"] ?? 0)+(v["BG30_MagicItem_544pe.1"] ?? 0)
            return n > 0 ? "+\(n)/+\(n)" : nil
        case "ElementalPowersBuff": return pair("BACON_ELEMENTAL_BUFFATKVALUE","BACON_ELEMENTAL_BUFFHEALTHVALUE")
        case "TavernSpellsBuff": return pair("TAVERN_SPELL_ATTACK_INCREASE","TAVERN_SPELL_HEALTH_INCREASE")
        case "VolumizerBuff": return pair("BACON_VOLUMIZER_ATTACK_BUFF","BACON_VOLUMIZER_HEALTH_BUFF")
        case "FreeRefresh": return positive(v["BACON_FREE_REFRESH_COUNT"] ?? 0)
        case "SpellsPlayed":
            guard let n = v["NUM_SPELLS_PLAYED_THIS_GAME"], n > 0 else { return nil }
            return "\(n/group)组 \(n%group)/\(group)"
        case "TuskarrRaider": return positive(v["BACON_PIRATES_PLAYED_THIS_GAME"] ?? v["piratePlays"] ?? 0)
        case "Magmaloc":
            guard let factor = v["magmalocFactor"] else { return nil }
            let n = factor * (1 + (v["NUM_MINIONS_PLAYED_THIS_TURN"] ?? v["minionPlays"] ?? 0))
            return "+\(n)/+\(n)"
        case "LordOfGains": return positive(v["spellKinds"] ?? 0)
        case "Majordomo": return positive(v["elementalPlays"] ?? 0)
        case "Southsea": return positive(v["pirateBuys"] ?? 0)
        default: return nil
        }
    }
}

struct TavernPlayCounts {
    var minions = 0, elementals = 0, pirateBuys = 0, pirates = 0
    var spells = Set<String>()
    mutating func nextTurn() {
        minions = 0; elementals = 0; pirateBuys = 0; spells.removeAll()
    }
    mutating func record(_ id:String, kind:String, target:String?) {
        if id == "TB_BaconShop_DragBuy" {
            if let target { pirateBuys += TavernCounters.rules[target]?["pirate"] ?? 0 }
        } else if kind == "MINION" {
            minions += 1
            elementals += TavernCounters.rules[id]?["elemental"] ?? 0
            pirates += TavernCounters.rules[id]?["pirate"] ?? 0
        } else if ["SPELL","BATTLEGROUND_SPELL"].contains(kind), !id.isEmpty, !id.hasPrefix("TB_BaconShop_") {
            spells.insert(id)
        }
    }
}
