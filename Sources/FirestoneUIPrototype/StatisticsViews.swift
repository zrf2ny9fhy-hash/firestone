import SwiftUI
import AppKit

struct StatisticsSettings:View {
    @ObservedObject private var hub = IndependentStats.shared
    @ObservedObject private var analytics = AnalyticsSharing.shared
    @ObservedObject private var training = AnalyticsSharing.training
    @State private var reportStatus = ""
    @State private var generating = false
    @AppStorage("stats.draftMode") private var draft = "Arena"
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("数据与统计").font(FSFont.ui(19,weight:.semibold)).foregroundStyle(SC.gold)
                section("客户端与浮窗") {
                    HStack {
                        Text("统一设置三个模式")
                        Spacer()
                        FSFilterMenu(selection:Binding(get:{hub.choice.rawValue},set:{hub.choice = StatsChoice(rawValue:$0) ?? .auto}),
                                     options:StatsChoice.selectable.map(\.rawValue),width:155)
                    }
                    ForEach(FirestoneAccess.modes,id:\.self) { mode in
                        HStack {
                            Text(mode.title)
                            Spacer()
                            FSFilterMenu(selection:Binding(
                                get:{ hub.overrides[mode]?.rawValue ?? "跟随统一设置" },
                                set:{ hub.select(StatsChoice(rawValue:$0),for:mode) }),
                                options:["跟随统一设置"] + StatsChoice.selectable.map(\.rawValue),width:155)
                        }
                    }
                    Text("自动选择优先使用 Firestone 授权汇总。加载中、无法连接或没有匹配样本时，推荐按模式回退到自建社区或本机。手选 Firestone 时备用来源仅限本机。")
                        .foregroundStyle(SC.dim)
                    Text("更改统一设置会重置三个模式的单独选择。仅本机和自建社区不请求 Firestone，原有来源保留导入和自定义设置。")
                        .foregroundStyle(SC.dim)
                    HStack {
                        let names = FirestoneAccess.modes.filter { hub.uses($0) }.map(\.title)
                        Text(names.isEmpty ? "Firestone · 未启用" : "Firestone · 按需读取 " + names.joined(separator:"、")).foregroundStyle(SC.gold)
                        Spacer()
                        Link("开发者说明",destination:URL(string:"https://www.firestoneapp.com/docs/developer-resources")!)
                    }
                    Text("已获展示许可　构筑套牌与留牌、战棋英雄、竞技场职业、选牌及单卡表现。")
                    Text("未申请，保持关闭　原版排行榜、个人高胜套牌、乱斗和传说卡组包。").foregroundStyle(SC.dim)
                    Text("Firestone 仅用于展示，不参与社区汇总或 AI 训练。未来上游可能收紧 Mac 使用范围。切换数据源不会开启贡献。").foregroundStyle(SC.dim)
                    HStack {
                        Text("选牌阶段尚未确认模式时")
                        Spacer()
                        FSFilterMenu(selection:Binding(get:{draft == "Arena" ? "普通竞技场" : "地下竞技场"},
                                     set:{draft = $0 == "普通竞技场" ? "Arena" : "Underground"}),
                                     options:["普通竞技场","地下竞技场"],width:155)
                    }
                    Text("只用于初次选牌推荐。对局日志确认模式后自动跟随，不改写历史记录。").foregroundStyle(SC.dim)
                    HStack {
                        Text("社区刷新")
                        FSFilterMenu(selection:Binding(get:{hub.minutes == 0 ? "仅手动" : "\(hub.minutes) 分钟"},
                                     set:{hub.minutes = Int($0.prefix(while:{ $0.isNumber })) ?? 0}),
                                     options:["仅手动","5 分钟","15 分钟","30 分钟","60 分钟"],width:108)
                        Spacer()
                        action(hub.busy ? "刷新中…" : "刷新本机和社区") { hub.reload() }.disabled(hub.busy)
                        action("清除社区缓存") { hub.clear() }
                    }
                    if !hub.message.isEmpty { Text(hub.message).foregroundStyle(SC.gold) }
                }
                section("本机对局样本") {
                    HStack(spacing:12) {
                        summary("构筑","deck/","/game")
                        summary("战棋名次","bg/","/place")
                        summary("竞技场","arena/","/game")
                    }
                    Text("最近计算  "+(hub.refreshed?.formatted(date:.numeric,time:.shortened) ?? "—"))
                        .foregroundStyle(SC.dim)
                    HStack {
                        action(generating ? "生成中…" : "生成并打开个人报告") { generate() }.disabled(generating)
                        Text(reportStatus).font(FSFont.ui(11)).foregroundStyle(SC.dim)
                    }
                }
                section("如何判断优选") {
                    Text("竞技场每位候选至少有 5 场，按携带胜率或职业胜率比较，领先 1 个百分点才标注。战棋每位候选至少有 3 场，加入相当于 5 场中间名次的权重后，领先 0.1 名才标注。")
                    Text("汇总覆盖全部历史。悬停统计行可查看各项样本量和更新时间。").foregroundStyle(SC.dim)
                }
                section("社区贡献") {
                    HStack {
                        Text("匿名贡献统计").font(FSFont.ui(13,weight:.semibold))
                        Spacer()
                        Toggle("",isOn:Binding(get:{hub.consent},set:changeConsent))
                            .labelsHidden().toggleStyle(.switch).tint(SC.gold)
                    }
                    Text("默认关闭。开启后会同步本机历史汇总，包括职业、卡牌与英雄 ID、选取和胜负次数、名次分布。不会发送账号、套牌代码、对局 ID、日志或回放。服务通过随机设备凭据替换旧汇总，网络服务可见连接 IP。")
                    Text("同一模式、职业和统计项至少有 3 个贡献标识才公开。同一设备重复同步只更新原记录。关闭后停止提交，已有汇总在最后一次提交 30 天后过期，也可立即删除。私人云端备份独立管理。").foregroundStyle(SC.dim)
                    HStack {
                        action("删除此设备的贡献") {
                            if SettingsWindow.confirm("删除社区贡献？","仅删除本设备在独立统计服务中的汇总，不影响本机与私人备份。") {
                                hub.reload(remove:true)
                            }
                        }.disabled(hub.consent || hub.busy)
                        Text(hub.consent ? "关闭贡献后可删除 · "+hub.sharing : hub.sharing).font(FSFont.ui(11))
                    }
                }
                section("扩展统计贡献") {
                    HStack {
                        Text("按版本、段位和回合贡献汇总").font(FSFont.ui(13,weight:.semibold))
                        Spacer()
                        Toggle("",isOn:Binding(get:{analytics.enabled},set:{ enabled in
                            if !enabled || SettingsWindow.confirm("开启扩展统计贡献？","本机将按下方范围计算并定期提交已有及后续对局的分类计数。服务通过独立随机标识更新本设备的汇总，网络服务可见 IP。不会提交个人逐局记录，关闭后可单独删除。") {
                                analytics.set(enabled)
                            }
                        })).labelsHidden().toggleStyle(.switch).tint(SC.gold).disabled(analytics.busy)
                    }
                    Text("默认关闭，独立于基础贡献和个人备份。范围为最近 60 场构筑或乱斗、40 场战棋、12 轮竞技场。按模式、客户端版本、段位或分数段、职业、对阵、先后手、时长、回合、卡表指纹、单卡、战棋英雄及酒馆等级等计算计数。")
                    Text("不发送昵称、对局编号、完整卡表、日志或逐局明细。跳过云端补回的记录。报表每项至少 3 个贡献标识才显示。最后一次提交 30 天后过期。").foregroundStyle(SC.dim)
                    HStack {
                        action(analytics.enabled ? "立即提交汇总" : "删除扩展贡献") {
                            if analytics.enabled { analytics.send() }
                            else if SettingsWindow.confirm("删除扩展统计贡献？","仅删除本设备的扩展汇总，基础贡献和个人备份不受影响。") {
                                analytics.send(remove:true)
                            }
                        }.disabled(analytics.busy)
                        Text(analytics.busy ? "正在处理…" : analytics.status).font(FSFont.ui(11))
                    }
                }
                section("逐局数据与 AI 训练") {
                    HStack {
                        Text("允许开发者使用逐局样本训练炉石 AI").font(FSFont.ui(13,weight:.semibold))
                        Spacer()
                        Toggle("",isOn:Binding(get:{training.enabled},set:{ enabled in
                            if !enabled || SettingsWindow.confirm("同意贡献逐局数据用于 AI 训练？","开发者可查看和导出本设备已有及后续的逐局记录，包括卡表、职业、分段、对战过程和结果，用于分析和训练炉石 AI。数据通过随机标识关联，仍有被识别的可能。关闭可停止提交，并可单独删除服务端样本。已导出的副本和已训练的模型不会自动撤回。") {
                                training.set(enabled)
                            }
                        })).labelsHidden().toggleStyle(.switch).tint(SC.gold).disabled(training.busy)
                    }
                    Text("默认关闭。与个人云端、汇总贡献独立。贡献最近 60 场构筑或乱斗、40 场战棋、12 轮竞技场，包括留换牌、抽打记录、选将、己方阵容、选牌和结果。跳过云端补回的战绩。")
                    Text("不发送账号昵称、对手名字、原始日志和截图。使用随机贡献编号关联样本，网络服务可见 IP。服务器保留最近一次提交的样本，30 天未更新后过期。删除个人云账号不会删除这份贡献。").foregroundStyle(SC.dim)
                    HStack {
                        action(training.enabled ? "立即提交样本" : "删除本设备训练样本") {
                            if training.enabled { training.send() }
                            else if SettingsWindow.confirm("删除服务端逐局样本？","不影响个人备份和汇总贡献。无法自动删除已经导出的文件或撤回模型训练。") {
                                training.send(remove:true)
                            }
                        }.disabled(training.busy)
                        Text(training.busy ? "正在处理…" : training.status).font(FSFont.ui(11))
                    }
                }
            }.buttonStyle(.plain).lineSpacing(3).fixedSize(horizontal:false,vertical:true).padding(18).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    private func changeConsent(_ value:Bool) {
        if !value || SettingsWindow.confirm("开启匿名贡献？","将现有及后续对局的汇总计数提交到独立社区服务。随机凭据可关联此设备的多次提交，可随时关闭及删除。") {
            hub.setConsent(value)
        }
    }
    private func summary(_ name:String,_ prefix:String,_ suffix:String) -> some View {
        let count = hub.local.rows.filter { $0.key.hasPrefix(prefix) && $0.key.hasSuffix(suffix) }
            .values.reduce(0) { $0 + (suffix == "/place" ? $1.reduce(0,+) : $1[1]) }
        return VStack(alignment:.leading,spacing:4) {
            Text(name).foregroundStyle(SC.dim)
            Text("\(count) 场").font(FSFont.ui(17,weight:.semibold)).foregroundStyle(SC.gold)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(9).background(SC.panel2)
    }
    private func section<Content:View>(_ title:String,@ViewBuilder _ content:()->Content) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(title).foregroundStyle(SC.gold).font(FSFont.ui(14,weight:.semibold))
            content()
        }.frame(maxWidth:.infinity,alignment:.leading).padding(14).background(SC.panel)
    }
    private func action(_ label:String,_ block:@escaping ()->Void) -> some View {
        Button(action:block) {
            Text(label).padding(.horizontal,10).frame(height:26).border(SC.line).foregroundStyle(SC.gold)
        }
    }
    private func generate() {
        guard let script = Bundle.main.url(forResource:"personal_statistics",withExtension:"py") else { reportStatus = "报告工具未安装"; return }
        generating = true
        Task {
            let ok = await Task.detached(priority:.utility) {
                let process = Process()
                let paths = ["/Library/Frameworks/Python.framework/Versions/Current/bin/python3","/opt/homebrew/bin/python3","/usr/local/bin/python3"]
                let path = paths.first(where:FileManager.default.isExecutableFile(atPath:)) ?? "/usr/bin/python3"
                process.executableURL = URL(fileURLWithPath:path)
                process.arguments = ["-I","-B",script.path]
                process.standardOutput = FileHandle.nullDevice
                do { try process.run(); process.waitUntilExit(); return process.terminationStatus == 0 }
                catch { return false }
            }.value
            let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Firestone Personal Statistics/个人统计.md")
            reportStatus = ok && NSWorkspace.shared.open(file) ? "仅保存在本机" : "请检查本机记录及 Python 3.9+"
            generating = false
        }
    }
}

struct SharedCardTable:View {
    let arena:Bool
    @ObservedObject var hub = IndependentStats.shared
    @State private var mode = ""
    @State private var hero = ""
    @State private var query = ""
    @State private var sort = 0
    @State private var descending = true
    private var modes:[String] { arena ? ["Underground","Arena"] : ["Standard","Wild","Twist"] }
    private var currentMode:String { modes.contains(mode) ? mode : modes[0] }
    private var base:String { (arena ? "arena/" : "deck/")+currentMode+"/" }
    private var currentHero:String {
        if !hero.isEmpty { return hero }
        return StatFrame.classes.sorted().max { hub.slice(base+$0+"/").games < hub.slice(base+$1+"/").games } ?? "mage"
    }
    private var titles:[String] {
        arena ? ["提供","选取率","六胜档","携带胜率","抽到胜率","携带影响"] : ["起手","留牌率","留后胜率","换后胜率","影响"]
    }
    private struct Row:Identifiable {
        let id:String, name:String, values:[Double?], detail:String
    }
    private func rows(_ source:StatSlice) -> [Row] {
        let f = source.frame
        return source.ids.compactMap { id -> Row? in
            let name = OfficialCardCatalog.shared.name(id) ?? id
            guard query.isEmpty || name.localizedCaseInsensitiveContains(query) || id.localizedCaseInsensitiveContains(query) else { return nil }
            let key = source.prefix+id+"/"
            let values:[Double?]
            var evidence:String?
            if arena {
                let m = source.arena(id)
                evidence = m.evidence
                values = [Double(m.offeredCount ?? 0),m.pickRate,m.highWinPickRate,m.winRate,m.drawRate,m.deckImpact]
            } else {
                let m = source.opening(id)
                values = [m.map { Double($0.games) },m?.kept,f.rate(key+"kept"),f.rate(key+"swap"),m?.impact]
            }
            return Row(id:id,name:name,values:values,detail:evidence ?? (source.detail(id)+"\n"+source.detail("all")))
        }.sorted { a,b in
            let x = a.values[sort], y = b.values[sort]
            if x == y { return a.name < b.name }
            guard let x, let y else { return x != nil }
            return descending ? x > y : x < y
        }
    }
    var body:some View {
        let source = hub.slice(base+currentHero+"/")
        let data = rows(source)
        VStack(alignment:.leading,spacing:11) {
            HStack {
                FSFilterMenu(selection:Binding(get:{currentMode},set:{mode = $0; hero = ""}),options:modes,width:145)
                FSFilterMenu(selection:Binding(get:{arenaClassZh(currentHero)},set:{ value in
                    hero = StatFrame.classes.first(where:{arenaClassZh($0) == value}) ?? ""
                }),options:StatFrame.classes.map(arenaClassZh).sorted(),width:130)
                TextField("搜索卡牌",text:$query).textFieldStyle(.roundedBorder).frame(width:160)
                Spacer()
                Button { hub.reload() } label:{ Image(systemName:"arrow.clockwise") }.disabled(hub.busy)
            }
            Text("\(source.label) · \(source.games) 场 · \(data.count) 张卡").foregroundStyle(FS.accent)
            Text(arena ? "携带影响为携带胜率减去同模式同职业的完整牌表胜率（百分点）。携带不足 5 局或无对照局时隐藏。六胜档为六胜及以上轮次的选取率。" : "影响为留牌与换牌后的胜率差，单位为百分点。缺少任一组时显示横线。")
                .foregroundStyle(FS.textDim)
            HStack {
                Text("卡牌").frame(maxWidth:.infinity,alignment:.leading)
                ForEach(titles.indices,id:\.self) { i in
                    Button(titles[i]+(sort == i ? (descending ? " ↓" : " ↑") : "")) {
                        if sort == i { descending.toggle() } else { sort = i; descending = true }
                    }.frame(width:79,alignment:.trailing)
                }
            }.padding(.horizontal,12).foregroundStyle(FS.accent)
            ScrollView {
                LazyVStack(spacing:2) {
                    if data.isEmpty { Text("当前来源暂无对应样本").padding(.top,36) }
                    ForEach(data) { row in
                        HStack {
                            Text(row.name).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                            ForEach(row.values.indices,id:\.self) { i in
                                Text(row.values[i].map { String(format:i == 0 ? "%.0f" : i == titles.count-1 ? "%+.1f" : "%.1f%%",$0) } ?? "—")
                                    .frame(width:79,alignment:.trailing)
                            }
                        }.padding(.horizontal,12).frame(height:33).background(FS.surface.opacity(0.55)).help(row.detail)
                    }
                }
            }
        }.font(FSFont.ui(13)).monospacedDigit().buttonStyle(.plain).foregroundStyle(FS.textBright)
    }
}
