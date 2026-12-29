import Foundation

// Same confirmation criteria as the offline trainer. Keep one snapshot only.
// The selected button and target never enter the feature vector.
struct AIShadowEvents {
    var confirmed: ShadowStep?

    mutating func confirm(_ step: ShadowStep, _ power: BGPower) {
        let pre = step.before, kind = step.source.kind
        guard let post = power.trainingShop, pre.segment == post.segment, pre.me == post.me,
              pre.turn == post.turn, pre.board.count <= 7, pre.shop.count <= 12,
              (1...7).contains(pre.tier), (0...10).contains(pre.hand) else {
            return
        }
        switch kind {
        case "refresh":
            let old = Set(pre.shop.map(\.id)), new = Set(post.shop.map(\.id))
            guard !new.subtracting(old).isEmpty, old.isEmpty || !old.subtracting(new).isEmpty else {
                return
            }
        case "upgrade":
            guard post.tier == pre.tier+1,
                  step.source.card == String(format:"TB_BaconShopTechUp%02d_Button",post.tier) else {
                return
            }
        default:
            guard let target = step.target else { return }
            let (id,key) = target
            if kind == "sell" {
                guard pre.board.contains(where:{ $0.id == id && $0.card == key }),
                      !post.board.contains(where:{ $0.id == id }),
                      !power.confirmsPurchase(id,segment:pre.segment) else {
                    return
                }
            } else {
                let offered = kind == "buy" ? pre.shop.contains { $0.id == id && $0.card == key } : pre.spells[id] == key
                guard offered, power.confirmsPurchase(id,segment:pre.segment) else {
                    return
                }
            }
        }
        confirmed = step
    }
}

private func field(_ part: Substring, _ key: String) -> String? {
    guard let start = part.range(of:key) else { return nil }
    return String(part[start.upperBound...].prefix { !$0.isWhitespace && $0 != "]" })
}

struct ShadowButton: Equatable {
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

struct ShadowStep {
    let serial: Int
    let source: ShadowButton
    let before: AIShopState
    let allowed: [String]
    let target: (Int,String)?
}

// Never infer availability from the chosen button. Snapshot the server's last
// option list and discard the step if that list does not confirm the choice.
struct AIShadowParser {
    var audit = AIShadowEvents()
    private var options = [Int:ShadowButton]()
    private var segment = ""
    private var step: ShadowStep?
    private var serial = 0
    private var counted = false
    private var seen = Set<String>()

    mutating func read(_ line:String, _ power:BGPower) {
        audit.confirmed = nil
        if line.contains("GameState.DebugPrintOptions() -   option ") {
            if line.contains(" error=NONE "), let button = ShadowButton(line[...]) {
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
        if let step, power.trainingSegment == step.before.segment, end || (nextOptions && counted) {
            audit.confirm(step,power)
        }
        step = nil
        counted = false
        if nextOptions {
            options.removeAll(keepingCapacity:true)
            segment = power.trainingSegment
            return
        }
        guard line.contains("GameState.DebugPrintPower() - BLOCK_START BlockType=PLAY ") else { return }
        serial += 1
        guard let split = line.range(of:" Target="),
              let source = ShadowButton(line[..<split.lowerBound]),
              let pre = power.trainingShop,
              source.owner == pre.me else { return }
        guard segment == pre.segment, options[source.id] == source else {
            return
        }
        let allowed = Set(options.values.filter { $0.owner == pre.me }.map(\.kind)).sorted()
        let info = line[split.upperBound...]
        var target: (Int,String)?
        if let id = field(info," id=").flatMap(Int.init), let card = field(info," cardId="), !card.isEmpty {
            target = (id,card)
        }
        let key = "\(pre.turn)-\(line.prefix(18))-\(source.id)-\(target?.0 ?? 0)"
        guard seen.count < 2048, seen.insert(key).inserted else {
            return
        }
        step = ShadowStep(serial:serial,source:source,before:pre,allowed:allowed,target:target)
    }
}
