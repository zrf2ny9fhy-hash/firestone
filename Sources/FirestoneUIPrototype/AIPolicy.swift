import Foundation

enum AIMode: String, CaseIterable, Identifiable {
    case constructed = "ai-constructed", arena = "ai-arena", bg = "ai-bg"
    var id: String { rawValue }
    var title: String {
        switch self { case .constructed: "构筑"; case .arena: "竞技场"; case .bg: "酒馆战棋" }
    }
    var action: String {
        switch self { case .constructed: "起手留换"; case .arena: "选牌"; case .bg: "招募随从" }
    }
    var factors: [String] {
        self == .bg ? ["攻击","生命","星级","圣盾","嘲讽","复生","风怒","同名随从","前期身材"] :
            ["保留倾向","费用","低费","随从","法术","武器","高稀有度"]
    }
}

struct AICandidate {
    let card, name, detail: String
    let features: [Double]
    var unit: BGUnit?
}

struct AIExample {
    let group: Int
    let context: String
    let options: [AICandidate]
    let label: Int
    var recruit: RecruitSample?
}

// The target is never passed to inference. A shared linear score and per-set
// softmax handle variable numbers of candidates without padding or slot priors.
struct AIPolicy {
    let mode: AIMode
    var build: String?
    private(set) var weights: [Double]
    init(_ mode: AIMode) {
        self.mode = mode
        weights = Array(repeating:0,count:mode.factors.count)
    }

    func scores(_ x: [[Double]]) -> [Double] {
        x.map { zip($0,weights).reduce(0) { $0 + $1.0 * $1.1 } }
    }

    func rank(_ options: [AICandidate]) -> [Int] {
        let values = scores(options.map(\.features))
        return values.indices.sorted { values[$0] == values[$1] ? $0 < $1 : values[$0] > values[$1] }
    }

    func explain(_ options: [AICandidate], index: Int) -> String {
        guard options.count > 1 else { return "仅剩一个候选" }
        let contributions = weights.indices.map { j -> Double in
            let mean = options.reduce(0.0) { $0 + $1.features[j] } / Double(options.count)
            return weights[j] * (options[index].features[j] - mean)
        }
        guard let j = contributions.indices.max(by:{ abs(contributions[$0]) < abs(contributions[$1]) }),
              abs(contributions[j]) > 0.0001 else { return "特征相近，按原序" }
        let chosen = options[index]
        let sign = contributions[j] > 0 ? "加分" : "减分"
        if mode == .constructed { return mode.factors[j] + "影响留换" }
        if (mode == .bg && (3...7).contains(j)) || (mode == .arena && j >= 2) {
            return (chosen.features[j] > 0 ? "有" : "无") + mode.factors[j] + " · " + sign
        }
        let mean = options.reduce(0.0) { $0 + $1.features[j] } / Double(options.count)
        return mode.factors[j] + (chosen.features[j] > mean ? "偏高" : "偏低") + " · " + sign
    }

    mutating func learn(_ x: [[Double]], label: Int, rate: Double) {
        guard x.count >= 2, x.count <= 12, x.indices.contains(label),
              x.allSatisfy({ $0.count == weights.count && $0.allSatisfy { $0.isFinite && abs($0) < 100 } }) else { return }
        let logits = scores(x)
        let peak = logits.max() ?? 0
        let p = logits.map { exp($0-peak) }
        let z = p.reduce(0,+)
        for j in weights.indices {
            var expected = 0.0
            for i in x.indices { expected += x[i][j] * p[i] / z }
            weights[j] += rate * (x[label][j] - expected - 0.01 * weights[j])
        }
    }
}

struct AIReport {
    var policy: AIPolicy
    let trained, groups, attempts, correct, top3, baseline: Int
    let random: Double
    let test: [AIExample]
    var lessons = 0

    static func train(_ mode: AIMode, rows: [AIExample], attempts: Int) throws -> Self? {
        let groups = Set(rows.map(\.group)).sorted()
        guard groups.count >= 2 else { return nil }
        let heldOut = Set(groups.suffix(max(1,groups.count / 5)))
        let train = rows.filter { !heldOut.contains($0.group) }
        let test = rows.filter { heldOut.contains($0.group) }
        var policy = AIPolicy(mode)
        for epoch in 0..<24 {
            try Task.checkCancellation()
            for item in train {
                policy.learn(item.options.map(\.features),label:item.label,rate:0.09 / sqrt(Double(epoch+1)))
            }
        }
        var correct = 0, top3 = 0, baseline = 0, random = 0.0
        for row in test {
            let order = policy.rank(row.options)
            if order.first == row.label { correct += 1 }
            if order.prefix(3).contains(row.label) { top3 += 1 }
            random += 1 / Double(order.count)
            let rule: Int?
            switch mode {
            case .bg: rule = row.options.indices.max { (row.options[$0].unit?.strength ?? 0) < (row.options[$1].unit?.strength ?? 0) }
            case .arena: rule = row.options.indices.min { row.options[$0].features[1] < row.options[$1].features[1] }
            case .constructed: rule = row.options[0].features[2] > 0 ? 0 : 1
            }
            if rule == row.label { baseline += 1 }
        }
        return Self(policy:policy,trained:train.count,groups:groups.count,attempts:attempts,correct:correct,
                    top3:top3,baseline:baseline,random:random,test:test)
    }
}

extension AIReport {
    static let logs = URL(fileURLWithPath:"/Applications/Hearthstone/Logs")
    static func load(_ mode: AIMode, root: URL, check: () throws -> Void) throws -> Self? {
        try check()
        let decoder = JSONDecoder()
        let file = root.appendingPathComponent("restored-ids.json")
        let excluded = FileManager.default.fileExists(atPath:file.path)
            ? try decoder.decode(Set<String>.self,from:Data(contentsOf:file)) : []
        var build: String?
        let cards = ZhCardIndex.shared.cards
        var rows = [AIExample](), attempts = 0
        func candidate(_ id: String) -> AICandidate? {
            guard let c = cards[id], let cost = c.cost, (0...100).contains(cost) else { return nil }
            let f: [Double] = [1,Double(min(cost,12))/5,cost <= 3 ? 1:0,c.type == "MINION" ? 1:0,
                               c.type == "SPELL" ? 1:0,c.type == "WEAPON" ? 1:0,["LEGENDARY","EPIC"].contains(c.rarity ?? "") ? 1:0]
            return AICandidate(card:id,name:c.name,detail:"\(cost) 费",features:f)
        }
        switch mode {
        case .constructed:
            let games = try CloudLocal.rows(root,"tracker_stats","SELECT payload FROM constructed_games")
                .map { try decoder.decode(LocalGame.self,from:$0) }.sorted { $0.started < $1.started }
            for (n,g) in games.enumerated() where g.type == "GT_RANKED" && !excluded.contains(CloudRow.hash("constructed:"+g.id)) {
                try check()
                for (id,kept) in g.kept.sorted(by:{ $0.key < $1.key }) {
                    attempts += 1
                    guard let c = candidate(id), g.opening.values.filter({ $0 == id }).count == 1 else { continue }
                    let keep = AICandidate(card:id,name:"保留",detail:c.name,features:c.features)
                    let swap = AICandidate(card:id,name:"换掉",detail:c.name,features:c.features.map { _ in 0 })
                    rows.append(AIExample(group:n,context:"\(c.name) · \(c.detail)",options:[keep,swap],label:kept ? 0:1))
                }
            }
        case .arena:
            let runs = try CloudLocal.rows(root,"arena","SELECT snapshot FROM arena_book")
                .flatMap { try decoder.decode(DraftBook.self,from:$0).runs }.sorted { $0.created < $1.created }
            for (n,run) in runs.enumerated() where !excluded.contains(CloudRow.hash("arena:"+run.id)) {
                try check()
                for (i,p) in (run.picks ?? []).enumerated() {
                    attempts += 1
                    let list = p.offered.compactMap(candidate)
                    guard list.count == p.offered.count, (2...12).contains(list.count), Set(p.offered).count == list.count,
                          let selected = p.offered.firstIndex(of:p.selected) else { continue }
                    rows.append(AIExample(group:n,context:"第 \(i+1) 次选牌",options:list,label:selected))
                }
            }
        case .bg:
            let games = try CloudLocal.rows(root,"battlegrounds","SELECT snapshot FROM bg_games")
                .map { try decoder.decode(BGGame.self,from:$0) }
            let local = games.filter { $0.mode == "GT_BATTLEGROUNDS" && !excluded.contains(CloudRow.hash("bg:"+$0.id)) }
            let version = CommunityAnalytics.patch(local.max(by:{ $0.start < $1.start })?.clientBuild)
            guard version.range(of:"^[0-9]+[.][0-9]+([.][0-9]+)?[.][0-9]{5,9}$",options:.regularExpression) != nil,
                  let number = Int(version.split(separator:".").last ?? "") else { return nil }
            build = version
            let compatible = local.filter { CommunityAnalytics.patch($0.clientBuild) == version }
            let result = try RecruitSample.extract(compatible,excluded:excluded,logs:logs,requiredBuild:number,check:check)
            attempts = result.attempts
            for r in result.rows {
                let options = r.shop.map { option($0,board:r.board,turn:r.turn) }
                rows.append(AIExample(group:r.game,context:"第 \(r.turn) 回合 · \(r.board.count) 个随从在场",options:options,label:r.picked,recruit:r))
            }
        }
        try check()
        var report = try train(mode,rows:rows,attempts:attempts)
        report?.policy.build = build
        return report
    }

    static func option(_ u: BGUnit, board: [BGUnit], turn: Int) -> AICandidate {
        let a = log1p(Double(max(0,u.attack))) / 2, h = log1p(Double(max(0,u.health))) / 2
        let f: [Double] = [a,h,Double(u.tier)/3,u.shield ? 1:0,u.taunt ? 1:0,u.reborn ? 1:0,u.windfury ? 1:0,
                           board.contains(where:{ $0.card == u.card }) ? 1:0,turn <= 5 ? a+h:0]
        let flags = [(u.shield,"圣盾"),(u.taunt,"嘲讽"),(u.reborn,"复生"),(u.windfury,"风怒")]
            .filter { $0.0 }.map { $0.1 }.joined(separator:" ")
        return AICandidate(card:u.card,name:ZhCardIndex.shared.cards[u.card]?.name ?? u.card,
                           detail:"\(u.tier) 星   \(u.attack) / \(u.health)   \(flags)",features:f,unit:u)
    }
}
