import SwiftUI
import AppKit

struct StatisticsSettings:View {
    @ObservedObject private var hub = IndependentStats.shared
    @State private var reportStatus = ""
    @State private var generating = false
    @AppStorage("stats.draftMode") private var draft = "Arena"
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("数据与统计").font(FSFont.ui(19,weight:.semibold)).foregroundStyle(SC.gold)
                section("客户端与浮窗") {
                    HStack {
                        Text("推荐数据源")
                        Spacer()
                        FSFilterMenu(selection:Binding(get:{hub.choice.rawValue},set:{hub.choice = StatsChoice(rawValue:$0) ?? .auto}),
                                     options:StatsChoice.selectable.map(\.rawValue),width:155)
                    }
                    Text("自动选择优先使用达到公开门槛的自建社区数据，缺少对应模式或职业时回退到本机。原有来源保留导入和自定义设置。这里的选择只影响构筑留牌、战棋选将和竞技场选牌。")
                        .foregroundStyle(SC.dim)
                    HStack {
                        Text(FirestoneAccess.available ? "Firestone · 授权范围内可用" : "Firestone · 待授权，在线统计已关闭").foregroundStyle(SC.gold)
                        Spacer()
                        Link("开发者说明",destination:URL(string:"https://www.firestoneapp.com/docs/developer-resources")!)
                    }
                    Text("Firestone 与自建社区分别展示。社区贡献仅来自本机对局，切换数据源不会开启贡献。").foregroundStyle(SC.dim)
                    HStack {
                        Text("选牌阶段尚未确认模式时")
                        Spacer()
                        FSFilterMenu(selection:Binding(get:{draft == "Arena" ? "普通竞技场" : "地下竞技场"},
                                     set:{draft = $0 == "普通竞技场" ? "Arena" : "Underground"}),
                                     options:["普通竞技场","地下竞技场"],width:155)
                    }
                    Text("只用于初次选牌推荐。对局日志确认模式后自动跟随，不改写历史记录。").foregroundStyle(SC.dim)
                    HStack {
                        Text("自动刷新")
                        FSFilterMenu(selection:Binding(get:{hub.minutes == 0 ? "仅手动" : "\(hub.minutes) 分钟"},
                                     set:{hub.minutes = Int($0.prefix(while:{ $0.isNumber })) ?? 0}),
                                     options:["仅手动","5 分钟","15 分钟","30 分钟","60 分钟"],width:108)
                        Spacer()
                        action(hub.busy ? "刷新中…" : "立即刷新") { hub.reload() }.disabled(hub.busy)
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
            if arena {
                let m = source.arena(id)
                values = [Double(m.offeredCount ?? 0),m.pickRate,m.highWinPickRate,m.winRate,m.drawRate,m.deckImpact]
            } else {
                let m = source.opening(id)
                values = [m.map { Double($0.games) },m?.kept,f.rate(key+"kept"),f.rate(key+"swap"),m?.impact]
            }
            return Row(id:id,name:name,values:values,detail:source.detail(id)+"\n"+source.detail("all"))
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
            Text(arena ? "携带影响为携带胜率与职业胜率之差。六胜档是已达六胜轮次的选取率。" : "影响为留牌与换牌后的胜率差，单位为百分点。缺少任一组时显示横线。")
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
