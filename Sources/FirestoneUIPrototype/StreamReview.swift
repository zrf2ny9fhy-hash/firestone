import AppKit
import SwiftUI
import Combine

@MainActor
final class StreamReviewSession: ObservableObject {
    typealias Library = StreamSamples
    @Published private(set) var library: Library?
    @Published private(set) var catalog: Library.Audit?
    @Published private(set) var index = 0
    @Published private(set) var pictures = [Library.Preview?]()
    @Published private(set) var suggestion: StreamSuggestion?
    @Published private(set) var analyzing = false
    @Published private(set) var scanning = false
    @Published private(set) var screened = [Int:StreamScreening.Result]()
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published private(set) var failure = ""
    @Published private(set) var approved = 0
    @Published private(set) var skipped = 0
    @Published private(set) var builds = [String]()
    @Published var build = "" {
        didSet { if oldValue != build { status = ""; failure = "" } }
    }
    @Published var draft = Library.Label()
    @Published var focus = 2
    @Published var skip = Library.skips[0]
    @Published var verified = false
    private var saved = Library.Label()
    private var task: Task<Void,Never>?

    var dirty: Bool { saved != draft }
    var current: Library.Clip? {
        guard let library, library.clips.indices.contains(index) else { return nil }
        return library.clips[index]
    }
    var usable: Bool { pictures.prefix(3).compactMap { $0 }.count == 3 }
    var canApprove: Bool {
        usable && verified && !draft.game.isEmpty && !draft.build.isEmpty && !draft.action.isEmpty
    }

    func cancel() {
        task?.cancel()
        analyzing = false
        scanning = false
        screened = [:]
        suggestion = nil
        task = nil
        busy = false
    }

    // File access and JPEG decoding run on the cooperative pool, never in the overlay.
    private nonisolated static func work<T>(_ action: @Sendable () throws -> T) async throws -> T {
        try Task.checkCancellation()
        return try action()
    }

    private func run<T>(_ operation: @escaping @Sendable () throws -> T, then: @escaping (T) -> Void) {
        guard !busy, !PartnerAccess.inGame else { return }
        busy = true
        failure = ""
        status = ""
        task = Task(priority:.utility) { [weak self] in
            do {
                let value = try await Self.work(operation)
                guard let self, !Task.isCancelled else { return }
                self.analyzing = false
                self.scanning = false
                self.busy = false
                self.task = nil
                then(value)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.analyzing = false
                self.scanning = false
                self.busy = false
                self.task = nil
                self.failure = error.localizedDescription
            }
        }
    }

    func choose(catalog: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "打开样本"
        panel.message = "选择 Firestone 采样图片所在文件夹。保存时会在原目录写入标注，原图保持不变。"
        if panel.runModal() == .OK, let url = panel.url { open(url,catalog:catalog) }
    }

    func open(_ url: URL, catalog inspect: Bool = false) {
        let previous = library?.folder == url ? current?.id : nil
        run({
            let data = try Library.open(url)
            return (data, inspect ? try data.audit() : nil)
        }) { [weak self] data, report in
            guard let self else { return }
            self.catalog = nil
            self.suggestion = nil
            self.screened = [:]
            self.update(data)
            let first = data.clips.firstIndex { data.label($0) == nil } ?? 0
            if let report {
                self.index = data.clips.firstIndex { $0.id == previous } ?? first
                self.pictures = []
                self.saved = Library.Label()
                self.draft = self.saved
                self.catalog = report
            } else {
                self.visit(first)
            }
        }
    }

    private func update(_ data: Library) {
        library = data
        let entries = data.clips.compactMap { data.label($0) }
        let reviews = entries.filter(\.approved)
        approved = reviews.count
        skipped = entries.filter { !$0.skip.isEmpty }.count
        builds = Set(reviews.map(\.build)).sorted { $0.compare($1,options:.numeric) == .orderedDescending }
        if !builds.contains(build) { build = builds.first ?? "" }
    }

    func visit(_ i: Int, message: String = "") {
        guard let data = library, data.clips.indices.contains(i), !busy else { return }
        catalog = nil
        let clip = data.clips[i]
        if clip.batch != current?.batch { screened = [:] }
        let entry = data.suggested(clip)
        index = i
        suggestion = nil
        pictures = []
        focus = 2
        draft = entry
        saved = entry
        skip = entry.skip.isEmpty ? Library.skips[0] : entry.skip
        verified = false
        let names = clip.frames + [clip.following,clip.settled].compactMap { $0 }
        run({ names.map { try? data.preview($0) } }) { [weak self] frames in
            guard let self else { return }
            self.pictures = frames
            self.status = message
            self.restoreSuggestion()
            if !self.usable {
                self.failure = "缺少可读取的原图，无法审核。可跳过此组。"
            } else if entry.approved && entry.fingerprints != frames.prefix(3).compactMap({ $0?.digest }) {
                self.failure = "原图发生变化，请重新核对或撤销标注。"
            }
        }
    }

    var analysisBlock: String? { StreamScreening.block(pictures,saved:saved) }
    var confirmationFrame: Library.Preview? { StreamScreening.settled(pictures) }

    private func restoreSuggestion() {
        guard let result = screened[index] else { return }
        guard result.matches(pictures) else {
            screened[index] = nil
            suggestion = nil
            failure = "样本已变更，旧结果已移除。请重新打开本组并初筛。"
            return
        }
        suggestion = result.hint
    }

    func scanBatch() {
        guard !busy, !dirty, !PartnerAccess.inGame, catalog == nil,
              let data = library, let clip = current else { return }
        scanning = true
        run({ try StreamScreening.scan(data,batch:clip.batch) }) { [weak self] results in
            guard let self, !PartnerAccess.inGame, self.current == clip,
                  self.library?.folder == data.folder else { return }
            self.screened = results
            self.suggestion = nil
            if results.isEmpty {
                self.status = "本批没有未标注的组。"
            } else if results[self.index] != nil {
                self.restoreSuggestion()
            } else if let first = results.keys.min() {
                self.visit(first)
            }
        }
    }

    func group(hasAction: Bool) -> [Int] {
        screened.compactMap { ($0.value.hint.action != nil) == hasAction ? $0.key : nil }.sorted()
    }

    func nextScreened(hasAction: Bool) {
        let list = group(hasAction:hasAction)
        if let i = list.first(where:{ $0 > index }) ?? list.first { visit(i) }
    }

    func analyze() {
        guard !busy, !PartnerAccess.inGame, catalog == nil, analysisBlock == nil,
              let folder = library?.folder, let clip = current,
              let before = pictures[2], let after = pictures[3] else { return }
        let settled = confirmationFrame
        analyzing = true
        run({
            try StreamSuggestion.analyze(before:before.image,after:after.image,settled:settled?.image)
        }) { [weak self] result in
            guard let self, !PartnerAccess.inGame, self.library?.folder == folder,
                  self.current == clip, self.analysisBlock == nil, self.confirmationFrame?.digest == settled?.digest,
                  self.pictures[2]?.digest == before.digest, self.pictures[3]?.digest == after.digest else { return }
            self.suggestion = result
        }
    }

    var canUseSuggestion: Bool {
        suggestion?.action != nil && draft.action.isEmpty && !saved.approved && saved.skip.isEmpty
    }

    func useSuggestion() {
        guard canUseSuggestion, !busy, !PartnerAccess.inGame, let action = suggestion?.action else { return }
        draft.action = action
        verified = false
    }

    func nextPending() {
        guard let data = library else { return }
        let n = data.clips.count
        for step in 1...n {
            let i = (index + step) % n
            if let entry = data.label(data.clips[i]), entry.approved || !entry.skip.isEmpty { continue }
            visit(i)
            return
        }
        status = "所有窗口均已处理。"
    }

    enum Decision { case accept, skip, draft, reset }

    func save(_ choice: Decision) {
        guard let data = library, let clip = current else { return }
        var item = draft
        item.game = item.game.trimmingCharacters(in:.whitespacesAndNewlines)
        item.build = item.build.trimmingCharacters(in:.whitespacesAndNewlines)
        item.skip = ""
        item.fingerprints = []
        item.confirmed = false
        switch choice {
        case .accept:
            guard canApprove else { return }
            item.confirmed = true
            item.fingerprints = pictures.prefix(3).compactMap { $0?.digest }
        case .skip:
            item = Library.Label()
            item.skip = skip
        case .draft, .reset: break
        }
        let entry = choice == .reset ? nil : item
        run({ try data.saving(entry,for:clip) }) { [weak self] updated in
            guard let self else { return }
            self.update(updated)
            if let entry, entry.approved { self.build = entry.build }
            let advance = choice == .accept || choice == .skip
            let reviewed = self.screened.removeValue(forKey:self.index)
            var i = advance ? min(updated.clips.count-1,self.index+1) : self.index
            if advance, let reviewed, !self.screened.isEmpty {
                let same = self.group(hasAction:reviewed.hint.action != nil)
                let remaining = same.isEmpty ? self.screened.keys.sorted() : same
                i = remaining.first(where:{ $0 > self.index }) ?? remaining.first ?? i
            }
            self.visit(i,message:choice == .reset ? "已撤销本组标注" : "已保存到本机")
        }
    }

    func export() {
        guard let data = library, !dirty, !build.isEmpty else { return }
        let selected = build
        run({ try data.export(build:selected) }) { [weak self] result in
            self?.status = "已导出 " + String(result.rows) + " 组 · " + String(result.games) + " 局" +
                (result.games < 2 ? " · 训练还需另一局" : "")
            NSWorkspace.shared.activateFileViewerSelecting([result.url])
        }
    }
}

struct StreamReview: View {
    enum Entry: String, Identifiable {
        case label, catalog
        var id: String { rawValue }
    }
    var entry: Entry = .label
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = StreamReviewSession()
    @State private var discard: (() -> Void)?
    @State private var confirmDiscard = false
    @State private var expanded = false

    private func leave(_ action: @escaping () -> Void) {
        if model.dirty { discard = action; confirmDiscard = true } else { action() }
    }

    private var inCatalog: Bool { model.library == nil ? entry == .catalog : model.catalog != nil }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Label(inCatalog ? "战棋样本库" : "三帧动作标注",systemImage:inCatalog ? "books.vertical" : "square.stack.3d.up").font(FSFont.ui(20,weight:.bold))
                    .foregroundStyle(FS.accent)
                if let data = model.library {
                    Text(data.folder.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Text("\(data.frameCount) 帧").foregroundStyle(FS.textDim)
                    Button("切换文件夹") { leave { expanded = false; model.choose(catalog:inCatalog) } }.disabled(model.busy)
                }
                Spacer()
                if model.busy {
                    ProgressView().controlSize(.small)
                    if model.scanning { Text("正在初筛本批…") }
                    if inCatalog || model.analyzing || model.scanning { Button("取消") { model.cancel() } }
                } else if let data = model.library {
                    if model.catalog != nil {
                        Button("重新检查") { model.open(data.folder,catalog:true) }
                        Button("进入标注") { model.visit(model.index) }
                    } else {
                        if !expanded {
                            Button("初筛本批") { model.scanBatch() }
                                .disabled(model.dirty)
                                .help(model.dirty ? "先保存当前标注" : "仅处理当前批次未标注的组，不改草稿，不自动通过")
                        }
                        Button("样本库") { leave { expanded = false; model.open(data.folder,catalog:true) } }
                    }
                }
                Button("完成") { leave { dismiss() } }.disabled(model.busy)
            }
            if let data = model.library, let clip = model.current {
                if let report = model.catalog {
                    StreamCatalog(model:model,library:data,report:report)
                        .id(report.id)
                        .disabled(model.busy)
                } else if expanded {
                    frame(model.focus).onTapGesture { expanded = false }
                    Button("返回标注") { expanded = false }
                } else {
                    HStack(alignment:.top,spacing:18) {
                        viewer(data,clip)
                        editor(data,clip).frame(width:315)
                    }.disabled(model.busy)
                }
                if model.catalog == nil { footer }
            } else {
                VStack(spacing:16) {
                    Image(systemName:"photo.on.rectangle.angled").font(.system(size:40)).foregroundStyle(FS.accent)
                    Text(inCatalog ? "按游戏版本检查训练样本" : "先看动作前的三帧，再核对下一步").font(FSFont.ui(22,weight:.bold))
                    Text("打开直播学习保存的 JPG 文件夹。只读取本机图片，不会连接直播间。")
                    Text(inCatalog ? "查看可用样本、独立对局和十类动作分布，定位缺图和重复记录。" : "每批 30 张图最多组成 28 个重叠窗口，同一个动作只标一次。")
                    Button("选择样本文件夹…") { model.choose(catalog:inCatalog) }
                        .buttonStyle(.borderedProminent).tint(FS.surfaceRaised).disabled(model.busy)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(FS.surface,in:RoundedRectangle(cornerRadius:14))
            }
            if !model.failure.isEmpty { Text(model.failure).foregroundStyle(FS.loss).lineLimit(2).help(model.failure) }
        }
        .padding(20).frame(width:960,height:620,alignment:.topLeading)
        .foregroundStyle(FS.textBright).background(FS.background).font(FSFont.ui(13))
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(model.dirty || model.busy)
        .onReceive(LiveOverlay.shared.$state.map(\.scene).removeDuplicates()) { scene in
            if PartnerAccess.busy(scene) { model.cancel(); dismiss() }
        }
        .onDisappear { model.cancel() }
        .alert("放弃尚未保存的标注？",isPresented:$confirmDiscard) {
            Button("继续编辑",role:.cancel) { discard = nil }
            Button("放弃修改",role:.destructive) { let go = discard; discard = nil; go?() }
        }
    }

    private func frame(_ i: Int) -> some View {
        ZStack {
            Color.black.opacity(0.66)
            if model.pictures.indices.contains(i), let picture = model.pictures[i] {
                Image(decorative:picture.image,scale:1).resizable().scaledToFit()
            } else if !model.busy {
                Text(i >= 3 ? "无核对图" : "原图不可用").foregroundStyle(FS.text)
            }
        }.clipShape(RoundedRectangle(cornerRadius:7))
    }

    private func viewer(_ data: StreamSamples,_ clip: StreamSamples.Clip) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("第 \(model.index+1) / \(data.clips.count) 组").monospacedDigit()
                Text("批次 \(clip.batch.prefix(8)) · \(clip.range)").foregroundStyle(FS.textDim)
                if let source = data.sources[clip.batch] {
                    Text(source.name + " · " + source.id).foregroundStyle(FS.accent)
                        .lineLimit(1).help(source.title + "，请核对实际视角")
                }
                Spacer()
                Button("上一组") { leave { model.visit(model.index-1) } }.disabled(model.index == 0)
                Button("下一组") { leave { model.visit(model.index+1) } }.disabled(model.index+1 >= data.clips.count)
                Button("下一待审") { leave { model.nextPending() } }
            }
            frame(model.focus)
                .overlay(alignment:.topTrailing) {
                    Button { expanded = true } label: { Image(systemName:"arrow.up.left.and.arrow.down.right") }
                        .help("放大查看").padding(6)
                }
                .onTapGesture { expanded = true }
            HStack(spacing:9) {
                ForEach(0..<5,id:\.self) { i in
                    Button { model.focus = i } label: {
                        VStack(spacing:5) {
                            frame(i).frame(height:64).overlay(RoundedRectangle(cornerRadius:7)
                                .stroke(model.focus == i ? FS.accent : FS.line,lineWidth:2))
                            Text(i < 3 ? "输入帧 " + String(i+1) : (i == 3 ? "4 · 核对结果" : "5 · 检查变化"))
                                .foregroundStyle(model.focus == i ? FS.accent : FS.text)
                        }.frame(maxWidth:.infinity)
                    }.buttonStyle(.plain)
                }
            }
            assistance
            Text("只标第三帧后的首个明确动作。快速连招无法分清时请跳过，同一次操作只标一次。")
                .foregroundStyle(FS.text).font(FSFont.ui(12))
        }
    }

    private var assistance: some View {
        HStack(spacing:10) {
            if let hint = model.suggestion {
                VStack(alignment:.leading,spacing:4) {
                    HStack(spacing:10) {
                        Text(hint.action.map { "候选 · " + $0 } ?? "需人工判断")
                            .font(FSFont.ui(14,weight:.bold)).foregroundStyle(FS.accent)
                        Text(hint.measurements).monospacedDigit().foregroundStyle(FS.text)
                            .help("第 3 帧与后续图的金币读数，以及各区域颜色变化的比例")
                    }
                    Text(hint.detail).foregroundStyle(FS.textBright)
                }
                Spacer(minLength:0)
                if model.canUseSuggestion {
                    Button("填入动作") { model.useSuggestion() }
                        .help("仅填入动作，核实后再通过")
                }
            } else {
                Button(model.analyzing ? "分析中…" : "分析这组") { model.analyze() }
                    .disabled(model.analysisBlock != nil)
                Text(model.analysisBlock ?? (model.confirmationFrame == nil
                    ? "第 5 帧缺失或重复，仅检查购买、出售和刷新。"
                    : "本机检查买卖、刷新、打出、升级、冻结和解冻。核对图不导出。"))
                    .foregroundStyle(FS.text)
                Spacer(minLength:0)
            }
        }
        .font(FSFont.ui(12)).frame(minHeight:36)
        .padding(.horizontal,10).padding(.vertical,6)
        .background(FS.surface,in:RoundedRectangle(cornerRadius:8))
    }

    private func screenedButton(_ hasAction: Bool) -> some View {
        let count = model.group(hasAction:hasAction).count
        return Button((hasAction ? "有候选 " : "待判断 ") + String(count)) {
            leave { model.nextScreened(hasAction:hasAction) }
        }.disabled(count == 0)
    }

    private func editor(_ data: StreamSamples,_ clip: StreamSamples.Clip) -> some View {
        let entry = data.label(clip)
        return ScrollView {
            VStack(alignment:.leading,spacing:10) {
                if !model.screened.isEmpty {
                    HStack {
                        Text("本批").foregroundStyle(FS.text)
                        Spacer()
                        screenedButton(true)
                        screenedButton(false)
                    }
                    Text("点分类逐组核对，草稿和已处理的组不参与初筛。")
                        .font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                    Divider()
                }
                HStack {
                    Text("下一步做了什么？").font(FSFont.ui(16,weight:.bold))
                    Spacer()
                    Text(badge(entry)).foregroundStyle(FS.accent)
                }
                HStack {
                    TextField("匿名局号 M01",text:$model.draft.game)
                    TextField("版本 37.2.258741",text:$model.draft.build)
                }
                Text("同局跨批沿用同一局号。未知版本先存草稿。").font(FSFont.ui(12)).foregroundStyle(FS.text)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),spacing:6) {
                    ForEach(StreamSamples.actions,id:\.self) { action in
                        Button { model.draft.action = action; model.verified = false } label: {
                            Text(action).frame(maxWidth:.infinity).padding(.vertical,6)
                                .background(model.draft.action == action ? FS.accent : FS.surfaceRaised,in:RoundedRectangle(cornerRadius:6))
                                .foregroundStyle(model.draft.action == action ? FS.background : FS.textBright)
                        }.buttonStyle(.plain)
                    }
                }
                Picker("操作意义",selection:$model.draft.basis) {
                    ForEach(StreamSamples.evidence,id:\.self) { Text($0).tag($0) }
                }
                TextField("对象、可见结果或意图依据，仅本机保存",text:$model.draft.note,axis:.vertical)
                    .lineLimit(2...3)
                Toggle("已核实授权、本人视角、时序和结果",isOn:$model.verified)
                    .toggleStyle(.checkbox).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button("存草稿") { model.save(.draft) }
                    Spacer()
                    Button("通过并继续") { model.save(.accept) }
                        .buttonStyle(.borderedProminent).tint(FS.surfaceRaised).disabled(!model.canApprove)
                }
                Divider()
                HStack {
                    Picker("原因",selection:$model.skip) {
                        ForEach(StreamSamples.skips,id:\.self) { Text($0).tag($0) }
                    }
                    Button("跳过") { model.save(.skip) }
                }
                if entry != nil {
                    Button("撤销本组标注") { model.save(.reset) }
                }
            }.padding(14)
        }.background(FS.surface,in:RoundedRectangle(cornerRadius:12))
    }

    private func badge(_ entry: StreamSamples.Label?) -> String {
        if model.dirty { return "未保存" }
        guard let entry else { return "待审核" }
        if !entry.skip.isEmpty { return "已跳过" }
        return entry.approved ? "已通过" : "草稿"
    }

    private var footer: some View {
        HStack(spacing:12) {
            Text("通过 \(model.approved) · 跳过 \(model.skipped)").foregroundStyle(FS.accent)
            Text(model.status).foregroundStyle(FS.text).lineLimit(1)
            Spacer()
            if !model.builds.isEmpty {
                Picker("导出版本",selection:$model.build) {
                    ForEach(model.builds,id:\.self) { Text($0).tag($0) }
                }.frame(width:200).disabled(model.busy)
                Button("导出训练清单") { model.export() }.disabled(model.dirty || model.busy)
            }
        }
    }
}
