import Foundation

/// Local, pre-pick information only. In particular this type cannot see results,
/// selected cards, the final list or a public statistics feed.
struct ArenaAI {
    struct Card {
        let raw: ArenaOfficialCard
        let cost: Int
        let traits: ArenaAITraits
        init?(_ raw: ArenaOfficialCard?) {
            guard let raw, !raw.id.isEmpty, !raw.id.hasPrefix("HERO_"),
                  let cost = raw.cost, (0...100).contains(cost),
                  ["MINION","SPELL","WEAPON","LOCATION"].contains(raw.type ?? "") else { return nil }
            self.raw = raw
            self.cost = cost
            traits = ArenaAITraits(raw)
        }
    }

    struct Deck {
        let cards: [Card]
        var curve = Array(repeating: 0, count: 8)
        var early = 0, answers = 0, clears = 0, resources = 0, heavy = 0
        init?(_ ids: [String]?, catalog: [String:ArenaOfficialCard]) {
            guard let ids, (1..<30).contains(ids.count) else { return nil }
            let resolved = ids.compactMap { Card(catalog[$0]) }
            guard resolved.count == ids.count, !resolved.contains(where:{
                $0.raw.type == "MINION" && $0.cost <= 2 && ($0.raw.attack == nil || $0.raw.health == nil)
            }) else { return nil }
            cards = resolved
            for c in resolved {
                let t = c.traits
                curve[min(7,c.cost)] += 1
                if t.earlyBody { early += 1 }
                if t.removal || t.rush || c.raw.type == "WEAPON" { answers += 1 }
                if t.aoe { clears += 1 }
                if t.draw || t.resource { resources += 1 }
                if c.cost >= 6 { heavy += 1 }
            }
        }
    }

    struct Assessment {
        let cost: Int
        let base, fit, support: Int
        let reasons: [String]
        let text: String
        var score: Int { base + fit + support }
    }

    // Shared feature order for all three candidates. Bump the lesson schema
    // when changing it. Index 1 is also used by the low-cost voice command.
    static let features = ["身材效率","费用","低费站场","随从","法术","武器","地标","单解","群解","过牌",
                           "资源","终结","圣盾","突袭","嘲讽","亡语","吸血","复生","战吼","有条件","套牌需求","配合"]
    static let schema = 2

    static func evaluate(_ c: Card, deck: Deck?) -> AICandidate {
        let t = c.traits, raw = c.raw
        let minion = raw.type == "MINION", weapon = raw.type == "WEAPON"
        var reasons = [String]()
        // Points are a relative, explainable prior. Cap unusual stat lines and
        // conditional payoffs so a single tag cannot dominate the whole pick.
        var body = 0
        if minion, let attack = raw.attack, let health = raw.health,
           (0...100).contains(attack), (0...100).contains(health) {
            body = min(6,max(-6,(attack + health - (2 * c.cost + 1)) * 2))
        }
        let utility = (t.aoe ? 8 : t.removal ? 5 : 0) + (t.draw ? 5 : t.resource ? 4 : 0)
        let immediate = (t.rush ? 5 : 0) + (t.shield ? 4 : 0) + (t.reborn ? 4 : 0)
        let sustain = (t.lifesteal ? 2 : 0) + (t.taunt ? 2 : 0) + (t.finisher ? 3 : 0)
        let base = 55 + body + min(16, immediate + sustain + (t.conditional ? utility/2 : utility))
            + (weapon ? 3 : 0) - (t.conditional ? 2 : 0)
        var fit = 0, support = 0
        if let d = deck {
            let n = d.cards.count
            // Scale both the target and our confidence with draft progress.
            let stage = min(1,Double(n)/24)
            func adjust(_ points: Int, _ reason: String) {
                let value = Int((Double(points) * stage).rounded())
                guard value != 0 else { return }
                fit += value
                reasons.append(reason)
            }
            if t.earlyBody {
                if d.early * 5 < n { adjust(13,"补前期站场（已有 \(d.early) 张）") }
                else if d.early * 3 > n { adjust(-6,"低费站场已充足") }
            }
            if c.cost >= 6 {
                if d.heavy * 4 >= n { adjust(-12,"高费拥挤（已有 \(d.heavy) 张）") }
                else if d.heavy * 8 < n && (minion || t.finisher) { adjust(9,"补后期威胁") }
            }
            if (3...5).contains(c.cost), d.curve[c.cost] == 0, minion {
                adjust(5,"填补 \(c.cost) 费空档")
            }
            if (t.removal || t.rush || weapon) && d.answers * 7 < n {
                adjust(t.conditional ? 3 : 7,"补单体解场")
            }
            if t.aoe && d.clears == 0 { adjust(t.conditional ? 4 : 9,"补群体解场") }
            if (t.draw || t.resource) && d.resources * 7 < n {
                adjust(t.conditional ? 3 : 7,"补手牌资源")
            }
            fit = max(-15,min(15,fit))
            if !t.requiresTribes.isEmpty {
                let hits = d.cards.filter { !$0.traits.tribes.isDisjoint(with:t.requiresTribes) }.count
                let tribe = t.requiresTribes.sorted().joined(separator:"或")
                support = hits == 0 ? -Int((stage*6).rounded()) : min(8,2*hits)
                if support != 0 { reasons.append("\(tribe)配合牌 \(hits) 张") }
            }
            let payoffs = d.cards.filter { !$0.traits.requiresTribes.isDisjoint(with:t.tribes) }.count
            if payoffs > 0 {
                support = min(8,support + min(6,payoffs*2))
                reasons.append("支持 \(payoffs) 张种族联动牌")
            }
        }
        if reasons.isEmpty {
            if body >= 2 { reasons.append("同费身材较好") }
            else if body <= -2 { reasons.append("身材偏低，留意效果收益") }
            else if t.conditional { reasons.append("收益取决于触发条件") }
            else if !t.labels.isEmpty { reasons.append(t.labels.prefix(3).joined(separator:"、")) }
            else { reasons.append("仅按已知属性估算") }
        }
        let flags = [t.earlyBody,minion,raw.type == "SPELL",weapon,raw.type == "LOCATION",
                     t.removal,t.aoe,t.draw,t.resource,t.finisher,t.shield,t.rush,t.taunt,
                     t.deathrattle,t.lifesteal,t.reborn,t.battlecry,t.conditional]
        let x = [Double(body)/6,Double(c.cost)/10] + flags.map { $0 ? 1.0 : 0.0 }
            + [Double(fit)/15, Double(support)/8]
        let text = (raw.text ?? "").replacingOccurrences(of:"<[^>]*>",with:"",options:.regularExpression)
            .replacingOccurrences(of:"\n",with:" ").replacingOccurrences(of:"[x]",with:"")
        let assessment = Assessment(cost:c.cost,base:base,fit:fit,support:support,reasons:reasons,text:text)
        let kind = ["MINION":"随从","SPELL":"法术","WEAPON":"武器","LOCATION":"地标"]
        var details = [kind[raw.type ?? ""] ?? ""]
        if let a = raw.attack, let h = raw.health, minion { details.append("\(a)/\(h)") }
        details += t.labels.prefix(4)
        return AICandidate(card:raw.id,name:raw.name.isEmpty ? raw.id : raw.name,
                           detail:details.joined(separator:" · "),features:x,arena:assessment)
    }
}

extension AIPractice {
    var arenaAdvice: String {
        let ranked = order
        guard ranked.count == 3, let top = options[ranked[0]].arena, let second = options[ranked[1]].arena else { return "" }
        if policy.arenaPersonal {
            let values = policy.rankingValues(options)
            if values[ranked[0]] == values[ranked[1]] { return "偏好相同，按原候选顺序排列。" }
            return "按历史选择和本机指导排序。可切回套牌建议对照。"
        }
        let gap = top.score - second.score
        if gap == 0 { return "最高分并列，按原候选顺序排列。可将鼠标停在卡牌上查看效果。" }
        if gap <= 3 { return "前两张只差 \(gap) 分，建议对照卡牌条件再决定。" }
        return top.reasons.joined(separator:"，") + "。比第二名高 \(gap) 分。"
    }
}
