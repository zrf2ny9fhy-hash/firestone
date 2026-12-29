import Foundation
@testable import FirestoneUIPrototype

// Targets and after-state are used strictly to verify the demonstration.
struct ActionRow: Encodable {
    let group, turn, tier, hand: Int
    let gold: Int?
    let shop, board: [String]
    let strength, stars: [Int]
    let spells: Int
    let allowed: [String]
    let label: String
}

struct ActionAudit: Encodable {
    var attempts = [String:Int]()
    var rejected = [String:Int]()
    var rows = [ActionRow]()

    var recovered = [String:Int]()
    private(set) var purchases = [RecruitSample]()
    enum CodingKeys: String, CodingKey { case attempts, rejected, rows, recovered }

    mutating func confirm(_ step: ActionStep, _ power: BGPower, recoveredEnd: Bool) {
        let pre = step.before, kind = step.source.kind
        guard let post = power.trainingShop, pre.segment == post.segment, pre.me == post.me,
              pre.turn == post.turn, pre.board.count <= 7, pre.shop.count <= 12,
              (1...7).contains(pre.tier), (0...10).contains(pre.hand) else {
            rejected[kind+".state",default:0] += 1
            return
        }
        switch kind {
        case "refresh":
            let old = Set(pre.shop.map(\.id)), new = Set(post.shop.map(\.id))
            guard !new.subtracting(old).isEmpty, old.isEmpty || !old.subtracting(new).isEmpty else {
                rejected["refresh.unchanged",default:0] += 1
                return
            }
        case "upgrade":
            guard post.tier == pre.tier+1,
                  step.source.card == String(format:"TB_BaconShopTechUp%02d_Button",post.tier) else {
                rejected["upgrade.level",default:0] += 1
                return
            }
        default:
            guard let target = step.target else { rejected[kind+".target",default:0] += 1; return }
            let (id,key) = target
            if kind == "sell" {
                guard pre.board.contains(where:{ $0.id == id && $0.card == key }),
                      !post.board.contains(where:{ $0.id == id }),
                      !power.confirmsPurchase(id,segment:pre.segment) else {
                    rejected["sell.board",default:0] += 1
                    return
                }
            } else {
                let offered = kind == "buy" ? pre.shop.contains { $0.id == id && $0.card == key } : pre.spells[id] == key
                guard offered, power.confirmsPurchase(id,segment:pre.segment) else {
                    rejected[kind+".unconfirmed",default:0] += 1
                    return
                }
            }
        }
        if kind == "buy", let target = step.target, pre.shop.count > 1,
           let slot = pre.shop.firstIndex(where:{ $0.id == target.0 }) {
            purchases.append(RecruitSample(game:step.group,turn:pre.turn,shop:pre.shop,board:pre.board,picked:slot))
        }
        if recoveredEnd { recovered[kind,default:0] += 1 }
        rows.append(ActionRow(group:step.group,turn:pre.turn,tier:pre.tier,hand:pre.hand,gold:pre.gold,
                              shop:pre.shop.map(\.card),board:pre.board.map(\.card),
                              strength:pre.shop.map(\.strength),stars:pre.shop.map(\.tier),
                              spells:pre.spells.count,allowed:step.allowed,label:kind))
    }
}

private func field(_ part: Substring, _ key: String) -> String? {
    guard let start = part.range(of:key) else { return nil }
    return String(part[start.upperBound...].prefix { !$0.isWhitespace && $0 != "]" })
}

struct ActionButton: Equatable {
    let id, owner: Int
    let card, kind: String

    init?(_ source: Substring) {
        guard let card = field(source," cardId="), let owner = field(source," player=").flatMap(Int.init),
              let id = field(source," id=").flatMap(Int.init) else { return nil }
        self.id = id
        self.owner = owner
        self.card = card
        switch card {
        case "TB_BaconShop_DragBuy": kind = "buy"
        case "TB_BaconShop_DragBuy_Spell": kind = "spell"
        case "TB_BaconShop_DragSell": kind = "sell"
        case "TB_BaconShop_8p_Reroll_Button": kind = "refresh"
        default:
            guard card.hasPrefix("TB_BaconShopTechUp"), card.hasSuffix("_Button") else { return nil }
            kind = "upgrade"
        }
    }
}

struct ActionStep {
    let group: Int
    let source: ActionButton
    let before: AIShopState
    let allowed: [String]
    let target: (Int,String)?
}

// Never infer availability from the chosen button. Snapshot the server's last
// option list and discard the step if that list does not confirm the choice.
struct ActionParser {
    var audit = ActionAudit()
    private var options = [Int:ActionButton]()
    private var segment = ""
    private var step: ActionStep?
    private var counted = false
    private var seen = Set<String>()

    mutating func finish() {
        if let step { audit.rejected[step.source.kind+".truncated",default:0] += 1 }
        step = nil
    }

    mutating func read(_ line:String, _ power:BGPower, _ mapping:[String:Int]) {
        if line.contains("GameState.DebugPrintOptions() -   option ") {
            if line.contains(" error=NONE "), let button = ActionButton(line[...]) {
                options[button.id] = button
            }
            return
        }
        if line.contains(" tag=NUM_OPTIONS_PLAYED_THIS_TURN ") {
            if line.contains("GameState.DebugPrintPower() -     TAG_CHANGE ") { counted = true }
            return
        }
        let nextOptions = line.contains("GameState.DebugPrintOptions() - id=")
        let end = line.contains("GameState.DebugPrintPower() - BLOCK_END")
        if let step {
            if power.trainingSegment != step.before.segment {
                audit.rejected[step.source.kind+".truncated",default:0] += 1
            } else if end || (nextOptions && counted) {
                audit.confirm(step,power,recoveredEnd:!end)
            } else { audit.rejected[step.source.kind+".boundary",default:0] += 1 }
        }
        step = nil
        counted = false
        if nextOptions {
            options.removeAll(keepingCapacity:true)
            segment = power.trainingSegment
            return
        }
        guard line.contains("GameState.DebugPrintPower() - BLOCK_START BlockType=PLAY "),
              let split = line.range(of:" Target="),
              let source = ActionButton(line[..<split.lowerBound]),
              let pre = power.trainingShop, let group = mapping[pre.segment],
              source.owner == pre.me else { return }
        audit.attempts[source.kind,default:0] += 1
        guard segment == pre.segment, options[source.id] == source else {
            audit.rejected[source.kind+".options",default:0] += 1
            return
        }
        let allowed = Set(options.values.filter { $0.owner == pre.me }.map(\.kind)).sorted()
        let info = line[split.upperBound...]
        var target: (Int,String)?
        if let id = field(info," id=").flatMap(Int.init), let card = field(info," cardId="), !card.isEmpty {
            target = (id,card)
        }
        let key = "\(group)-\(pre.turn)-\(line.prefix(18))-\(source.id)-\(target?.0 ?? 0)"
        guard seen.insert(key).inserted else {
            audit.rejected[source.kind+".duplicate",default:0] += 1
            return
        }
        step = ActionStep(group:group,source:source,before:pre,allowed:allowed,target:target)
    }
}
