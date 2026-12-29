import SwiftUI

enum AITraining {
    struct InMatch: Error {}

    // The separate lab build never starts an overlay. Consult the scene log
    // during an explicit training job only, including after entering a match.
    static func checkScene() throws {
        guard NSWorkspace.shared.runningApplications.contains(where:{ $0.executableURL?.lastPathComponent == "Hearthstone" }) else { return }
        guard let session = try FileManager.default.contentsOfDirectory(at:AIReport.logs,includingPropertiesForKeys:nil)
            .filter({ $0.lastPathComponent.hasPrefix("Hearthstone_") }).max(by:{ $0.path < $1.path }),
              let file = try? FileHandle(forReadingFrom:session.appendingPathComponent("LoadingScreen.log")) else { throw InMatch() }
        defer { try? file.close() }
        let end = try file.seekToEnd()
        try file.seek(toOffset:end > 65536 ? end-65536 : 0)
        let lines = String(decoding:try file.readToEnd() ?? Data(),as:UTF8.self).split(separator:"\n")
        guard let last = lines.last(where:{ $0.contains("currMode=") || $0.contains("nextMode=") }),
              let key = last.split(whereSeparator:\.isWhitespace).last(where:{ $0.hasPrefix("currMode=") || $0.hasPrefix("nextMode=") }),
              !key.contains("GAMEPLAY"), !key.contains("LOADING"), !key.contains("FATAL_ERROR") else { throw InMatch() }
    }

    static func run(_ mode: AIMode, arenaPool: ArenaAI.Pool = .latest) async throws -> AIReport? {
        let root = ReferenceLibraryCache.directoryURL
        var next = Date.distantPast
        var result = try AIReport.load(mode,root:root,arenaPool:arenaPool) {
            try Task.checkCancellation()
            if Date() >= next {
                try checkScene()
                next = Date().addingTimeInterval(1)
            }
        }
        if var r = result {
            try AILesson.apply(to:&r,root:root)
            result = r
        }
        return result
    }
}

struct AIWorkspace: View {
    let mode: AIMode
    let standalone: Bool

    init(mode: AIMode, standalone: Bool = false, initial: AIReport? = nil) {
        self.mode = mode
        self.standalone = standalone
        if let r = initial, let example = r.test.first {
            _report = State(initialValue:r)
            _practice = State(initialValue:AIPractice(r.policy,example:example))
        }
    }
    @State private var report: AIReport?
    @State private var practice: AIPractice?
    @State private var arenaPool = ArenaAI.Pool.latest
    @State private var offset = 0
    @State private var pending: Int?
    @State private var source = "text"
    @State private var message = ""
    @State private var job: Task<Void,Never>?
    @State private var auto: Task<Void,Never>?
    @State private var budget = false
    @State private var reviewing: StreamReview.Entry?
    @StateObject private var voice = AIVoice()

    private func train() {
        guard job == nil else { return }
        if !standalone && PartnerAccess.inGame { message = PartnerAccess.paused; return }
        reset()
        message = "正在本机整理记录、按整局划分样本并训练…"
        job = Task(priority:.utility) {
            defer { job = nil }
            do {
                let result = try await AITraining.run(mode,arenaPool:arenaPool)
                try Task.checkCancellation()
                report = result
                offset = 0
                if let result {
                    practice = AIPractice(result.policy,example:result.test[0])
                    message = ""
                } else {
                    message = mode == .arena ? "该模式暂无可核验版本的三选一记录，可先体验对照练习。" : "样本不足。需要至少两组可核验的\(mode.title)记录。"
                }
            } catch is CancellationError { message = "已停止训练。" }
            catch is AITraining.InMatch { message = "请在炉石大厅或退出游戏后训练。" }
            catch { message = "无法读取本机记录，请检查战绩、日志和指导文件。" }
        }
    }

    private func reset() {
        auto?.cancel()
        auto = nil
        voice.cancel()
        voice.text = ""
        pending = nil
        report = nil
        practice = nil
    }
    private func loadExample(_ next: Int) {
        guard let report, report.test.indices.contains(next) else { return }
        offset = next
        practice = AIPractice(report.policy,example:report.test[next])
        voice.cancel()
        voice.text = ""
        pending = nil
        message = ""
    }

    private func understand() {
        guard let p = practice, !voice.busy else { return }
        pending = p.interpret(voice.text)
        source = voice.transcript == voice.text ? "voice" : "text"
        message = pending == nil ? "没有匹配到唯一动作。请说「选第二个」或直接点候选。" : ""
    }

    private func teach() {
        guard var p = practice, let i = pending, p.options.indices.contains(i), !p.done else { return }
        if report?.arena?.demo == true {
            p.perform(i,taught:false)
            practice = p
            pending = nil
            voice.cancel()
            voice.text = ""
            message = "已完成示例，点击下一题比较套牌变化。"
            return
        }
        do {
            try AILesson(p,selected:i,input:source).save(root:ReferenceLibraryCache.directoryURL)
        } catch { message = "指导保存失败，本步未执行。"; return }
        p.perform(i,taught:true)
        practice = p
        report?.policy = p.policy
        report?.lessons += 1
        pending = nil
        voice.cancel()
        voice.text = ""
        message = mode == .arena ? "已更新本机个人偏好。套牌评分与留出成绩保持不变。" : "已在本机保存这次指导，策略已更新。"
    }

    private func play() {
        guard auto == nil else { auto?.cancel(); auto = nil; return }
        guard let report else { return }
        message = ""
        auto = Task {
            while !Task.isCancelled {
                guard var p = practice else { break }
                if p.done {
                    guard mode != .bg, offset+1 < report.test.count else { break }
                    loadExample(offset+1)
                } else if let i = p.order.first {
                    p.perform(i,taught:false)
                    practice = p
                } else { break }
                do { try await Task.sleep(nanoseconds:950_000_000) } catch { return }
            }
            if !Task.isCancelled { auto = nil }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                HStack {
                    VStack(alignment:.leading,spacing:6) {
                        Text("AI 训练  /  "+mode.title).foregroundStyle(FS.accent).font(FSFont.ui(15,weight:.bold))
                        Text(mode == .arena ? "智能选牌" : mode.action+"演练").font(FSFont.ui(28,weight:.bold))
                    }
                    Spacer()
                    if mode == .bg {
                        if !standalone {
                            Group {
                                Button("直播学习") {
                                    guard !PartnerAccess.inGame else { message = PartnerAccess.paused; return }
                                    StreamWindow.shared.show()
                                }
                                .help("在独立窗口打开斗鱼或虎牙，手动选择已获授权的样本")
                                Button("样本库") {
                                    guard !PartnerAccess.inGame else { message = PartnerAccess.paused; return }
                                    reviewing = .catalog
                                }
                                .help("按版本检查可用样本、独立对局、动作分布和异常")
                                Button("样本标注") {
                                    guard !PartnerAccess.inGame else { message = PartnerAccess.paused; return }
                                    reviewing = .label
                                }
                                .help("从本机样本分析买卖、刷新、打出和升级，人工核对后按版本导出")
                            }
                            .disabled(job != nil || auto != nil || voice.busy || pending != nil)
                        }
                        Button("连续运营复盘") { budget = true }
                            .disabled(job != nil || auto != nil || voice.busy || pending != nil)
                    }

                    if mode == .arena {
                        Picker("记录",selection:$arenaPool) {
                            ForEach(ArenaAI.Pool.allCases,id:\.self) { pool in Text(pool.rawValue).tag(pool) }
                        }.frame(width:170).onChange(of:arenaPool) { _ in reset(); message = "" }
                            .disabled(job != nil || auto != nil || pending != nil || voice.busy)
                        Button("对照练习") {
                            reset()
                            report = ArenaAI.demo()
                            loadExample(0)
                        }.disabled(job != nil || auto != nil || pending != nil || voice.busy)
                    }
                    if job != nil {
                        ProgressView().controlSize(.small)
                        Button("停止训练") { job?.cancel() }
                    } else {
                        Button(report == nil || report?.arena?.demo == true ? "从本机记录训练" : "重新训练",action:train)
                            .buttonStyle(.borderedProminent).tint(FS.surfaceRaised)
                            .disabled(voice.busy || auto != nil || pending != nil)
                    }
                }
                Text("离线演练 · 不操作炉石客户端　｜　"+description).foregroundStyle(FS.text)
                if mode == .bg && !standalone { AIShadowPanel() }
                if !message.isEmpty { Text(message).foregroundStyle(FS.accent) }
                if let report, let p = practice {
                    if let info = report.arena {
                        ArenaAIOverview(report:report,summary:info)
                    } else { metrics(report) }
                    HStack(alignment:.top,spacing:16) {
                        choices(report,p).frame(maxWidth:.infinity,alignment:.leading)
                        coaching(p).frame(width:350)
                    }
                } else {
                    intro
                }
            }.padding(28).frame(maxWidth:1220,alignment:.leading).frame(maxWidth:.infinity)
        }
        .background(FS.background).foregroundStyle(FS.textBright).font(FSFont.ui(14))
        .onDisappear { job?.cancel(); reset() }
        .sheet(item:$reviewing) { StreamReview(entry:$0) }
        .sheet(isPresented:$budget) { AIBudgetReview() }
    }

    private var description: String {
        switch mode {
        case .bg: "每题还原一次购买前的商店。练习金 6，每张 3 金，自动上场，场满留手。暂不结算特效和三连。"
        case .arena: "只用选牌前的已知信息。分数用于比较候选，不能换算成胜率。"
        case .constructed: "逐张判断起手留换，跳过无法区分的重名牌。"
        }
    }

    @ViewBuilder private var intro: some View {
        if mode == .arena {
            VStack(alignment:.leading,spacing:16) {
                Label("同样三张牌，换副套牌会怎么选？",systemImage:"rectangle.stack").font(FSFont.ui(20,weight:.bold))
                Text("打开「对照练习」，先看两副示例套牌的费用曲线，再比较三张候选的排序。")
                Text("从本机记录训练时，最新一轮留作演练。普通与地下竞技场按版本和赛季分开。")
                Text("套牌建议会考虑站场、解场、补牌和种族配合。切换到个人偏好，可查看历史选择和指导学到的倾向。")
                Text("旧记录仅做单卡比较。无法确认的版本、重复候选、已标记的传说组合和重选会跳过。")
                    .foregroundStyle(FS.textDim).font(FSFont.ui(13))
            }.padding(26).frame(maxWidth:.infinity,alignment:.leading)
                .background(FS.surface,in:RoundedRectangle(cornerRadius:14))
        } else { genericIntro }
    }

    private var genericIntro: some View {
        VStack(alignment:.leading,spacing:18) {
            Label("人机共训",systemImage:"person.2.fill").foregroundStyle(FS.accent).font(FSFont.ui(20,weight:.bold))
            Text("1    在大厅点击上方训练按钮。最近的整组记录将留作测试和练习。")
            Text("2    AI 列出可选动作和影响评分的特征。你可以让它自己选，也可以逐步指导。")
            Text("3    输入「选第二个」或按住说话，核对后再执行。只保存选择和特征，不保存原话或录音。")
            Text(mode == .bg ? "需要最新记录版本内至少两局单人战棋战绩及对应的 Power.log。" : "需要本机保存的"+mode.action+"记录。")
                .foregroundStyle(FS.textDim)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(26).background(FS.surface,in:RoundedRectangle(cornerRadius:14))
    }

    private func metrics(_ r: AIReport) -> some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                if let build = r.policy.build { metric("版本",build) }
                metric("训练样本","\(r.trained)")
                metric("留出首选命中","\(r.correct) / \(r.test.count)")
                metric("规则命中","\(r.baseline) / \(r.test.count)")
                metric("随机期望",String(format:"%.1f / %d",r.random,r.test.count))
                metric("本机指导","\(r.lessons) 次")
            }
            Text("共 \(r.groups) 组，采用 \(r.trained+r.test.count) / \(r.attempts) 步。命中率只衡量指导前的模型与历史选择是否一致。规则为"+(mode == .bg ? "攻防总和最高。" : mode == .arena ? "费用最低。" : "三费及以下保留。"))
                .foregroundStyle(FS.textDim).font(FSFont.ui(12))
        }.padding(16).background(FS.surface,in:RoundedRectangle(cornerRadius:12))
    }

    private func metric(_ name:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(name).foregroundStyle(FS.text)
            Text(value).font(FSFont.ui(21,weight:.bold)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private func choices(_ r: AIReport,_ p: AIPractice) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("练习 \(offset+1) / \(r.test.count)").font(FSFont.ui(17,weight:.bold))
                Spacer()
                if let info = r.arena, !info.demo {
                    Picker("排序",selection:Binding(get:{ p.policy.arenaPersonal },set:{ personal in
                        practice?.policy.arenaPersonal = personal
                        report?.policy.arenaPersonal = personal
                        voice.text = ""
                    })) {
                        Text("套牌建议").tag(false)
                        Text("个人偏好").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:190)
                        .disabled(pending != nil || (r.trained == 0 && r.lessons == 0))
                }
                Button("重置") { loadExample(offset) }
                Button("下一题") { loadExample((offset+1)%r.test.count) }
            }.disabled(voice.busy || auto != nil)
            Text(r.test[offset].context).foregroundStyle(FS.text)
            if mode == .bg {
                Text("练习金 \(p.gold)   ·   场上 \(p.board.count) / 7").foregroundStyle(FS.accent)
                if !p.board.isEmpty {
                    Text(p.board.map { ZhCardIndex.shared.cards[$0.card]?.name ?? $0.card }.joined(separator:"  ·  "))
                        .foregroundStyle(FS.text).font(FSFont.ui(12)).fixedSize(horizontal:false,vertical:true)
                }
            }
            if r.arena != nil {
                ArenaAIDeckView(deck:r.test[offset].arenaDeck)
                ForEach(Array(p.order.enumerated()),id:\.offset) { pos,i in
                    Button {
                        pending = i
                        source = "tap"
                        message = ""
                    } label: {
                        ArenaAIOptionView(practice:p,index:i,position:pos,selected:pending == i,
                                          hasDeck:r.test[offset].arenaDeck != nil)
                    }.buttonStyle(.plain).disabled(auto != nil || voice.busy)
                }
                if p.done {
                    Label("本题已完成",systemImage:"checkmark.circle.fill").foregroundStyle(FS.win)
                    let row = r.test[offset]
                    if row.options.indices.contains(row.label) {
                        Text("历史选择　"+row.options[row.label].name)
                    }
                }
            } else if p.done {
                Label("本题已完成",systemImage:"checkmark.circle.fill").foregroundStyle(FS.win)
                Text("历史首步　"+r.test[offset].options[r.test[offset].label].name)
            } else {
                ForEach(Array(p.order.enumerated()),id:\.offset) { pos,i in
                    Button {
                        pending = i
                        source = "tap"
                        message = ""
                    } label: {
                        HStack(spacing:12) {
                            Text("\(pos+1)").foregroundStyle(FS.accent).font(FSFont.ui(18,weight:.bold))
                            VStack(alignment:.leading,spacing:4) {
                                Text(p.options[i].name).font(FSFont.ui(15,weight:.semibold))
                                Text(p.options[i].detail).foregroundStyle(FS.text)
                            }
                            Spacer()
                            VStack(alignment:.trailing,spacing:4) {
                                Text((pos == 0 ? "AI 首选  " : "")+(i == p.strongest ? "规则首选" : "")).foregroundStyle(FS.accent)
                                Text(p.policy.explain(p.options,index:i)).foregroundStyle(FS.text)
                            }.font(FSFont.ui(12))
                        }.padding(12).background(pending == i ? FS.surfaceRaised : FS.surface,in:RoundedRectangle(cornerRadius:9))
                    }.buttonStyle(.plain).disabled(auto != nil || voice.busy)
                }
            }
        }
    }

    private func coaching(_ p: AIPractice) -> some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text("人机共训").font(FSFont.ui(18,weight:.bold))
                Spacer()
                let finished = p.done && (mode == .bg || offset+1 >= (report?.test.count ?? 0))
                Button(auto != nil ? "暂停" : "让 AI 自己选",action:play)
                    .disabled(auto == nil && (finished || voice.busy || pending != nil || !voice.text.isEmpty))
            }
            if !p.done, let first = p.order.first {
                let choice = p.options[first]
                let verb = mode == .bg ? "买入" : mode == .arena ? "选" : ""
                let next = mode == .bg ? (p.board.count < 7 ? "，放到最右侧" : "，场满留手") : ""
                Text((p.policy.arenaPersonal ? "你可能会" : "我建议")+verb+choice.name+next+"。")
                    .font(FSFont.ui(16,weight:.semibold)).foregroundStyle(FS.accent)
                if mode == .arena {
                    Text(p.arenaAdvice).foregroundStyle(FS.text).fixedSize(horizontal:false,vertical:true)
                }
                Text(mode == .bg ? "试试「买第二个」「优先买圣盾」「优先凑对子」「选身材最大的」" : mode == .arena ? "试试「优先低费」「按推荐」" : "试试「保留」「换掉」「按推荐」").foregroundStyle(FS.text)
                TextField("输入指令或按住说话",text:$voice.text)
                    .textFieldStyle(.roundedBorder).onSubmit(understand)
                    .onChange(of:voice.text) { _ in
                        pending = nil
                        if !voice.busy { voice.status = "" }
                    }.disabled(voice.busy || auto != nil)
                HStack {
                    Label(voice.recording ? "松开结束" : "按住说话",systemImage:voice.recording ? "waveform" : "mic.fill")
                        .padding(8).background(FS.surfaceRaised,in:Capsule()).contentShape(Capsule())
                        .gesture(DragGesture(minimumDistance:0).onChanged { _ in
                            guard auto == nil else { return }
                            pending = nil
                            voice.begin()
                        }.onEnded { _ in voice.release() })
                    Spacer()
                    Button("理解指令",action:understand).disabled(voice.busy || auto != nil || voice.text.isEmpty)
                }
                if !voice.status.isEmpty { Text(voice.status).foregroundStyle(FS.text) }
                if let i = pending, p.options.indices.contains(i) {
                    let action = mode == .bg ? "买入" : mode == .arena ? "选择" : ""
                    let number = (p.order.firstIndex(of:i) ?? 0)+1
                    Text("我会\(action)\(p.options[i].name)（方案 \(number)）")
                        .foregroundStyle(FS.accent).font(FSFont.ui(16,weight:.bold))
                    HStack {
                        Button(report?.arena?.demo == true ? "确认试选" : "确认执行并学习",action:teach).disabled(voice.busy)
                        Button("取消") { pending = nil; voice.text = ""; voice.status = "" }
                    }
                }
            }
            Divider()
            Text("本题操作").foregroundStyle(FS.text)
            if p.history.isEmpty { Text("等待选择").foregroundStyle(FS.textDim) }
            ForEach(Array(p.history.enumerated()),id:\.offset) { _,step in Text(step).foregroundStyle(FS.win) }
            Text("语音只在本机识别。保存的是候选特征和选择，不保存录音或原文。").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
        }.padding(18).background(FS.surface,in:RoundedRectangle(cornerRadius:12))
    }
}
