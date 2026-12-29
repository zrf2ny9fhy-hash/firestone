import SwiftUI

// Shared local policy for explicit offline replays and optional shadow evaluation.
struct AIBudgetPolicy: Decodable {
    struct Layer: Decodable {
        let weight: [[Double]]
        let bias: [Double]

        func forward(_ x: [Double]) throws -> [Double] {
            guard bias.count == weight.count else { throw Failure.invalid }
            return try zip(weight,bias).map { w,b in
                guard w.count == x.count else { throw Failure.invalid }
                return zip(w,x).reduce(b) { $0 + $1.0 * $1.1 }
            }
        }
    }
    enum Failure: Error { case invalid, missing }
    static let schema = [
        "turn", "tier", "gold", "unknown_gold", "hand", "board",
        "full", "shop", "spells", "peak_strength", "peak_star", "same",
        "pair", "tribe", "battlecry", "low_gold", "hand_full", "empty_board",
        "last_buy", "last_spell", "last_sell", "last_refresh", "last_upgrade", "gold_0",
        "gold_1", "gold_2", "gold_3", "gold_4plus", "spell_unknown", "cheapest_spell",
        "spell_in_budget", "spell_exact", "minion_after_roll", "spell_after_roll", "recent_buys", "recent_sells",
        "recent_rolls", "new_unit", "new_cry", "projected", "after_sale_one", "after_sale_three"
    ]
    let version: Int
    let build, mode, catalog: String
    let labels, features: [String]
    let networks: [[Layer]]

    func infer(_ x: [Double], mask: [Bool]) throws -> [Double] {
        guard version == 1, mode == "GT_BATTLEGROUNDS", build == "37.2.258741",
              catalog == "7106ef0f0de5de78e10b0e8e0358efe6b1db780c90614ef933a2461aa47a7029",
              labels == ["buy","spell","sell","refresh","upgrade"], mask.count == 5,
              mask.contains(true), features == Self.schema, x.count == features.count,
              networks.count == 1 || networks.count == 3 else { throw Failure.invalid }
        var scores = [Double](repeating:0,count:5)
        for layers in networks {
            guard (1...2).contains(layers.count) else { throw Failure.invalid }
            var y = try layers[0].forward(x)
            if layers.count == 2 { y = try layers[1].forward(y.map { tanh($0) }) }
            guard y.count == 5, y.allSatisfy({ $0.isFinite }) else { throw Failure.invalid }
            for i in scores.indices { scores[i] += y[i]/Double(networks.count) }
        }
        let valid = scores.indices.filter { mask[$0] }
        guard let peak = valid.map({ scores[$0] }).max() else { throw Failure.invalid }
        let expScores = scores.indices.map { mask[$0] ? exp(scores[$0]-peak) : 0 }
        let total = expScores.reduce(0,+)
        return expScores.map { $0 / total }
    }
}

struct AIBudgetArchive {
    struct Step: Decodable {
        let index, turn, answer: Int
        let task: String
        let gold, sold, actualSold: Int?
        let board, shop: [String]
        let x, probabilities: [Double]
        let mask: [Bool]
    }
    struct Decision {
        let step: Step
        let scores: [Double]
        var key: String { step.task+"-"+String(step.index) }
        var guess: Int {
            if step.task == "roll" { return scores[3] > 0.5 ? 3 : -1 }
            return scores.indices.max(by:{ scores[$0] < scores[$1] }) ?? -1
        }
        var correct: Bool {
            step.task == "roll" ? (guess == 3) == (step.answer == 3) : guess == step.answer
        }
    }
    let folder: URL
    let build: String
    let items: [Decision]
    var annotations: [String:String]
    static let reasons = ["凑钱","腾位置","战吼用完","调整阵容","触发效果","其他"]

    static func load() throws -> Self {
        let root = ReferenceLibraryCache.directoryURL.appendingPathComponent("AITrainer")
        let folders = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
        guard let folder = folders.filter({ url in
            url.lastPathComponent.range(of:"^recruit-[0-9]{8}-[0-9]{6}$",options:.regularExpression) != nil
                && FileManager.default.fileExists(atPath:url.appendingPathComponent("budget-replay.json").path)
        }).max(by:{ $0.path < $1.path }) else { throw AIBudgetPolicy.Failure.missing }
        func read<T:Decodable>(_ type:T.Type, _ name:String) throws -> T {
            let file = folder.appendingPathComponent(name+".json")
            guard file.resolvingSymlinksInPath().path == file.path else { throw AIBudgetPolicy.Failure.invalid }
            return try JSONDecoder().decode(type,from:Data(contentsOf:file))
        }
        let policy = try read(AIBudgetPolicy.self,"budget-policy")
        let steps = try read([Step].self,"budget-replay")
        guard !steps.isEmpty else { throw AIBudgetPolicy.Failure.invalid }
        let items = try steps.map { step in
            let scores = try policy.infer(step.x,mask:step.mask)
            guard scores.indices.contains(step.answer), step.mask[step.answer],
                  ["plan","recheck","roll"].contains(step.task),
                  step.task != "plan" || (step.sold != nil && step.actualSold != nil),
                  [step.sold,step.actualSold].compactMap({ $0 }).allSatisfy({ step.board.indices.contains($0) }),
                  step.probabilities.count == scores.count,
                  zip(scores,step.probabilities).allSatisfy({ abs($0-$1) < 1e-8 })
            else { throw AIBudgetPolicy.Failure.invalid }
            return Decision(step:step,scores:scores)
        }
        let path = folder.appendingPathComponent("sale-intents.json")
        let notes = FileManager.default.fileExists(atPath:path.path)
            ? try read([String:String].self,"sale-intents") : [:]
        return Self(folder:folder,build:policy.build,items:items,annotations:notes)
    }

    mutating func annotate(_ d: Decision, reason: String) throws {
        guard d.step.task == "plan", Self.reasons.contains(reason) || reason.isEmpty
        else { throw AIBudgetPolicy.Failure.invalid }
        var next = annotations
        next[d.key] = reason.isEmpty ? nil : reason
        try JSONEncoder().encode(next).write(to:folder.appendingPathComponent("sale-intents.json"),options:.atomic)
        annotations = next
    }
}

struct AIBudgetReview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var archive: AIBudgetArchive?
    @State private var status = "正在核对本机模型与回放…"
    @State private var task = "plan"
    @State private var mistakes = false
    @State private var page = 0
    private let names = ["买随从","买法术","出售","刷新","升本"]

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("连续运营复盘").font(FSFont.ui(22,weight:.bold))
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let a = archive {
                let all = a.items.filter { $0.step.task == task }
                let rows = all.filter { !mistakes || !$0.correct }
                Text("单人战棋 · "+a.build+" · 本机推理  ｜  与实战一致 \(all.filter(\.correct).count) / \(all.count)")
                    .foregroundStyle(FS.textDim)
                HStack {
                    Picker("",selection:$task) {
                        Text("卖前计划").tag("plan")
                        Text("卖后复核").tag("recheck")
                        Text("刷新判断").tag("roll")
                    }.pickerStyle(.segmented).labelsHidden()
                    Toggle("只看分歧",isOn:$mistakes)
                }
                if rows.indices.contains(page) {
                    let d = rows[page]
                    let s = d.step
                    let guess = d.guess < 0 ? "暂停刷新" : names[d.guess]
                    ScrollView {
                        VStack(alignment:.leading,spacing:14) {
                            Text("第 \(s.turn) 回合　估算金币 "+(s.gold.map(String.init) ?? "未知"))
                            Text("模型　"+guess+"　　 实战　"+names[s.answer])
                                .font(FSFont.ui(19,weight:.bold)).foregroundStyle(FS.accent)
                            if let n = s.sold, let real = s.actualSold {
                                Text("实战卖掉 \(real+1) 号 "+s.board[real])
                                Text("模型假设卖掉 \(n+1) 号 "+s.board[n]+"，收入 1 金")
                            }
                            Text("阵容　"+s.board.joined(separator:" · "))
                            Text("商店　"+s.shop.joined(separator:" · "))
                            if task == "plan" {
                                Divider()
                                Text("你当时为什么卖牌？标注仅保存在本机，留出局不参与重训。")
                                Picker("实战意图",selection:Binding(get:{ a.annotations[d.key] ?? "" },set:{ reason in
                                    do { try archive?.annotate(d,reason:reason); status = "" }
                                    catch { status = "标注保存失败" }
                                })) {
                                    Text("未标注").tag("")
                                    ForEach(AIBudgetArchive.reasons,id:\.self) { Text($0).tag($0) }
                                }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(18)
                    }.background(FS.surface,in:RoundedRectangle(cornerRadius:12))
                    HStack {
                        Button("上一条") { page -= 1 }.disabled(page == 0)
                        Text("\(page+1) / \(rows.count)").monospacedDigit()
                        Button("下一条") { page += 1 }.disabled(page+1 >= rows.count)
                        Spacer()
                        Button("查看完整对照") { NSWorkspace.shared.open(a.folder.appendingPathComponent("budget.html")) }
                    }
                } else { Text("没有符合条件的记录") }
            }
            if !status.isEmpty { Text(status).foregroundStyle(FS.text) }
            Spacer(minLength:0)
        }.padding(24).frame(width:720,height:540).background(FS.background)
        .foregroundStyle(FS.textBright)
        .onChange(of:task) { _ in page = 0 }
        .onChange(of:mistakes) { _ in page = 0 }
        .task {
            do {
                archive = try await Task.detached(priority:.utility) {
                    try AITraining.checkScene()
                    return try AIBudgetArchive.load()
                }.value
                status = ""
            } catch is AITraining.InMatch { status = "请回到炉石大厅后再打开复盘。" }
            catch { status = "本机暂无兼容的预算模型和回放。此实验需要独立训练器生成的数据，基础演练可直接使用。" }
        }
    }
}
