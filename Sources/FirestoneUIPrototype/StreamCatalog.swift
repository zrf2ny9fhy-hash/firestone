import SwiftUI

/// The folder queue includes unversioned drafts. Distribution and export always
/// use one build and only its checked rows.
struct StreamCatalog: View {
    @ObservedObject var model: StreamReviewSession
    let library: StreamSamples
    let report: StreamSamples.Audit
    @State private var filter: Selection = .all
    @State private var game = ""

    private enum Selection: Equatable { case all, problems, action(String) }

    var body: some View {
        let summary = report.summary(model.build)
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Text("整个文件夹").foregroundStyle(FS.text)
                queue("待审核",report.pending)
                queue("草稿",report.drafts)
                queue("已跳过",report.skipped)
                Spacer()
                if !model.builds.isEmpty {
                    Picker("已审核版本",selection:$model.build) {
                        ForEach(model.builds,id:\.self) { Text($0).tag($0) }
                    }.frame(width:235)
                }
            }
            if summary.rows.isEmpty {
                VStack(spacing:16) {
                    Image(systemName:"rectangle.stack.badge.plus").font(.system(size:40)).foregroundStyle(FS.accent)
                    Text("还没有已通过的标注").font(FSFont.ui(20,weight:.bold))
                    Text("先核对三帧和下一步动作。通过审核后，这里会按版本统计。").foregroundStyle(FS.text)
                    Button("开始标注") { model.visit(report.pending.first ?? report.drafts.first ?? 0) }
                        .buttonStyle(.borderedProminent).tint(FS.surfaceRaised)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(FS.surface,in:RoundedRectangle(cornerRadius:12))
            } else {
                HStack(spacing:10) {
                    metric("可用样本",String(summary.clean.count),FS.win)
                    metric("独立对局",String(summary.games),FS.textBright)
                    metric("动作覆盖","\(summary.counts.count) / 10",FS.accent)
                    Button {
                        filter = filter == .problems ? .all : .problems
                        game = ""
                    } label: {
                        metric("待修复",String(summary.blocked),summary.blocked == 0 ? FS.text : FS.loss)
                            .overlay(RoundedRectangle(cornerRadius:10).stroke(filter == .problems ? FS.loss : .clear))
                    }.buttonStyle(.plain).disabled(summary.blocked == 0)
                }
                HStack(alignment:.top,spacing:12) {
                    distribution(summary).frame(width:330)
                    records(summary)
                }
                HStack {
                    Text(message(summary)).foregroundStyle(summary.blocked > 0 ? FS.loss : FS.text)
                    Spacer()
                    Button("导出该版本清单") { model.export() }
                        .buttonStyle(.borderedProminent).tint(FS.surfaceRaised)
                        .disabled(summary.blocked > 0 || summary.clean.isEmpty)
                }
            }
        }
        .onChange(of:model.build) { _ in reset() }

    }

    private func message(_ s: StreamSamples.Audit.Summary) -> String {
        if s.blocked > 0 { return "本版本有 \(s.blocked) 组异常。点击待修复，逐组核对或跳过后再导出。" }
        if !model.status.isEmpty { return model.status }
        if s.games < 2 { return "可先导出。按整局划分训练集和验证集还需另一局。" }
        return "已满足两局分组下限。导出含该版本全部可用样本，不受列表筛选影响。"
    }

    private func queue(_ text: String, _ items: [Int]) -> some View {
        Button(text + "  " + String(items.count)) {
            if let index = items.first { model.visit(index) }
        }.disabled(items.isEmpty).help("打开首个" + text + "样本")
    }

    private func metric(_ label: String, _ number: String, _ color: Color) -> some View {
        HStack {
            Text(label).foregroundStyle(FS.text)
            Spacer()
            Text(number).font(FSFont.ui(24,weight:.bold)).foregroundStyle(color).monospacedDigit()
        }.padding(.horizontal,16).frame(maxWidth:.infinity,minHeight:62)
            .background(FS.surface,in:RoundedRectangle(cornerRadius:10))
    }

    private func distribution(_ summary: StreamSamples.Audit.Summary) -> some View {
        let largest = max(1, summary.counts.values.max() ?? 0)
        return VStack(alignment:.leading,spacing:6) {
            HStack {
                Text("动作分布").font(FSFont.ui(15,weight:.bold))
                Spacer()
                Text("仅统计可用样本").foregroundStyle(FS.textDim)
            }.padding(.bottom,4)
            ForEach(StreamSamples.actions,id:\.self) { action in
                let count = summary.counts[action] ?? 0
                Button {
                    game = ""
                    filter = filter == .action(action) ? .all : .action(action)
                } label: {
                    HStack(spacing:10) {
                        Text(action).frame(width:32)
                        GeometryReader { geo in
                            Capsule().fill(FS.line).overlay(alignment:.leading) {
                                Capsule().fill(FS.accent).frame(width:geo.size.width * CGFloat(count) / CGFloat(largest))
                            }
                        }.frame(height:7)
                        Text(String(count)).monospacedDigit().frame(width:52,alignment:.trailing)
                    }.padding(.horizontal,6).frame(height:24)
                        .background(filter == .action(action) ? FS.surfaceRaised : .clear,in:RoundedRectangle(cornerRadius:5))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(count == 0)
            }
        }.padding(15).frame(maxHeight:.infinity,alignment:.top)
            .background(FS.surface,in:RoundedRectangle(cornerRadius:12))
    }

    private func reset() { filter = .all; game = "" }

    private func records(_ summary: StreamSamples.Audit.Summary) -> some View {
        let items = summary.rows.filter { row in
            guard game.isEmpty || row.game.localizedCaseInsensitiveContains(game) else { return false }
            switch filter {
            case .all: return true
            case .problems: return row.issue != nil
            case .action(let kind): return row.issue == nil && row.action == kind
            }
        }
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("审核记录  \(items.count)").font(FSFont.ui(15,weight:.bold))
                Spacer()
                TextField("搜索局号",text:$game).frame(width:120)
                Button("全部") { reset() }.disabled(filter == .all && game.isEmpty)
            }
            HStack {
                Text("局号").frame(width:75,alignment:.leading)
                Text("批次 · 帧号").frame(width:163,alignment:.leading)
                Text("动作").frame(width:48)
                Text("检查结果")
            }.foregroundStyle(FS.textDim).font(FSFont.ui(12)).padding(.horizontal,8)
            if items.isEmpty {
                Text("没有匹配的记录").foregroundStyle(FS.textDim).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:4) {
                        ForEach(items.filter { library.clips.indices.contains($0.index) }) { row in
                            let clip = library.clips[row.index]
                            Button { model.visit(row.index) } label: {
                                HStack {
                                    Text(row.game).lineLimit(1).frame(width:75,alignment:.leading).help(row.game)
                                    Text(clip.batch.prefix(8) + " · " + clip.range)
                                        .monospacedDigit().frame(width:163,alignment:.leading)
                                    Text(row.action).frame(width:48)
                                    Text(row.issue ?? "可用").foregroundStyle(row.issue == nil ? FS.win : FS.loss)
                                    Spacer()
                                    Image(systemName:"chevron.right").foregroundStyle(FS.textDim)
                                }.padding(8).background(FS.background.opacity(0.6),in:RoundedRectangle(cornerRadius:6))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.id(model.build)
            }
        }.padding(15).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .background(FS.surface,in:RoundedRectangle(cornerRadius:12))
    }
}
