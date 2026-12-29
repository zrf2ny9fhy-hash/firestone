import SwiftUI

struct BGCombatLab: View {
    let setup: BGSimulationSetup
    let store: BGStore
    @Environment(\.dismiss) private var dismiss
    @State private var report: BGCombatLearner.Report?
    @State private var note = ""
    @State private var job: Task<Void,Never>?

    private func train() {
        guard !PartnerAccess.inGame, store.live?.game.ended != false else {
            note = "请在对局结束后训练。"
            return
        }
        guard let excluded = try? CloudRestore.excluded() else {
            note = "无法核对恢复记录，暂时不训练。"
            return
        }
        let games = store.games
        note = ""
        job = Task(priority:.utility) {
            defer { job = nil }
            do {
                let result = try await BGCombatLearner.evaluate(games,excluded:excluded)
                try Task.checkCancellation()
                report = result
                if result == nil { note = "至少需要 5 局有完整模拟结果的单人战棋记录。" }
            } catch is CancellationError { }
            catch { note = "训练未完成，请检查本机战绩。" }
        }
    }

    private func metric(_ label: String, _ value: Double, _ color: Color) -> some View {
        VStack(spacing:3) {
            Text(label).foregroundStyle(BGInk.light)
            Text(String(format:"%.1f%%",value*100)).font(FSFont.ui(20,weight:.semibold))
                .monospacedDigit().foregroundStyle(color)
        }.frame(maxWidth:.infinity)
    }

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("战棋 AI 实验").font(FSFont.ui(20,weight:.semibold)).foregroundStyle(BGInk.gold)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("从本机单人战绩学习模拟器的胜、平、负概率。只在点击时训练，关闭窗口后释放模型。")
                .fixedSize(horizontal:false,vertical:true)
            if let report {
                Text("训练 \(report.trainGames) 局 · \(report.trainRounds) 回合　测试 \(report.testGames) 局 · \(report.testRounds) 回合")
                HStack {
                    metric("模型平均误差",report.error,BGInk.gold)
                    metric("历史均值误差",report.baseline,BGInk.light)
                }.padding(12).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
                Text("按对局先后留出验证和测试数据。误差指与模拟概率的平均绝对差，越低越好。")
                    .font(FSFont.ui(11)).foregroundStyle(BGInk.light).fixedSize(horizontal:false,vertical:true)
                Divider()
                let r = setup.round
                if setup.partners == nil && r.reserves == nil && CombatTrainingExport.valid(r.mine) && CombatTrainingExport.valid(r.theirs) {
                    let p = report.model.predict(.init(r.mine.map(CombatTrainingExport.Unit.init),
                                                       r.theirs.map(CombatTrainingExport.Unit.init),turn:r.id))
                    Text("模拟器当前阵容 · 第 \(r.id) 回合")
                    HStack {
                        metric("胜",p[0],Color.green)
                        metric("平",p[1],BGInk.light)
                        metric("负",p[2],Color.orange)
                    }
                } else {
                    Text("在模拟器两侧各放置 1 至 7 个随从，即可评估单人阵容。")
                }
            }
            Text("仅比较身材、数量、星级和部分关键词。模型无法识别站位变化和特殊卡牌联动，不参与实战浮窗。")
                .foregroundStyle(BGInk.light).fixedSize(horizontal:false,vertical:true)
            if !note.isEmpty { Text(note).foregroundStyle(BGInk.gold) }
            HStack {
                Spacer()
                Button(job == nil ? (report == nil ? "开始本机训练" : "重新训练") : "训练中…") { train() }
                    .disabled(job != nil).buttonStyle(.borderedProminent).tint(Color(hex:0x9A346A))
            }
        }.padding(24).frame(width:510).background(BGInk.base).foregroundStyle(FS.text)
            .font(FSFont.ui(13)).environment(\.colorScheme,.dark)
            .onDisappear { job?.cancel() }
    }
}
