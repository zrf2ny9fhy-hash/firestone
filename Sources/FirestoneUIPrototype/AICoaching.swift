import Foundation

// Keep coaching separate from demonstration/test data. Neither audio, raw text
// nor any identifiers from the game log are needed to replay a preference.
struct AILesson: Codable {
    let mode: String
    let cards: [String]
    let features: [[Double]]
    let proposed, selected: Int
    let input: String
    let build: String?
    let version: Int
    let arenaScope: String?
    init(_ practice: AIPractice, selected: Int, input: String) {
        mode = practice.policy.mode.rawValue
        cards = practice.options.map(\.card)
        features = practice.options.map(\.features)
        proposed = practice.order[0]
        self.selected = selected
        self.input = input
        build = practice.policy.build
        version = practice.policy.mode == .arena ? ArenaAI.schema : 1
        arenaScope = practice.policy.arenaScope
    }

    func save(root: URL) throws {
        if mode == AIMode.arena.rawValue && (arenaScope == nil || build == nil) { throw CocoaError(.fileWriteUnknown) }
        let folder = root.appendingPathComponent("AITrainer/coaching-v1")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let stamp = String(Int64(Date().timeIntervalSince1970 * 1_000_000))
        let file = folder.appendingPathComponent(stamp+"-"+UUID().uuidString+".json")
        guard FileManager.default.createFile(atPath:file.path,contents:try JSONEncoder().encode(self),
                                            attributes:[.posixPermissions:0o600]) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func apply(to report: inout AIReport, root: URL) throws {
        let folder = root.appendingPathComponent("AITrainer/coaching-v1")
        guard FileManager.default.fileExists(atPath:folder.path) else { return }
        let files = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
        for url in files.sorted(by:{ $0.path < $1.path }) where url.pathExtension == "json" {
            try Task.checkCancellation()
            let r = try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
            let arena = report.policy.mode == .arena
            guard r.mode == report.policy.mode.rawValue, r.version == (arena ? ArenaAI.schema : 1),
                  r.build == report.policy.build, r.arenaScope == report.policy.arenaScope,
                  !arena || (r.arenaScope != nil && r.build != nil && r.features.count == 3 &&
                      Set(r.cards).count == 3 && r.features.allSatisfy { $0.count == ArenaAI.features.count &&
                          $0.allSatisfy { $0.isFinite && abs($0) <= 10 } }),
                  r.features.indices.contains(r.selected), r.features.count == r.cards.count else { continue }
            report.policy.learn(r.features,label:r.selected,rate:0.12,coached:r.cards)
            report.lessons += 1
        }
    }
}

struct AIPractice {
    var policy: AIPolicy
    var options: [AICandidate]
    var board: [BGUnit]
    var gold = 6
    let turn: Int
    var history = [String]()
    var order: [Int] { policy.rank(options) }
    var done: Bool { options.isEmpty || gold < 3 }
    var strongest: Int? {
        guard policy.mode == .bg else { return nil }
        return options.indices.max { (options[$0].unit?.strength ?? 0) < (options[$1].unit?.strength ?? 0) }
    }
    init(_ policy: AIPolicy, example: AIExample) {
        self.policy = policy
        options = example.options
        board = example.recruit?.board ?? []
        turn = example.recruit?.turn ?? 0
    }

    // Numbers always refer to the displayed order. Only a complete, unambiguous
    // request can create a preview. Confirmation is a separate UI action.
    func interpret(_ text: String) -> Int? {
        let phrase = text.filter { !$0.isWhitespace && !"。，！.!,".contains($0) }
        guard !phrase.isEmpty, !done else { return nil }
        if ["你来选","听你的","按推荐","按你的建议"].contains(phrase) { return order.first }
        if ["选身材最大的","攻防最高","买身材最大的"].contains(phrase) { return strongest }
        if policy.mode == .bg {
            // Filter by the requested property, then break ties in AI rank order.
            switch phrase {
            case "优先圣盾","优先买圣盾","选有圣盾的": return order.first { options[$0].unit?.shield == true }
            case "优先凑对子","优先买同名随从": return order.first { i in board.contains { $0.card == options[i].card } }
            case "攻击最高","买攻击最高的": return order.max { (options[$0].unit?.attack ?? 0) < (options[$1].unit?.attack ?? 0) }
            case "优先高星","选星级最高的": return order.max { (options[$0].unit?.tier ?? 0) < (options[$1].unit?.tier ?? 0) }
            default: break
            }
        }
        if policy.mode == .arena && ["选费用最低的","优先低费"].contains(phrase) {
            return order.min { options[$0].features[1] < options[$1].features[1] }
        }
        let numbers = ["一","二","三","四","五","六","七","八","九","十","十一","十二"]
        var matches = Set<Int>()
        for (offset,i) in order.enumerated() {
            let number = String(offset+1)
            let ordinals = [number,numbers[offset]]
            var aliases = [options[i].name,number]
            for n in ordinals { aliases += ["第"+n,"第"+n+"个","第"+n+"张",n+"号","方案"+n] }
            let verbs = policy.mode == .bg ? ["","选","买","选择","购买","我选","我想买"] : ["","选","选择","我选"]
            for verb in verbs where aliases.contains(where:{ verb+$0 == phrase }) { matches.insert(i) }
        }
        return matches.count == 1 ? matches.first : nil
    }

    mutating func perform(_ index: Int, taught: Bool) {
        guard !done, options.indices.contains(index) else { return }
        let picked = options[index]
        if taught { policy.learn(options.map(\.features),label:index,rate:0.12,coached:options.map(\.card)) }
        switch policy.mode {
        case .bg:
            guard let u = picked.unit else { return }
            gold -= 3
            options.remove(at:index)
            if board.count < 7 {
                board.append(u)
                history.append("买入 \(picked.name) → 放在第 \(board.count) 位，余 \(gold) 金")
            } else {
                history.append("买入 \(picked.name) → 场满，留在手牌，余 \(gold) 金")
            }
            options = options.compactMap { $0.unit.map { AIReport.option($0,board:board,turn:turn) } }
        case .constructed:
            history.append(picked.name+" "+picked.detail)
            options.removeAll()
        case .arena:
            history.append("选择 "+picked.name)
            options.removeAll()
        }
    }
}
