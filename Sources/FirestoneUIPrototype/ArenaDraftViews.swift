import SwiftUI

private let arenaBlue = Color(hex:0x9FB6D7)
private let arenaGreen = Color(hex:0x62FF30)
private let arenaRed = Color(hex:0xFF3434)

enum ArenaMetricColor {
    // A mid-point of -1 pp leaves small negatives amber and large ones red.
    private static func warning(_ strength:Double) -> Color {
        Color(red:1,green:(220-168*strength)/255,blue:(35+17*strength)/255)
    }
    static func rate(_ value:Double?) -> Color {
        guard let value = ArenaMetrics.percent(value) else { return arenaBlue }
        return value >= 50 ? arenaGreen : warning(1-value/50)
    }
    static func impact(_ value:Double?) -> Color {
        guard let value else { return arenaBlue }
        if value > 0 { return arenaGreen }
        return warning(1-1/(1-value))
    }
}

extension ArenaMetrics {
    var shortSource:String { sourceInfo?.components(separatedBy:" · ").first ?? "本机 / 导入" }
    var draftPick:Double? { highWinPickRate ?? pickRate }
    var draftHelp:String {
        let counts = [("提供",offeredCount),("六胜档提供",sixCount),("对局",games),("抽到",drawn)]
            .compactMap { label,n in n.map { "\(label) \($0)" } }.joined(separator:" · ")
        return [evidence ?? sourceInfo ?? shortSource,counts].filter { !$0.isEmpty }.joined(separator:"\n")
    }
}

enum DraftStyle {
    static let ink = Color(hex:0xF2E4DC)
    static let gold = Color(hex:0xFFC45E)
    static let surface = Color(hex:0x160A08).opacity(0.97)
    static let rule = Color(hex:0xECDAD4).opacity(0.23)
    static func percent(_ n:Double?) -> String { n.map { String(format:"%.1f%%",$0) } ?? "–" }
    static func delta(_ n:Double?) -> String { n.map { String(format:abs($0) < 0.005 ? "%.2f" : "%+.2f",abs($0) < 0.005 ? 0 : $0) } ?? "–" }
    static func color(_ value:Double?,rate:Bool = false) -> Color {
        guard let value else { return ink.opacity(0.65) }
        let n = rate ? (value-50)/10 : value
        switch n {
        case ..<(-1): return Color(hex:0xFF7481)
        case ..<(-0.5): return Color(hex:0xFF936E)
        case ...0: return gold
        case ..<0.25: return Color(hex:0xB4E766)
        case ..<1: return Color(hex:0x76EF63)
        default: return Color(hex:0x51D8B0)
        }
    }
}

private struct DraftSurface:ViewModifier {
    func body(content:Content) -> some View {
        content.foregroundStyle(DraftStyle.ink).lineLimit(1).minimumScaleFactor(0.75)
            .background(DraftStyle.surface,in:RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(DraftStyle.rule,lineWidth:0.6))
    }
}

struct ArenaMetricPanel:View {
    let metrics:ArenaMetrics
    let stage:ArenaStage
    var recommended = false
    private func cell(_ title:String,_ n:Double?,rate:Bool) -> some View {
        VStack(spacing:0) {
            Text(title).font(FSFont.ui(8))
            Text(rate ? DraftStyle.percent(n) : DraftStyle.delta(n))
                .font(FSFont.ui(9,weight:.bold)).foregroundStyle(DraftStyle.color(n,rate:rate))
        }.frame(maxWidth:.infinity)
    }
    var body:some View {
        let impact = stage == .package ? (metrics.impact ?? metrics.deckImpact) : metrics.displayedImpact
        let useRate = impact == nil && metrics.winRate != nil && metrics.evidence == nil
        let legacy = metrics.sourceInfo == nil && metrics.highWinPickRate == nil && metrics.pr6 != nil
        let single = stage == .package
        VStack(spacing:0) {
            if !single {
                HStack(spacing:7) {
                    Text(useRate ? "携带胜率" : "对套牌影响").font(FSFont.ui(9,weight:.semibold))
                    Text(useRate ? DraftStyle.percent(metrics.winRate) : DraftStyle.delta(impact))
                        .font(FSFont.ui(14,weight:.bold))
                        .foregroundStyle(useRate ? DraftStyle.gold : DraftStyle.color(impact))
                }.frame(maxHeight:.infinity)
                Rectangle().fill(DraftStyle.rule).frame(height:0.6)
            }
            HStack(spacing:0) {
                if single {
                    cell(useRate ? "携带胜率" : "对套牌影响",useRate ? metrics.winRate : impact,rate:useRate)
                    Rectangle().fill(DraftStyle.rule).frame(width:1)
                }
                cell("抽到影响",metrics.drawnImpact,rate:false)
                Rectangle().fill(DraftStyle.rule).frame(width:1)
                cell("选取率",metrics.pickRate,rate:true)
                Rectangle().fill(DraftStyle.rule).frame(width:1)
                cell(legacy ? "六胜率" : "6+胜选取率",legacy ? metrics.pr6 : metrics.highWinPickRate,rate:true)
            }.frame(height:21).padding(.vertical,4)
        }.padding(.horizontal,8).frame(maxWidth:.infinity,maxHeight:.infinity).modifier(DraftSurface())
        .accessibilityHint(recommended ? "同来源中携带胜率最高" : "").help(metrics.draftHelp)
    }
}

private struct DraftHeroBar:View {
    let metric:ArenaMetrics
    let compact:Bool
    let detail:Bool
    private var grade:some View {
        let g = metric.heroGrade ?? "–"
        return Text(g).font(FSFont.ui(10,weight:.bold)).foregroundStyle(DraftStyle.surface)
            .frame(width:15,height:15).background(Color(hex:["S":0xF5A6CC,"A":0x93DAFF,"B":0xBDE6C8,"C":0xFFBF5D,"D":0xFF9D76,"E":0xE08C88][g] ?? 0xA9A09D),in:RoundedRectangle(cornerRadius:3))
    }
    var body:some View {
        HStack(spacing:0) {
            HStack(spacing:6) {
                Text(compact ? "等级" : "英雄\n强度").lineLimit(2)
                grade
            }.frame(maxWidth:.infinity)
            Rectangle().fill(DraftStyle.rule).frame(width:1)
            let fallback = metric.winRate == nil && metric.pickRate != nil
            let rate = DraftStyle.percent(fallback ? metric.pickRate : metric.winRate)
            if compact {
                HStack(spacing:4) { Text(fallback ? "选取率" : "胜率"); Text(rate).foregroundStyle(DraftStyle.gold) }.frame(width:67)
            } else {
                VStack(alignment:.leading,spacing:1) {
                    Text(fallback ? "英雄选取率" : "英雄胜率")
                    Text(rate).foregroundStyle(DraftStyle.gold)
                }.frame(width:67)
            }
            Rectangle().fill(DraftStyle.rule).frame(width:1)
            Image(systemName:"questionmark.circle").font(.system(size:12)).frame(width:27)
        }.font(FSFont.ui(9,weight:.semibold)).padding(.vertical,6).modifier(DraftSurface())
        .overlay(alignment:.bottom) {
            if detail {
                VStack(alignment:.leading,spacing:4) {
                    Text(metric.shortSource + " · 职业统计").foregroundStyle(DraftStyle.gold)
                    Text("等级按同一来源各职业的胜率估算，样本不足时显示横线。")
                    if metric.pickRate != nil { Text("选取率 " + DraftStyle.percent(metric.pickRate)) }
                    if let six = metric.pr6 { Text("六胜率 " + DraftStyle.percent(six)) }
                    Text(metric.draftHelp)
                }.font(FSFont.ui(10)).padding(9).frame(width:224,alignment:.leading)
                    .lineLimit(nil).modifier(DraftSurface()).fixedSize(horizontal:false,vertical:true)
                    .offset(y:compact ? -33 : -44)
            }
        }
    }
}

struct ArenaMetricLayer: View, Equatable {
    let scan:ArenaScan
    let values:[ArenaMetrics]
    var metricScale:CGFloat = 1
    static func best(_ options:[ArenaMetrics]) -> Int? {
        // Only compare complete offers from one population, with at least five observations each.
        guard options.count >= 2, options.allSatisfy({ ($0.games ?? 0) >= 5 && $0.winRate != nil && $0.sourceInfo != nil }),
              Set(options.compactMap { $0.sourceInfo?.components(separatedBy:" · ").first }).count == 1 else { return nil }
        let order = options.indices.sorted { options[$0].winRate! > options[$1].winRate! }
        return options[order[0]].winRate! - options[order[1]].winRate! >= 1 ? order[0] : nil
    }
    var chosenHero:ArenaMetrics?
    var hover:Int?
    var showHeroBar = true
    static func offer(_ scan:ArenaScan,choices:[String]) -> [String?] {
        if [.pick,.legendary,.redraft].contains(scan.stage), choices.count == 3 { return choices.map(Optional.some) }
        return scan.ids
    }
    init(scan:ArenaScan,stats:ArenaStatsFile,run:DraftRun,choices:[String]) {
        self.scan = scan
        let hero = scan.stage == .hero
        values = Self.offer(scan,choices:choices).map { id in
            guard let id else { return ArenaMetrics() }
            return hero ? stats.heroMetrics(id) : stats.metrics(id,run:run)
        }
        if !hero && scan.stage != .package && !run.heroClass.isEmpty && run.heroClass != "Unknown" {
            chosenHero = stats.heroMetrics(run.heroClass)
        }
    }
    func bar(in size:CGSize) -> CGRect {
        let w = min(size.height*0.17,size.width*0.23)*min(1.6,metricScale)
        return CGRect(x:size.width/2-size.height*0.285-w/2,y:size.height*0.928-w*0.093,width:w,height:w*0.186)
    }
    func rect(_ i:Int,in size:CGSize) -> CGRect {
        let hero = scan.stage == .hero, package = scan.stage == .package
        let gap = scan.spacing*(package ? size.height : size.width)
        let w = package ? min(size.width*0.37,gap*4.85*min(1.12,metricScale)) :
            gap*min(0.96,metricScale*(hero ? 0.61 : 0.77))
        let h = package ? min(gap*0.92,w*0.17) : w*(hero ? 0.19 : 0.326)
        let p = scan.anchors[i]
        let x = min(size.width-w,max(0,p.x*size.width-w/2))
        let y = min(size.height-h,max(0,p.y*size.height-h/2))
        return CGRect(x:x,y:y,width:w,height:h)
    }
    @MainActor mutating func track(_ point:CGPoint,size:CGSize) {
        hover = nil
        if showHeroBar && chosenHero != nil && bar(in:size).contains(point) { hover = -1 }
        for i in scan.anchors.indices {
            let r = rect(i,in:size)
            let d = OverlayPosition.shared.delta("arena.\(scan.stage).\(i)",in:size)
            if r.offsetBy(dx:d.x,dy:d.y).contains(point) { hover = i }
        }
    }
    var body:some View {
        GeometryReader { geo in
            let hero = scan.stage == .hero
            let best = scan.stage == .package ? nil : Self.best(values)
            ForEach(scan.anchors.indices,id:\.self) { i in
                let r = rect(i,in:geo.size)
                let design:CGFloat = hero ? 156 : scan.stage == .package ? 228 : 184
                let scale = max(0.01,r.width/design)
                Group {
                    if hero {
                        DraftHeroBar(metric:values[i],compact:true,detail:hover == i)
                    } else {
                        ArenaMetricPanel(metrics:values[i],stage:scan.stage,recommended:best == i)
                            .overlay(alignment:.bottom) {
                                if hover == i {
                                    Text(values[i].draftHelp).font(FSFont.ui(10)).padding(6)
                                        .frame(width:190).lineLimit(nil).modifier(DraftSurface())
                                        .fixedSize(horizontal:false,vertical:true).offset(y:-r.height/scale-4)
                                }
                            }
                    }
                }.frame(width:design,height:r.height/scale)
                    .scaleEffect(scale).frame(width:r.width,height:r.height)
                    .hudMarker("arena.\(scan.stage).\(i)",x:r.midX,y:r.midY,in:geo.size)
                // A single source label below the stack cannot overlap a
                // following row. Per-card attribution remains in the tooltip.
                if scan.stage == .package ? i == scan.anchors.count-1 : (hero ? i == 1 : chosenHero == nil || !showHeroBar) {
                    let source = scan.stage == .package || hero ? Set(values.map(\.shortSource)).sorted().joined(separator:" / ") : values[i].shortSource
                    Text(source).font(FSFont.ui(9)).padding(.horizontal,5)
                        .modifier(DraftSurface()).scaleEffect(scale)
                        .position(x:r.midX,y:r.maxY+8*scale)
                }
            }
            if let chosenHero,showHeroBar {
                let r = bar(in:geo.size)
                let source = chosenHero.shortSource
                HStack(spacing:6) {
                    DraftHeroBar(metric:chosenHero,compact:true,detail:hover == -1).frame(width:156,height:29)
                    Text(source).font(FSFont.ui(9)).padding(4).modifier(DraftSurface())
                }.fixedSize().frame(width:156,height:29,alignment:.leading)
                    .scaleEffect(r.width/156).position(x:r.midX,y:r.midY)
            }
        }
    }
}

func arenaClassZh(_ raw:String) -> String {
    switch raw.uppercased().replacingOccurrences(of:" ",with:"") {
    case "DEATHKNIGHT": return "死亡骑士"
    case "DEMONHUNTER": return "恶魔猎手"
    case "DRUID": return "德鲁伊"
    case "HUNTER": return "猎人"
    case "MAGE": return "法师"
    case "PALADIN": return "圣骑士"
    case "PRIEST": return "牧师"
    case "ROGUE": return "潜行者"
    case "SHAMAN": return "萨满祭司"
    case "WARLOCK": return "术士"
    case "WARRIOR": return "战士"
    case "UNKNOWN","": return "未知职业"
    default: return refClassLabel(raw)
    }
}

struct ArenaOpeningPanel:View {
    let metrics:ArenaMetrics
    var body:some View {
        VStack(spacing:3) {
            HStack(spacing:0) {
                cell("留牌率",metrics.keptPct)
                Rectangle().fill(DraftStyle.rule).frame(width:1,height:24)
                cell("起手胜率",metrics.mulliganWR)
            }
            Text(metrics.shortSource).font(FSFont.ui(9))
        }.padding(5).modifier(DraftSurface()).help(metrics.draftHelp)
    }
    private func cell(_ title:String,_ value:Double?) -> some View {
        VStack(spacing:2) {
            Text(title).font(FSFont.ui(10))
            Text(DraftStyle.percent(value)).font(FSFont.ui(12,weight:.bold))
                .foregroundStyle(DraftStyle.color(value,rate:true))
        }.frame(maxWidth:.infinity)
    }
}

struct ArenaDeckPanel:View {
    let run:DraftRun
    let stats:ArenaStatsFile
    let catalog:[String:RefCard]
    var mulligan = false
    var options:[String?] = []
    var leaders:[String] = []
    var verifyingOpening = false
    var pickColumn:Bool? = nil
    var impactColumn:Bool? = nil
    var editingCount:Int?
    var ready = false
    var header:String {
        if let editingCount { return "编辑 \(editingCount)/30 · 牌池 \(run.cards.count)" }
        if verifyingOpening || run.awaitingDeckConfirmation { return "等待核对套牌" }
        if mulligan { return "起手换牌 · " + arenaClassZh(run.heroClass) }
        if run.cards.count > 30 { return "补选牌池 · \(run.cards.count) 张" }
        return "选牌 · \(run.cards.count) / 30"
    }
    private var pick:Bool { pickColumn ?? mulligan }
    private var impact:Bool { impactColumn ?? mulligan }
    private var columns:[Int] { [0,1,2].filter { $0 == 1 || ($0 == 0 ? pick : impact) } }
    @State private var selectedColumn:Int?
    private var sort:Int {
        get { selectedColumn ?? (mulligan ? 2 : 1) }
        nonmutating set { selectedColumn = newValue }
    }
    @State private var direction:Bool?
    private var ascending:Bool {
        get { direction ?? !mulligan }
        nonmutating set { direction = newValue }
    }
    private var ids:[String] {
        let counts = run.counts
        let column = columns.contains(sort) ? sort : 1
        let up = !columns.contains(sort) || ascending
        func number(_ id:String) -> Double? {
            if column == 1 { return catalog[id]?.cost.map(Double.init) }
            let metric = stats.metrics(id,run:run)
            if mulligan { return column == 0 ? metric.keptPct : metric.mulliganWR }
            return column == 0 ? metric.draftPick : metric.displayedImpact
        }
        return counts.keys.sorted { a,b in
            let x = number(a), y = number(b)
            if let x,let y,x != y { return up ? x < y : x > y }
            if (x == nil) != (y == nil) { return x != nil }
            return (catalog[a]?.cost ?? 0,OfficialCardCatalog.shared.name(a) ?? catalog[a]?.name ?? a,a) < (catalog[b]?.cost ?? 0,OfficialCardCatalog.shared.name(b) ?? catalog[b]?.name ?? b,b)
        }
    }
    private func draftRow(_ id:String,count:Int,height:CGFloat,companion:Bool = false) -> some View {
        let card = catalog[id]
        let m = stats.metrics(id,run:run)
        let rate = mulligan ? m.keptPct : m.draftPick
        let value = mulligan ? m.mulliganWR : m.displayedImpact
        return HStack(spacing:0) {
            if pick {
                Text(ready && rate == nil ? "" : DraftStyle.percent(rate)).foregroundStyle(DraftStyle.color(rate,rate:true))
                    .frame(width:41,alignment:.trailing).padding(.trailing,4)
            }
            FirestoneDeckCardRow(artID:id,cost:card?.cost ?? 0,name:OfficialCardCatalog.shared.name(id) ?? card?.name ?? id,
                count:count,isLegendary:card?.rarity?.uppercased() == "LEGENDARY" && count == 1,
                rarity:card?.rarity,height:height,compactArena:true)
                .padding(.leading,companion ? 11 : 0)
            if impact {
                Text(mulligan ? DraftStyle.percent(value) : DraftStyle.delta(value)).foregroundStyle(DraftStyle.color(value,rate:mulligan)).frame(width:42)
            }
        }.frame(height:height).help(m.draftHelp + (pick && !mulligan ? "\n选取率列优先显示 6+ 胜选取率，缺失时显示整体选取率。" : ""))
    }
    var body:some View {
        GeometryReader { geo in
            let counts = run.counts
            let list = ids
            let top:CGFloat = options.isEmpty ? 0 : CGFloat(options.count)*22 + 32
            let rowHeight = min(21,max(13,(geo.size.height-51-top)/CGFloat(max(1,list.count))-1))
            VStack(spacing:0) {
                HStack(spacing:3) {
                    Text(header).help(stats.heroMetrics(run.heroClass).sourceInfo ?? stats.heroMetrics(run.heroClass).shortSource)
                    Spacer(minLength:0)
                    if !ready, !mulligan,let score = stats.score(run) {
                        Text(String(format:"☆ %.1f",score)).foregroundStyle(DraftStyle.gold).help("套牌评分")
                    }
                    if !ready { Text(stats.heroMetrics(run.heroClass).shortSource).font(FSFont.ui(8)) }
                }.padding(.horizontal,ready ? 4 : 8).frame(height:ready ? 23 : 18)
                Rectangle().fill(DraftStyle.rule).frame(height:0.5)
                if !options.isEmpty {
                    Text("当前选项").foregroundStyle(DraftStyle.gold).frame(maxWidth:.infinity,alignment:.leading).padding(.leading,8).frame(height:22)
                    VStack(spacing:1) {
                        ForEach(options.indices,id:\.self) { index in
                            if let id = options[index] {
                                draftRow(id,count:1,height:21,companion:!leaders.isEmpty && !leaders.contains(id))
                            } else {
                                Text("待识别").foregroundStyle(.secondary).frame(height:21)
                            }
                        }
                    }
                    Rectangle().fill(DraftStyle.rule).frame(height:0.6).padding(.top,8)
                }
                HStack(spacing:0) {
                    ForEach(columns,id:\.self) { i in
                        Button {
                            ascending = sort == i ? !ascending : i == 1
                            sort = i
                        } label: {
                            HStack(spacing:2) {
                                Text((mulligan ? ["留牌率","卡牌","起手胜率"] : ["选取率",options.isEmpty ? "卡牌" : "你的套牌","影响"])[i])
                                if sort == i {
                                    Image(systemName:ascending ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                                        .font(.system(size:6)).foregroundStyle(DraftStyle.gold)
                                }
                            }.frame(width:i == 1 ? nil : i == 0 ? 45 : 42)
                                .frame(maxWidth:i == 1 ? .infinity : nil).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.frame(height:23)
                ScrollView(showsIndicators:false) {
                    VStack(spacing:1) {
                        ForEach(list,id:\.self) { id in draftRow(id,count:counts[id] ?? 1,height:rowHeight) }
                    }
                }
            }.padding(.horizontal,5).frame(width:geo.size.width,height:geo.size.height,alignment:.top)
                .font(FSFont.ui(10,weight:.semibold)).modifier(DraftSurface())
        }
    }
}

struct ArenaRecapSummary {
    static let groups = [12...12,11...11,10...10,9...9,6...8,3...5,0...2]
    let runs:[DraftRun]
    let completed:[DraftRun]
    var average:String {
        guard !completed.isEmpty else { return "–" }
        return String(format:"%.2f",Double(completed.map(\.wins).reduce(0,+))/Double(completed.count))
    }
    init(book:DraftBook,allTime:Bool) {
        runs = book.runs.filter { (allTime || $0.season == book.season) && ($0.hasScore || !$0.cards.isEmpty) }
        completed = runs.filter { $0.finished || ($0.id != book.active && $0.hasScore) }
    }
}

struct ArenaRecap:View {
    var inGame = false
    let book:DraftBook
    let catalog:[String:RefCard]
    let close:()->Void
    @State private var allTime = false
    private func badge(_ w:Int) -> some View {
        ArenaWinsMedal(wins:w,size:21)
    }
    private func portrait(_ run:DraftRun) -> some View {
        Group {
            if let image = HeroPortraitStore.image(run.heroClass) { Image(nsImage:image).resizable().scaledToFill() }
            else { Text("?") }
        }.frame(width:19,height:19).clipShape(Circle()).help(arenaClassZh(run.heroClass))
    }
    private func history(_ run:DraftRun) -> some View {
        HStack(spacing:5) {
            badge(run.wins).overlay(alignment:.bottomTrailing) { ArenaEmblem(underground:run.mode == "Underground",size:12).offset(x:3,y:2) }
            HStack(spacing:1) {
                if !run.hasScore { Text("–") }
                else {
                    Text("\(run.wins)").foregroundStyle(arenaGreen)
                    Text("-")
                    Text("\(run.losses)").foregroundStyle(arenaRed)
                }
            }.frame(width:30)
            portrait(run)
            if let first = run.first {
                BGRoundArt(size: 19) { CardArtView(cardID: first, height: 19) }.help(OfficialCardCatalog.shared.name(first) ?? catalog[first]?.name ?? first)
            } else { Text("–").frame(width:19) }
            Text("☆ " + (run.score.map { String(format:"%.1f",$0) } ?? "–")).foregroundStyle(DraftStyle.gold).frame(width:46)
        }.frame(height:26)
    }
    var body:some View {
        let summary = ArenaRecapSummary(book:book,allTime:allTime)
        let prefs = SettingsCenterBackend.shared
        VStack(spacing:4) {
            Text("赛季回顾").font(FSFont.ui(12,weight:.semibold))
                .frame(maxWidth:.infinity).frame(height:20).overlay(alignment:.trailing) {
                    Button(action:close) {
                        Image(systemName:"xmark").frame(width:20,height:20).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("关闭赛季回顾").accessibilityLabel("关闭赛季回顾")
                }.padding(.bottom,5)
            HStack(spacing:0) {
                VStack(spacing:2) {
                    Text("\(summary.completed.count)").font(FSFont.ui(16,weight:.bold))
                    Text("已结束轮次")
                }.frame(maxWidth:.infinity)
                VStack(spacing:2) {
                    Text(summary.average).font(FSFont.ui(16,weight:.bold))
                    Text("平均胜场")
                }.frame(maxWidth:.infinity)
            }.monospacedDigit()
            Button { allTime.toggle() } label: {
                HStack(spacing:4) {
                    Text(allTime ? "全部赛季" : "本赛季").underline()
                    Image(systemName:"arrow.left.arrow.right").font(.system(size:9))
                }.frame(height:19).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(DraftStyle.gold).frame(maxWidth:.infinity,alignment:.leading)
                .help(allTime ? "切换到本赛季" : "查看全部赛季")
            if prefs.flag(inGame ? "arenaSessionWidgetShowGroupInGame" : "arenaSessionWidgetShowGroup",!inGame) {
                ForEach(ArenaRecapSummary.groups,id:\.lowerBound) { group in
                    let matches = summary.completed.filter { group.contains($0.wins) }
                    HStack(spacing:5) {
                        badge(group.lowerBound)
                        Text(group.lowerBound == group.upperBound ? "\(group.lowerBound) 胜" : "\(group.lowerBound)–\(group.upperBound) 胜")
                            .frame(width:38)
                        Text("\(matches.count)").foregroundStyle(DraftStyle.gold).frame(width:26)
                            .accessibilityLabel("\(matches.count) 轮")
                        ForEach(matches.prefix(3)) { r in portrait(r) }
                        Spacer(minLength:0)
                    }.monospacedDigit().frame(height:28)
                }
            }
            if prefs.flag(inGame ? "arenaSessionWidgetShowMatchesInGame" : "arenaSessionWidgetShowMatches",!inGame), !summary.runs.isEmpty {
                Rectangle().fill(DraftStyle.rule).frame(height:0.6).padding(.vertical,4)
                ScrollView(showsIndicators:false) {
                    VStack(spacing:3) {
                        ForEach(summary.runs.prefix(max(1,Int(prefs.amount("arenaSessionWidgetNumberOfMatchesToShow",100))))) { run in history(run) }
                    }
                }
            }
        }.font(FSFont.ui(11))
            .padding(7).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .modifier(DraftSurface())
    }
}
