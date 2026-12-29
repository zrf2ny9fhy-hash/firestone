import SwiftUI
import CryptoKit

// Loaded explicitly in the lobby, on a utility thread. No network fallback.
struct AIShadowModel {
    struct Card: Decodable {
        let id: String
        let cost: Int?
        let races, mechanics: [String]?
        var cry: Bool { mechanics?.contains("BATTLECRY") == true }
    }
    let id = UUID()
    let policy: AIBudgetPolicy
    let cards: [String:Card]

    static func load() throws -> Self {
        let archive = try AIBudgetArchive.load()
        let folder = archive.folder
        let policy = try JSONDecoder().decode(AIBudgetPolicy.self,from:Data(contentsOf:folder.appendingPathComponent("budget-policy.json")))
        let url = folder.deletingLastPathComponent().appendingPathComponent("catalogs/258741.json")
        let raw = try Data(contentsOf:url)
        guard SHA256.hash(data:raw).map({ String(format:"%02x",$0) }).joined() == policy.catalog
        else { throw AIBudgetPolicy.Failure.invalid }
        let cards = try JSONDecoder().decode([Card].self,from:raw)
        return Self(policy:policy,cards:Dictionary(cards.map { ($0.id,$0) },uniquingKeysWith:{ a,_ in a }))
    }

    // Same 42 columns as budget.py. A real decision never uses projected-sale columns.
    func features(_ s:AIShopState, previous:AIShopState, history:[String]) -> [Double]? {
        guard (s.board+s.shop).allSatisfy({ cards[$0.card] != nil }) else { return nil }
        let gold = s.gold
        let board = s.board.map(\.card)
        let shop = s.shop.map(\.card)
        let last = history.last
        let recent = history.suffix(3)
        let prices = s.spells.values.compactMap { cards[$0]?.cost }.filter { $0 >= 0 }
        let price = prices.min()
        let entered = s.board.filter { u in !previous.board.contains { $0.id == u.id } }
        func flag(_ b:Bool) -> Double { b ? 1 : 0 }
        func overlap(_ a:String,_ b:String) -> Bool {
            let x = cards[a]?.races ?? [], y = cards[b]?.races ?? []
            return !x.isEmpty && !y.isEmpty && (x.contains("ALL") || y.contains("ALL") || x.contains(where:y.contains))
        }
        let same = shop.map { c in board.filter { $0 == c }.count }.max() ?? 0
        let common = shop.map { c in board.filter { overlap(c,$0) }.count }.max() ?? 0
        let peak = s.shop.map(\.strength).max() ?? 0
        let stars = s.shop.map(\.tier).max() ?? 0
        let g = gold ?? -1
        var x: [Double] = [Double(min(20,s.turn))/20,Double(s.tier)/7,Double(min(20,max(0,g)))/10,
            flag(gold == nil),Double(s.hand)/10,Double(board.count)/7,flag(board.count == 7),
            Double(shop.count)/7,Double(min(3,s.spells.count))/3,Double(min(60,peak))/20,Double(stars)/7,
            flag(same > 0),flag(same >= 2),Double(common)/7,flag(shop.contains { cards[$0]?.cry == true }),
            flag(gold != nil && g < 3),flag(s.hand == 10),flag(board.isEmpty)]
        x += policy.labels.map { flag(last == $0) }
        x += (0...3).map { flag(gold == $0) }
        x += [flag(g >= 4),flag(prices.count != s.spells.count),Double(min(6,price ?? 0))/6,
              flag(price != nil && (price ?? 0) <= g),flag(price != nil && price == gold),
              flag(g >= 4 && !shop.isEmpty),flag(price != nil && (price ?? 0) < g)]
        x += ["buy","sell","refresh"].map { k in Double(recent.filter { $0 == k }.count)/3 }
        x += [flag(!entered.isEmpty),flag(entered.contains { cards[$0.card]?.cry == true }),
              0,flag(last == "sell" && gold == 1),flag(last == "sell" && gold == 3)]
        return x
    }
}

struct AIShadowSample {
    let sale, correct: Bool
    let elapsed: Double
}

// Owned by LiveFeed. Ignore existing sessions until a new game with an exact
// build and mode is observed. Score a pre-action snapshot only on confirmation.
struct AIShadowObserver {
    private var parser = AIShadowParser()
    private var previous: ShadowStep?
    private var history = [String]()
    private var started = false, compatible = false, solo = false

    mutating func read(_ line:String, _ bg:BGPower, _ model:AIShadowModel) -> AIShadowSample? {
        guard line.utf8.dropFirst(18).starts(with:" GameState.DebugPrint".utf8) else { return nil }
        if line.contains("GameState.DebugPrintPower() - CREATE_GAME") {
            self = Self()
            started = true
            return nil
        }
        guard started else { return nil }
        if let field = line.range(of:"GameState.DebugPrintGame() - BuildNumber=") {
            compatible = line[field.upperBound...].prefix(while:\.isNumber) == "258741"
        }
        if let field = line.range(of:"GameState.DebugPrintGame() - GameType=") {
            solo = line[field.upperBound...].prefix { !$0.isWhitespace } == "GT_BATTLEGROUNDS"
        }
        guard compatible && solo else { return nil }
        return observe(line,bg,model)
    }

    mutating func observe(_ line:String, _ bg:BGPower, _ model:AIShadowModel) -> AIShadowSample? {
        guard line.contains("GameState.DebugPrintPower() - BLOCK_") ||
              line.contains("GameState.DebugPrintOptions() - id=") ||
              line.contains("GameState.DebugPrintOptions() -   option ") ||
              line.contains(" tag=NUM_OPTIONS_PLAYED_THIS_TURN ") else { return nil }
        parser.read(line,bg)
        guard let step = parser.audit.confirmed else { return nil }
        defer {
            previous = step
            history = Array((history + [step.source.kind]).suffix(3))
        }
        guard let prior = previous, prior.serial+1 == step.serial,
              prior.before.segment == step.before.segment, prior.before.turn == step.before.turn,
              prior.before.me == step.before.me else { history.removeAll(); return nil }
        let sale = prior.source.kind == "sell"
        guard sale || (prior.source.kind == "refresh" && step.allowed.count > 1 && step.allowed.contains("refresh"))
        else { return nil }
        let start = DispatchTime.now().uptimeNanoseconds
        let mask = model.policy.labels.map { step.allowed.contains($0) }
        guard let x = model.features(step.before,previous:prior.before,history:history),
              let scores = try? model.policy.infer(x,mask:mask),
              let best = scores.indices.max(by:{ scores[$0] < scores[$1] }) else { return nil }
        let correct = sale ? model.policy.labels[best] == step.source.kind
            : (scores[3] > 0.5) == (step.source.kind == "refresh")
        return AIShadowSample(sale:sale,correct:correct,elapsed:Double(DispatchTime.now().uptimeNanoseconds-start)/1e6)
    }
}

@MainActor
final class AIShadowControl: ObservableObject {
    static let shared = AIShadowControl()
    @Published private(set) var model: AIShadowModel?
    @Published private(set) var loading = false
    @Published private(set) var message = ""
    private var sales = 0, saleHits = 0, rolls = 0, rollHits = 0
    private var peak = 0.0

    func toggle() {
        guard !loading else { return }
        if model != nil {
            model = nil
            message = "已停止。"+summary
            return
        }
        loading = true
        Task {
            defer { loading = false }
            do {
                let result = try await Task.detached(priority:.utility) {
                    try AITraining.checkScene()
                    let model = try AIShadowModel.load()
                    try AITraining.checkScene()
                    return model
                }.value
                sales = 0; saleHits = 0; rolls = 0; rollHits = 0; peak = 0
                model = result
                message = "等待下一局 37.2.258741 单人战棋，请保持浮窗服务开启。"
            } catch is AITraining.InMatch { message = "请在炉石大厅开启。" }
            catch { message = "本机模型、复盘或同版本卡表缺失，未开启。" }
        }
    }

    private var summary: String {
        "与实战一致　卖后 \(saleHits)/\(sales)　刷新 \(rollHits)/\(rolls)　单步编码和推理峰值 "+String(format:"%.2f ms",peak)
    }

    func record(_ sample: AIShadowSample, id:UUID) {
        guard model?.id == id else { return }
        if sample.sale { sales += 1; if sample.correct { saleHits += 1 } }
        else { rolls += 1; if sample.correct { rollHits += 1 } }
        peak = max(peak,sample.elapsed)
        message = summary
    }
}

struct AIShadowPanel: View {
    @ObservedObject private var control = AIShadowControl.shared
    var body: some View {
        HStack {
            VStack(alignment:.leading,spacing:5) {
                Text("浮窗后台验证 · 仅本次启动").foregroundStyle(FS.accent)
                Text("操作确认后，用操作前局面核对模型。只在内存汇总，不显示建议或操作游戏。")
                if !control.message.isEmpty { Text(control.message).foregroundStyle(FS.textDim) }
            }
            Spacer()
            Button(control.model == nil ? "开启验证" : "停止验证") { control.toggle() }
                .disabled(control.loading)
        }.padding(16).background(FS.surface,in:RoundedRectangle(cornerRadius:12))
    }
}
