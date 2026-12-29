import Foundation
@testable import FirestoneUIPrototype

// A trace belongs to a single local export. Tokens are reassigned on each
// connection. No timestamps, raw log lines, player names or entity IDs escape.
struct PhaseTrace: Encodable {
    let build, mode: String
    let events: [PhaseEvent]
}

struct PhaseCard: Encodable {
    let token: Int
    let card: String
}

struct PhaseState: Encodable {
    let gold: Int?
    let tier: Int
    let hand, board, shop, spells: [PhaseCard]
    let frozen: [Int]
}

struct PhasePrice: Encodable {
    let kind: String
    let cost: Int?
    let targets: [Int]
}

struct PhaseContext: Encodable {
    let hero, power: String?
    let health, armor: Int?
    let prices: [PhasePrice]
}

struct PhaseEvent: Encodable {
    let group, segment, turn: Int
    let kind: String
    let before: PhaseState
    let source, target: PhaseCard?
    let offered: [String]
    let candidates: [PhaseCard]
    let optionOK: Bool
    var context: PhaseContext?
    var after: PhaseState?
    var row: Int?
    var boundary = "truncated"
}

private struct Offer {
    let card: String
    let market: ActionButton?
    var targets = [Int:String]()
}

struct PhaseRecorder {
    private(set) var events = [PhaseEvent]()
    private var tokens = [Int:Int]()
    private var segment = "", sequence = 0
    private var offers = [Int:Offer]()
    private var activeButton: Int?
    private var pending: Int?
    private var choice: Int?, choiceTurn = 0
    private var choices = [Int:String]()
    private var chosen = false

    mutating func clear() {
        tokens.removeAll()
        offers.removeAll()
        activeButton = nil
        pending = nil
        choice = nil
        choices.removeAll()
        chosen = false
        segment = ""
    }

    private mutating func token(_ id: Int) -> Int {
        if let n = tokens[id] { return n }
        let n = tokens.count+1
        tokens[id] = n
        return n
    }

    private mutating func card(_ id: Int, _ key: String) -> PhaseCard {
        PhaseCard(token:token(id),card:key)
    }

    private mutating func snapshot(_ state: AIShopState) -> PhaseState {
        let board = state.board.map { card($0.id,$0.card) }
        let shop = state.shop.map { card($0.id,$0.card) }
        let hand = state.handCards.sorted { $0.key < $1.key }.map { card($0.key,$0.value) }
        let spells = state.spells.sorted { $0.key < $1.key }.map { card($0.key,$0.value) }
        let visible = Set((shop+spells).map(\.token))
        let frozen = state.frozen.compactMap { tokens[$0] }.filter(visible.contains).sorted()
        return PhaseState(gold:state.gold,tier:state.tier,hand:hand,board:board,shop:shop,
                          spells:spells,frozen:frozen)
    }

    private func entity(_ line: Substring) -> (Int,String)? {
        guard let id = field(line," id=").flatMap(Int.init), let key = field(line," cardId="),
              !key.isEmpty else { return nil }
        return (id,key)
    }

    // Each tavern slot may have a different DragBuy button. Pool legal
    // targets by card type, while checking the chosen button separately.
    private func targets(_ button: String) -> [Int:String] {
        var result = [Int:String]()
        for offer in offers.values where offer.card == button {
            result.merge(offer.targets, uniquingKeysWith: { first, _ in first })
        }
        return result
    }

    // Include all enabled market buttons, even when a different action was
    // taken. Never use the selected source to decide which prices are visible.
    private func context(_ power: BGPower, _ me: Int) -> PhaseContext {
        let hero = power.trainingHero
        let prices = offers.keys.sorted().compactMap { id -> PhasePrice? in
            guard let offer = offers[id], let button = offer.market, button.owner == me,
                  button.kind != "sell" else { return nil }
            let cost = power.trainingButtonCost(id,card:button.card)
            return PhasePrice(kind:button.kind,cost:cost,targets:offer.targets.keys.compactMap { tokens[$0] }.sorted())
        }
        return PhaseContext(hero:hero.hero,power:hero.power,health:hero.health,armor:hero.armor,prices:prices)
    }

    func allOffered(_ button: String, _ units: [BGUnit]) -> Bool {
        let legal = targets(button)
        return units.allSatisfy { legal[$0.id] == $0.card }
    }

    func permits(_ source: Int, _ target: (Int,String)?) -> Bool {
        guard let target else { return false }
        return offers[source]?.targets[target.0] == target.1
    }

    mutating func consume(_ line: String, _ power: BGPower, _ mapping: [String:Int], row: Int?) {
        let id = power.trainingSegment
        if id != segment {
            clear()
            segment = id
            sequence += 1
        }
        guard let group = mapping[id] else { return }
        let raw = line[...]
        let newOptions = line.contains("GameState.DebugPrintOptions() - id=")
        let end = line.contains("GameState.DebugPrintPower() - BLOCK_END")
        let root = line.contains("GameState.DebugPrintPower() - BLOCK_START ")
        let move = line.contains(" - BLOCK_START BlockType=MOVE_MINION ")
        let play = line.contains(" - BLOCK_START BlockType=PLAY ")
        if let i = pending, newOptions || end || root {
            pending = nil
            if let state = power.trainingShop, events[i].turn == state.turn {
                let post = snapshot(state)
                events[i].after = post
                events[i].row = row
                events[i].boundary = end ? "end" : (newOptions ? "options" : "interrupted")
            }
        }
        if newOptions {
            activeButton = nil
            offers.removeAll()
        } else if line.contains("GameState.DebugPrintOptions() -   option ") {
            activeButton = nil
            if line.contains(" error=NONE "), let (key, name) = entity(raw) {
                activeButton = key
                offers[key] = Offer(card:name, market:ActionButton(raw))
            }
        } else if line.contains("GameState.DebugPrintOptions() -     target ") {
            if let source = activeButton, line.contains(" error=NONE "), let (key,name) = entity(raw) {
                offers[source]?.targets[key] = name
            }
        } else if line.contains("GameState.DebugPrintEntityChoices() - id=") {
            choices.removeAll()
            chosen = false
            choice = line.contains("ChoiceType=GENERAL") ? field(raw," - id=").flatMap(Int.init) : nil
            choiceTurn = power.trainingShop?.turn ?? 0
        } else if line.contains("GameState.DebugPrintEntityChoices() -   Entities[") {
            if choice != nil, let (k,name) = entity(raw) { choices[k] = name }
        } else if line.contains("GameState.DebugPrintEntitiesChosen() - id=") {
            chosen = choice != nil && choice == field(raw," - id=").flatMap(Int.init)
                && field(raw," EntitiesCount=") == "1"
        } else if line.contains("GameState.DebugPrintEntitiesChosen() -   Entities[") {
            guard chosen, let pre = power.trainingShop, pre.turn == choiceTurn else { return }
            chosen = false
            let picked = entity(raw)
            let before = snapshot(pre)
            let menu = choices.sorted { $0.key < $1.key }.map { card($0.key,$0.value) }
            let valid = picked.map { choices[$0.0] == $0.1 } ?? false
            let target = picked.map { card($0.0,$0.1) }
            events.append(PhaseEvent(group:group,segment:sequence,turn:pre.turn,kind:"choice",
                                    before:before,source:nil,target:target,offered:["choice"],
                                    candidates:menu,optionOK:valid,boundary:"choice"))
            choice = nil
        } else if play || move {
            guard let pre = power.trainingShop, let split = line.range(of:" Target=") else { return }
            let first = line[..<split.lowerBound]
            guard field(first," player=").flatMap(Int.init) == pre.me else { return }
            let before = snapshot(pre)
            let visible = context(power,pre.me)
            let source = entity(first)
            let object = entity(line[split.upperBound...])
            let option = source.flatMap { offers[$0.0] }
            let button = ActionButton(first)
            let kind: String
            if move { kind = "move" }
            else if let button { kind = button.kind }
            else if source?.1.contains("LockAll_Button") == true { kind = "freeze" }
            else if let source, pre.handCards[source.0] != nil { kind = "play" }
            else if let source, pre.board.contains(where:{ $0.id == source.0 }) { kind = "activate" }
            else if let source, source.1.contains("_HERO_") { kind = "power" }
            else { kind = "other" }
            let choices = button.map { targets($0.card) } ?? option?.targets ?? [:]
            let menu = choices.sorted { $0.key < $1.key }.map { card($0.key,$0.value) }
            let valid = source.map { option?.card == $0.1 } ?? false
            let from = source.map { card($0.0,$0.1) }
            let to = object.map { card($0.0,$0.1) }
            pending = events.count
            events.append(PhaseEvent(group:group,segment:sequence,turn:pre.turn,kind:kind,
                                    before:before,source:from,target:to,offered:offers.values.map(\.card).sorted(),
                                    candidates:menu,optionOK:valid,context:visible))
        }
    }
}
