import Foundation

/// Conservative draft features, extracted solely from the local card catalog.
/// An unmatched effect stays untagged. Conditional effects aren't guaranteed outs.
struct ArenaAITraits {
    let earlyBody, removal, aoe, draw, resource, finisher, conditional: Bool
    let shield, rush, taunt, deathrattle, lifesteal, reborn, battlecry: Bool
    let tribes, requiresTribes: Set<String>

    var labels: [String] {
        let effects = [(earlyBody,"前期站场"), (removal,"单解"), (aoe,"群解"),
                       (draw,"过牌"), (resource,"补牌"), (finisher,"爆发"),
                       (shield,"圣盾"), (rush,"突袭"), (taunt,"嘲讽"),
                       (deathrattle,"亡语"), (lifesteal,"吸血"), (reborn,"复生"),
                       (battlecry,"战吼"), (conditional,"有条件")]
        return effects.compactMap { $0.0 ? $0.1 : nil }
    }

    private static let names = [
        "BEAST":"野兽", "UNDEAD":"亡灵", "ELEMENTAL":"元素", "MECHANICAL":"机械",
        "DRAGON":"龙", "DEMON":"恶魔", "PIRATE":"海盗", "MURLOC":"鱼人",
        "DRAENEI":"德莱尼", "NAGA":"纳迦", "TOTEM":"图腾", "QUILBOAR":"野猪人"
    ]

    // Compile once. Only match an explicit friendly prerequisite or payoff.
    // A generated dragon, enemy murloc or a card named 龙息… isn't a requirement.
    private static let support = try! NSRegularExpression(pattern:
        #"(?:你控制着(?:一个|一只)?(?:其他)?|你(?:的)?手牌中(?:有|每有一张|所有)|你(?:在上个回合)?使用过|你(?:的)?其他|(?:一个|一只|其他)友方|使你的(?:所有)?|你召唤(?:一个|一只))("#
        + names.values.sorted().joined(separator:"|") + #")(?=牌|[，。；]|获得|拥有|的|死亡|攻击|时|后|$)"#)
    private static let markup = try! NSRegularExpression(pattern: #"<[^>]*>|\[x\]|\s|\$|_"#)
    private static let splash = try! NSRegularExpression(pattern:
        #"对所有(?:其他)?(?:敌方随从|随从|敌人|角色)造成[1-9]\d*点伤害|消灭所有(?:其他)?(?:敌方)?随从|将所有敌方随从移出对战"#)
    private static let single = try! NSRegularExpression(pattern:
        #"消灭一个(?:受伤的|攻击力(?:大于或等于|小于或等于)\d+的)?(?:敌方)?随从|使一个(?:敌方)?随从变形成为[01]/[01]|对一个(?:敌方随从|随从|敌人|角色)造成[1-9]\d*点伤害"#)
    // Unqualified spell damage in Hearthstone can hit a character. Randomly
    // distributed missiles, self-damage and minion-only spells cannot count here.
    private static let directed = try! NSRegularExpression(pattern:
        #"(?:^|[：。；]|，(?:则|便)|(?<!随机)对一个(?:敌人|角色))造成([1-9]\d*)点伤害(?!，随机分配)"#)
    private static let delayed = try! NSRegularExpression(pattern:
        #"“|(?:^|。)(?:亡语|法术迸发|过量治疗|奥秘|激励|超杀|荣誉消灭|每当|在你的回合结束时|在你的下个回合)"#)
    private static let drawCards = try! NSRegularExpression(pattern:
        #"(?:^|[，：。；]|并|便|则|牌库中)抽[一二三四五六七八九十两1-9]张[^，。；]{0,18}牌"#)
    private static let generate = try! NSRegularExpression(pattern:
        #"(?:^|[，：。；]|并|便|则|随机)获取[一二三四五六七八九十两1-9]张|将[^，。；]{1,22}置入你的手牌"#)
    private static let discover = try! NSRegularExpression(pattern:
        #"(?:^|[，：。；]|并|便|则|牌库中)发现[^，。；]{0,20}张[^，。；]{0,20}牌"#)

    init(_ card: ArenaOfficialCard) {
        let raw = card.text ?? ""
        let text = Self.markup.stringByReplacingMatches(in: raw, range:NSRange(raw.startIndex..., in:raw), withTemplate:"")
        let range = NSRange(text.startIndex..., in:text)
        func matches(_ regex:NSRegularExpression, in window:NSRange? = nil) -> Bool {
            regex.firstMatch(in:text, range:window ?? range) != nil
        }
        func mentions(_ phrases:[String]) -> Bool { phrases.contains { text.contains($0) } }
        // Only fall back to leading printed keywords when mechanics are missing.
        // A Battlecry giving another minion Divine Shield shouldn't get Shield.
        let tags = Set(card.mechanics ?? [])
        let leading = text.prefix { !"：。；".contains($0) }.split(separator:"，")
        func printed(_ key:String, _ zh:Substring) -> Bool {
            tags.contains(key) || (card.mechanics == nil && leading.contains(zh))
        }
        shield = printed("DIVINE_SHIELD","圣盾")
        rush = printed("RUSH","突袭")
        taunt = printed("TAUNT","嘲讽")
        deathrattle = printed("DEATHRATTLE","亡语")
        lifesteal = printed("LIFESTEAL","吸血")
        reborn = printed("REBORN","复生")
        battlecry = printed("BATTLECRY","战吼")

        let minion = card.type == "MINION"
        let races = card.races ?? []
        tribes = minion ? (races.contains("ALL") ? Set(Self.names.values)
                           : Set(races.compactMap { Self.names[$0] })) : []
        requiresTribes = Set(Self.support.matches(in:text, range:range).compactMap { match in
            Range(match.range(at:1), in:text).map { String(text[$0]) }
        })
        conditional = !requiresTribes.isEmpty || mentions(["如果","每当","每有","每使用","连击：","奥秘：",
            "法术迸发：","腐蚀：","压轴：","流放：","过量治疗：","受伤的","在你","当你","休眠","随机","消耗残骸","攻击力大于","攻击力小于"])
        earlyBody = minion && (1...2).contains(card.cost ?? -1) && (card.health ?? 0) > 0
            && (card.attack ?? 0) > 0 && !tags.contains("CANT_ATTACK")
            && !mentions(["休眠","无法攻击","无法进行攻击","不能攻击","无法使用","才能使用"])
        draw = matches(Self.drawCards)
        resource = matches(Self.generate) || (matches(Self.discover)
            && !mentions(["发现并","并施放它","并召唤它","并装备它","并使用它","并施放该","并召唤该"]))
        // Stop at delayed or quoted effects. Damage in a granted Deathrattle
        // isn't available as an immediate answer.
        let end = Self.delayed.firstMatch(in:text,range:range)?.range.location ?? range.length
        let window = NSRange(location:0,length:end)
        let direct = Self.directed.firstMatch(in:text, range:window).flatMap {
            Range($0.range(at:1), in:text).flatMap { Int(text[$0]) }
        } ?? 0
        let immediate = card.type == "SPELL" || battlecry
        aoe = immediate && matches(Self.splash,in:window)
        removal = immediate && !aoe && (matches(Self.single,in:window) || direct > 0)
        finisher = (immediate && direct >= 4)
            || (minion && printed("CHARGE","冲锋") && (card.attack ?? 0) >= 4
                && !mentions(["无法攻击","不能攻击","休眠","对英雄造成伤害时，改为"]))
    }
}

enum ArenaAITraitsCheck {
    static func run() -> Bool {
        func spell(_ text:String) -> ArenaAITraits {
            ArenaAITraits(ArenaOfficialCard(id:"test",dbfId:nil,name:"",cost:2,type:"SPELL",text:text))
        }
        guard let old = try? JSONDecoder().decode(ArenaOfficialCard.self,from:
                Data(#"{"id":"m","name":"测试","type":"MINION","cost":2}"#.utf8)) else { return false }
        guard !ArenaAITraits(old).earlyBody else { return false }
        var minion = old.fillingGaps(ArenaOfficialCard(id:"m",dbfId:nil,name:"",health:3,attack:2,
                                                      races:["BEAST","DRAGON"],mechanics:["BATTLECRY"]))
        minion.text = "<b>战吼：</b>如果你的手牌中有龙牌，使一个随从获得<b>圣盾</b>。"
        let support = ArenaAITraits(minion)
        guard support.earlyBody, support.tribes == ["野兽","龙"], support.requiresTribes == ["龙"],
              support.conditional, !support.shield, support.battlecry else { return false }
        minion.text = "<b>休眠</b>2回合。"
        guard !ArenaAITraits(minion).earlyBody else { return false }
        let flamestrike = spell("对所有敌方随从造成$5点伤害。")
        let fireball = spell("造成$6点伤害。")
        let selfHarm = spell("抽三张牌。对你的英雄造成$3点伤害。")
        return flamestrike.aoe && !flamestrike.removal && !flamestrike.finisher
            && fireball.removal && fireball.finisher && !fireball.earlyBody
            && selfHarm.draw && !selfHarm.removal && !selfHarm.resource
            && !spell("每当你抽一张牌时，召唤一只野兽。").draw
            && !spell("消灭一个友方随从，召唤两条龙。").removal
            && !spell("造成$10点伤害，随机分配到所有敌人身上。").finisher
            && !spell("使你的所有随从获得+1/+1。").aoe
            && !spell("使所有随从获得“亡语：对所有随从造成2点伤害。”").aoe
            && !spell("奥秘：当一个随从攻击时，对所有敌人造成2点伤害。").aoe
            && spell("<b>发现</b>一张法术牌。").resource
            && !spell("发现并施放一张法术牌。").resource
            && spell("召唤一条龙。消灭一个敌方鱼人。").requiresTribes.isEmpty
            && spell("消灭一个受伤的敌方随从。").removal
            && spell("将一张法术牌置入你的手牌。").resource
    }
}
