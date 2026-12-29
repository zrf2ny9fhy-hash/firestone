import SwiftUI

struct ArenaAIOverview: View {
    let report: AIReport
    let summary: ArenaAI.Summary
    var body: some View {
        if summary.demo {
            Label("对照练习 · 两副示例套牌面对相同的三张牌。切换下一题比较推荐变化，示例不计入个人训练。",systemImage:"rectangle.on.rectangle")
                .foregroundStyle(FS.text)
        } else {
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:26) {
                    metric(summary.pool.rawValue,report.policy.build ?? "版本未知")
                    metric("训练 / 留出","\(report.trained) / \(report.test.count)")
                    metric("含选牌前快照","\(summary.snapshotCount) / \(report.test.count)")
                    metric("策略命中","\(report.correct) / \(report.test.count)")
                    metric("偏好命中",report.trained == 0 ? "—" : "\(summary.personalHits) / \(report.test.count)")
                    metric("低费命中","\(report.baseline) / \(report.test.count)")
                    metric("本机指导","\(report.lessons) 次")
                }
                Text("同版本同赛季 \(report.groups) 轮，采用 \(report.trained+report.test.count) / \(report.attempts) 步。命中只表示指导前与历史选择一致。"
                     + (report.trained == 0 ? "仅有一轮，可先练习并手动指导。" : ""))
                    .font(FSFont.ui(12)).foregroundStyle(FS.text)
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
                .background(FS.surface,in:RoundedRectangle(cornerRadius:12))
        }
    }
    private func metric(_ title:String,_ value:String) -> some View {
        VStack(alignment:.leading,spacing:4) {
            Text(title).foregroundStyle(FS.text).font(FSFont.ui(13))
            Text(value).font(FSFont.ui(18,weight:.bold)).monospacedDigit()
        }
    }
}

struct ArenaAIDeckView: View {
    let deck: ArenaAI.Deck?
    @State private var expanded = false

    var body: some View {
        if let d = deck {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:26) {
                    VStack(alignment:.leading,spacing:8) {
                        Text("选牌前  \(d.cards.count) / 30").font(FSFont.ui(16,weight:.bold))
                        Button(expanded ? "收起牌表" : "查看牌表") { expanded.toggle() }
                    }
                    HStack(alignment:.bottom,spacing:7) {
                        ForEach(d.curve.indices,id:\.self) { i in
                            VStack(spacing:3) {
                                Text("\(d.curve[i])").foregroundStyle(d.curve[i] == 0 ? FS.textDim : FS.textBright)
                                RoundedRectangle(cornerRadius:2).fill(d.curve[i] == 0 ? FS.lineStrong : FS.accent)
                                    .frame(width:21,height:max(2,32*CGFloat(d.curve[i])/CGFloat(d.curve.max() ?? 1)))
                                Text(i == 7 ? "7+" : "\(i)").foregroundStyle(FS.text)
                            }
                            .font(FSFont.ui(12,weight:.semibold)).monospacedDigit()
                            .accessibilityLabel("\(i)费\(i == 7 ? "及以上" : "") \(d.curve[i]) 张")
                        }
                    }.help("下方为费用，上方为张数")
                    VStack(alignment:.leading,spacing:7) {
                        Text("前期站场 \(d.early)　 高费 \(d.heavy)")
                        Text("单解 \(d.answers)　 群解 \(d.clears)　 补牌 \(d.resources)")
                    }.foregroundStyle(FS.text).font(FSFont.ui(13))
                        .help("根据本机卡牌标签估算。前期站场统计 1–2 费随从，高费统计 6 费以上。")
                }
                if expanded {
                    let groups = Dictionary(grouping:d.cards,by:{ $0.raw.id })
                    Text(groups.keys.sorted().compactMap { key in
                        guard let cards = groups[key], let card = cards.first else { return nil }
                        return "\(card.cost)费 \(card.raw.name)" + (cards.count == 1 ? "" : " ×\(cards.count)")
                    }.joined(separator:"　")).font(FSFont.ui(13)).foregroundStyle(FS.text)
                        .fixedSize(horizontal:false,vertical:true)
                }
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
                .background(FS.surface,in:RoundedRectangle(cornerRadius:10))
        } else {
            Label("缺少可核验的选牌前快照，仅比较单卡。",systemImage:"info.circle")
                .font(FSFont.ui(13)).foregroundStyle(FS.text)
        }
    }
}

struct ArenaAIOptionView: View {
    let practice: AIPractice
    let index, position: Int
    let selected: Bool
    let hasDeck: Bool
    private func signed(_ value:Int) -> String { value > 0 ? "+\(value)" : "\(value)" }
    private var personal:Bool { practice.policy.arenaPersonal }

    var body: some View {
        let item = practice.options[index]
        if let value = item.arena {
            HStack(spacing:13) {
                Text("\(position+1)").foregroundStyle(FS.text).font(FSFont.ui(14,weight:.bold))
                Text("\(value.cost)").font(FSFont.ui(18,weight:.bold)).foregroundStyle(.white)
                    .frame(width:35,height:35).background(Color(hex:0x395694),in:Circle())
                    .overlay(Circle().stroke(Color(hex:0x8eb4ee),lineWidth:1)).help("法力值消耗")
                VStack(alignment:.leading,spacing:5) {
                    HStack(spacing:9) {
                        Text(item.name).font(FSFont.ui(16,weight:.bold))
                        Text(item.detail).foregroundStyle(FS.text).font(FSFont.ui(12))
                    }
                    Text(practice.policy.explain(practice.options,index:index))
                        .foregroundStyle(position == 0 ? FS.accent : FS.text).font(FSFont.ui(13))
                        .fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:4)
                VStack(alignment:.trailing,spacing:4) {
                    if personal {
                        Text(position == 0 ? "偏好首选" : "偏好第 \(position+1)").foregroundStyle(FS.accent)
                    } else {
                        let tied = value.score == practice.options[practice.order[0]].arena?.score &&
                            practice.options.filter { $0.arena?.score == value.score }.count > 1
                        Text((tied ? "并列  " : position == 0 ? "推荐  " : "") + "\(value.score) 分")
                            .font(FSFont.ui(17,weight:.bold)).foregroundStyle(position == 0 || tied ? FS.accent : FS.textBright)
                    }
                    Text(hasDeck ? "单卡 \(value.base) · 需求 \(signed(value.fit)) · 配合 \(signed(value.support))" : "单卡 \(value.base)")
                        .font(FSFont.ui(12)).foregroundStyle(FS.text)
                }
            }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
                .background(selected ? FS.surfaceRaised : FS.surface,in:RoundedRectangle(cornerRadius:10))
                .overlay(RoundedRectangle(cornerRadius:10).stroke(selected ? FS.accent : position == 0 ? FS.accent.opacity(0.55) : FS.line))
                .contentShape(Rectangle())
                .help(value.text.isEmpty ? item.name : value.text)
        }
    }
}
