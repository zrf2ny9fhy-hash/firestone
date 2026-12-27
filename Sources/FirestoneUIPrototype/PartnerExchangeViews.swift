import SwiftUI
import UniformTypeIdentifiers

struct PartnerRequestSheet:View {
    @State private var site = PartnerSite.guru
    @State private var notice = ""
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            PanelTitle(text:"申请合作授权")
            Picker("选择平台",selection:$site) {
                ForEach(PartnerSite.allCases) { item in Text(item.rawValue).tag(item) }
            }.pickerStyle(.segmented).labelsHidden().onChange(of:site) { _ in notice = "" }
            Text("英文申请草稿含项目链接，不含对局或账号信息。请在官网核实收件人和内容后自行发送。")
                .foregroundStyle(SC.dim).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                Text(site.request).textSelection(.enabled).lineSpacing(3).padding(12)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.background(SC.panel)
            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    notice = NSPasteboard.general.setString(site.request,forType:.string) ? "已复制，尚未发送" : "复制失败"
                } label: { Text("复制申请").partnerButton() }
                Text(notice).foregroundStyle(SC.dim)
                Spacer()
                Link("前往官方联系页 ↗",destination:site.contact).foregroundStyle(SC.gold)
            }
        }.partnerPanel()
    }
}

struct PartnerFileSheet:View {
    @State private var decks = [PartnerDeck]()
    @State private var selected:PartnerDeck?
    @State private var notice = "选择你保存的网页或文本，在本机提取最多 60 套牌。"
    @State private var loading = false

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            PanelTitle(text:"从网页文件导入")
            Text("支持 HSGuru、vS 等网站保存的 HTML 或 TXT。文件需含完整套牌码，最大 4 MB。不会运行网页脚本或上传文件。")
                .fixedSize(horizontal:false,vertical:true).foregroundStyle(SC.dim)
            HStack {
                Button { choose() } label:{ Text("选择文件…").partnerButton() }.disabled(loading)
                Text(notice).fixedSize(horizontal:false,vertical:true)
            }
            ScrollView {
                LazyVStack(spacing:8) {
                    ForEach(Array(decks.enumerated()),id:\.element.code) { number,deck in
                        HStack {
                            VStack(alignment:.leading,spacing:4) {
                                Text("\(number+1) · \(deck.label)")
                                Text(deck.cards.prefix(4).map(\.name).joined(separator:"、")).lineLimit(1).foregroundStyle(SC.dim)
                            }
                            Spacer()
                            Button {
                                selected = deck
                            } label: { Text("预览套牌").partnerButton() }
                        }.padding(10).background(SC.panel)
                    }
                }
            }
        }.partnerPanel()
        .sheet(item:$selected) { PartnerDeckSheet(deck:$0,title:$0.label) }
    }

    private func choose() {
        guard !PartnerAccess.inGame else { notice = PartnerAccess.paused; return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.html,.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loading = true
        decks = []
        notice = "正在提取代码…"
        Task {
            defer { loading = false }
            do {
                decks = try await Task.detached(priority:.utility) { try PartnerDocument.read(url) }.value
                notice = decks.isEmpty ? "未找到完整套牌码，请从网站复制代码。" : "已找到 \(decks.count) 套，预览后可逐套保存。"
            } catch { notice = "请检查文件大小和 UTF-8 编码。" }
        }
    }
}

struct PartnerSubmissionSheet:View {
    @State private var rows = [PartnerSubmission]()
    @State private var selected:PartnerSubmission?
    @State private var authorized = false
    @State private var notice = "正在核对本机记录…"
    private let form = URL(string:"https://hearthstone-decks.net/submit/")!
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            PanelTitle(text:"Hearthstone-Decks · 排位投稿")
            Text("按同一代码近 30 天的天梯胜负和赛后识别排名预检。常规排位投稿需至少 10 场、传说前 500。请核对排名，最终以网站要求为准。")
                .fixedSize(horizontal:false,vertical:true).foregroundStyle(SC.dim)
            if let selected {
                Text(selected.deck.deckName).font(FSFont.ui(15,weight:.semibold)).lineLimit(1)
                ScrollView {
                    Text(selected.copyText ?? "本机记录不足，可自行在官网核实。")
                        .textSelection(.enabled).padding(10).frame(maxWidth:.infinity,alignment:.leading)
                }.background(SC.panel)
                Toggle("我确认这是自己的套牌，战绩无误，并同意网站发布。",isOn:$authorized)
                HStack {
                    Button { self.selected = nil; notice = ""; authorized = false } label:{ Text("返回").partnerButton() }
                    Spacer()
                    Button {
                        guard let text = selected.copyText, authorized else { return }
                        NSPasteboard.general.clearContents()
                        notice = NSPasteboard.general.setString(text,forType:.string) ? "已复制排名、胜负与代码。请在网站自行填写并提交。" : "复制失败"
                    } label:{ Text("复制投稿内容").partnerButton() }
                        .disabled(!authorized).opacity(authorized ? 1 : 0.5)
                }
            } else {
                ScrollView {
                    LazyVStack {
                        ForEach(rows,id:\.deck.id) { row in
                            HStack {
                                VStack(alignment:.leading,spacing:3) {
                                    Text(row.deck.deckName).lineLimit(1)
                                    Text("\(row.wins) 胜 · \(row.losses) 负 · " + (row.bestLegend.map { "传说 #\($0)" } ?? "无赛后传说排名"))
                                        .foregroundStyle(SC.dim)
                                }
                                Spacer()
                                if row.meetsNumbers {
                                    Button { selected = row; notice = "" } label:{ Text("预览投稿").partnerButton() }
                                } else { Text("记录未达标").foregroundStyle(SC.dim) }
                            }.padding(10).background(SC.panel)
                        }
                    }
                }
            }
            Text(notice).foregroundStyle(SC.gold).fixedSize(horizontal:false,vertical:true)
            Link("打开官方投稿页 ↗",destination:form).foregroundStyle(SC.gold)
        }.partnerPanel()
        .task(priority:.utility) {
            guard !PartnerAccess.inGame else { notice = PartnerAccess.paused; return }
            let saved = MyDecksStore.shared.load() ?? []
            let history = LocalHistory.shared.games
            rows = await Task.detached(priority:.utility) { PartnerSubmission.build(saved,history:history) }.value
            notice = rows.isEmpty ? "暂无可核对的标准或狂野套牌。" : "本机只准备投稿内容，不会代你提交。"
        }
    }
}
