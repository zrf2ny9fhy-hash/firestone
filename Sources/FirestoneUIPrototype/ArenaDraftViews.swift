import SwiftUI

private let arenaBlue = Color(hex:0x9FB6D7)
private let arenaGold = Color(hex:0xFFB635)
private let arenaGreen = Color(hex:0x62FF30)
private let arenaRed = Color(hex:0xFF3434)
private let arenaDark = Color(hex:0x101530)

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

struct ArenaMetricPanel: View {
    let metrics:ArenaMetrics
    let stage:ArenaStage
    var recommended = false
    private var sampleText:String {
        func count(_ value:Int?) -> String { value.map(String.init) ?? "—" }
        if stage == .hero, metrics.sourceInfo?.hasPrefix("Firestone") == true { return "对局 "+count(metrics.games) }
        let offered = "提供 "+count(metrics.offeredCount)
        if stage == .hero { return offered+" · 对局 "+count(metrics.games) }
        return offered+" · 携带 "+count(metrics.games)+" · 抽到 "+count(metrics.drawn)+" · 六胜档 "+count(metrics.sixCount)
    }
    private var singleRow:Bool { stage == .hero || stage == .pick }
    var body: some View {
        Group {
            if let source = metrics.sourceInfo {
                VStack(spacing:0) {
                    if stage == .hero {
                        if source.hasPrefix("Firestone") { row([("职业胜率",metrics.winRate,true)]) }
                        else { row([("选取率",metrics.pickRate,true),("职业胜率",metrics.winRate,true)]) }
                    } else if source.hasPrefix("Firestone") && metrics.deckImpact == nil {
                        row([("携带胜率",metrics.winRate,true),("选取率",metrics.pickRate,true),("六胜档",metrics.highWinPickRate,true)])
                    } else if stage == .pick {
                        row([("携带影响",metrics.deckImpact,false),("选取率",metrics.pickRate,true),("六胜档",metrics.highWinPickRate,true)])
                    } else {
                        row([("抽到影响",metrics.drawnImpact,false),("携带影响",metrics.deckImpact,false)])
                        row([("选取率",metrics.pickRate,true),("六胜档",metrics.highWinPickRate,true)])
                    }
                    VStack(spacing:0) {
                        Text(source)
                        Text(sampleText)
                    }.font(FSFont.ui(9)).foregroundStyle(arenaBlue).lineLimit(1).minimumScaleFactor(0.72)
                        .padding(.horizontal,4).padding(.bottom,2)
                }.help(metrics.evidence ?? source)
            } else if stage == .hero {
                row([("选取率",metrics.pickRate,true),("六胜率",metrics.pr6,true)])
            } else if stage == .pick {
                row([("影响",metrics.displayedImpact,false),("选取率",metrics.pickRate,true),("六胜率",metrics.pr6,true)])
            } else if stage == .redraft {
                VStack(spacing:0) {
                    row([("抽到影响",metrics.drawnImpact,false),("携带影响",metrics.deckImpact,false)])
                    Rectangle().fill(arenaBlue.opacity(0.55)).frame(height:0.7)
                    row([("选取率",metrics.pickRate,true),("六胜率",metrics.pr6,true)])
                }
            } else {
                row([("抽到影响",metrics.drawnImpact,false),("携带影响",metrics.deckImpact,false),
                     ("选取率",metrics.pickRate,true),("六胜率",metrics.pr6,true)])
            }
        }.background(arenaDark,in:RoundedRectangle(cornerRadius:singleRow ? 11 : 8))
         .overlay { if recommended { RoundedRectangle(cornerRadius:10).strokeBorder(arenaGold,lineWidth:2) } }
         .overlay(alignment:.topTrailing) {
             if recommended { Text("优选").font(FSFont.ui(10,weight:.bold)).foregroundStyle(arenaDark).padding(3).background(arenaGold,in:Capsule()).offset(y:-10) }
         }
    }
    private func row(_ values:[(String,Double?,Bool)]) -> some View {
        HStack(spacing:0) {
            ForEach(values.indices,id:\.self) { i in
                let (name,value,rate) = values[i]
                if i > 0 { Rectangle().fill(arenaBlue.opacity(0.8)).frame(width:0.65).padding(.vertical,5) }
                VStack(spacing:1) {
                    Text(name).font(FSFont.ui(singleRow ? 11 : 9)).foregroundStyle(arenaBlue.opacity(0.83))
                    Text(value.map { String(format:rate ? "%.1f%%" : "%.2f",$0) } ?? "–")
                        .font(FSFont.ui(singleRow ? 14 : 11))
                        .foregroundStyle(rate ? ArenaMetricColor.rate(value) : ArenaMetricColor.impact(value))
                }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
}

struct ArenaMetricLayer: View, Equatable {
    let scan:ArenaScan
    let first:Bool
    let values:[ArenaMetrics]
    var metricScale:CGFloat = 1
    static func best(_ options:[ArenaMetrics]) -> Int? {
        // Only compare complete offers from one population, with at least five observations each.
        guard options.count >= 2, options.allSatisfy({ ($0.games ?? 0) >= 5 && $0.winRate != nil && $0.sourceInfo != nil }),
              Set(options.compactMap { $0.sourceInfo?.components(separatedBy:" · ").first }).count == 1 else { return nil }
        let order = options.indices.sorted { options[$0].winRate! > options[$1].winRate! }
        return options[order[0]].winRate! - options[order[1]].winRate! >= 1 ? order[0] : nil
    }
    init(scan:ArenaScan,stats:ArenaStatsFile,run:DraftRun,choices:[String]) {
        self.scan = scan
        first = scan.stage == .legendary || (scan.stage == .pick && run.cards.isEmpty)
        let hero = scan.stage == .hero
        let useChoices = !hero && scan.stage != .package && choices.count == 3
        values = scan.ids.indices.map { i in
            let id = useChoices && choices.indices.contains(i) ? choices[i] : scan.ids[i]
            guard let id else { return ArenaMetrics() }
            return hero ? stats.heroMetrics(id) : stats.metrics(id,run:run)
        }
    }
    var body:some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let hero = scan.stage == .hero
            let package = scan.stage == .package
            let gap = package ? scan.spacing*h : scan.spacing*w
            let baseWidth = hero ? gap*0.49 : package ? min(w*0.37,gap*4.45) : gap*(scan.stage == .legendary ? 0.69 : first ? 0.62 : 0.46)
            let ratio = min(metricScale,(package ? w*0.92 : gap*0.96)/max(1,baseWidth))
            let width = baseWidth*ratio
            let height = min(package ? gap*0.95 : h*0.25,ratio*(hero ? gap*0.18 : package ? gap*0.70 : gap*(first ? 0.16 : 0.23)))
            let best = package || scan.stage == .discard ? nil : Self.best(values)
            ForEach(scan.anchors.indices,id:\.self) { i in
                let p = scan.anchors[i]
                ArenaMetricPanel(metrics:values[i],
                                 stage:hero ? .hero : package ? .package : first ? .pick : .redraft,recommended:best == i)
                    .frame(width:width,height:height+(values[i].sourceInfo == nil ? 0 : 24))
                    .hudMarker("arena.\(scan.stage).\(i)",x:min(w-width/2,max(width/2,p.x*w)),y:min(h-(height+24)/2,max((height+24)/2,p.y*h)),in:geo.size)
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

struct ArenaDeckPanel:View {
    let run:DraftRun
    let stats:ArenaStatsFile
    let catalog:[String:RefCard]
    let discard:Bool
    var options:[String] = []
    var pickColumn:Bool? = nil
    var impactColumn:Bool? = nil
    private var pick:Bool { pickColumn ?? discard }
    private var impact:Bool { impactColumn ?? discard }
    private var columns:[Int] { [0,1,2].filter { $0 == 1 || ($0 == 0 ? pick : impact) } }
    @State private var sort = 2
    @State private var ascending = false
    private var ids:[String] {
        let counts = run.counts
        let column = columns.contains(sort) ? sort : 1
        let up = !columns.contains(sort) || ascending
        func number(_ id:String) -> Double? {
            if column == 1 { return catalog[id]?.cost.map(Double.init) }
            let metric = stats.metrics(id,run:run)
            return column == 0 ? metric.pickRate : metric.displayedImpact
        }
        return counts.keys.sorted { a,b in
            let x = number(a), y = number(b)
            if let x,let y,x != y { return up ? x < y : x > y }
            if (x == nil) != (y == nil) { return x != nil }
            return (catalog[a]?.cost ?? 0,OfficialCardCatalog.shared.name(a) ?? catalog[a]?.name ?? a,a) < (catalog[b]?.cost ?? 0,OfficialCardCatalog.shared.name(b) ?? catalog[b]?.name ?? b,b)
        }
    }
    var body:some View {
        GeometryReader { geo in
            let count = run.counts
            let h = max(14,min(discard ? 19 : 21,(geo.size.height-46)/CGFloat(max(count.count,1))-1))
            VStack(spacing:0) {
                if pick || impact {
                    HStack(spacing:0) {
                        ForEach(columns,id:\.self) { i in
                            Button(["选取率","卡牌","影响"][i] + (i == sort ? (ascending ? "  ▴" : "  ▾") : "  ▴▾")) {
                                ascending = sort == i ? !ascending : i == 1
                                sort = i
                            }.buttonStyle(.plain).frame(width:i == 1 ? nil : 66).frame(maxWidth:i == 1 ? .infinity : nil)
                        }
                    }.foregroundStyle(FS.text).frame(height:25)
                } else {
                    ZStack {
                        Text("☆ " + (stats.score(run).map { String(format:"%.1f",$0) } ?? "–"))
                            .font(FSFont.ui(13,weight:.medium)).foregroundStyle(arenaGold)
                        if !run.heroClass.isEmpty {
                            HStack(spacing:4) {
                                if let image = HeroPortraitStore.image(run.heroClass) {
                                    Image(nsImage:image).resizable().scaledToFill()
                                        .frame(width:17,height:17).clipShape(Circle())
                                }
                                Text(arenaClassZh(run.heroClass))
                                    .font(FSFont.ui(11,weight:.medium)).foregroundStyle(FS.text)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth:.infinity,alignment:.leading).padding(.leading,11)
                            .help(arenaClassZh(run.heroClass))
                        }
                    }
                    .frame(maxWidth:.infinity).frame(height:32)
                    .help("套牌评分 · 按每张牌的携带数量加权计算平均携带胜率")
                }
                ScrollView(showsIndicators:false) {
                    VStack(spacing:1) {
                        if !options.isEmpty {
                            Text("当前选项").font(FSFont.ui(11)).foregroundStyle(arenaGold)
                            ForEach(options.indices,id:\.self) { index in
                                let id = options[index], c = catalog[id]
                                FirestoneDeckCardRow(artID:id,cost:c?.cost ?? 0,name:OfficialCardCatalog.shared.name(id) ?? c?.name ?? id,count:1,
                                    isLegendary:c?.rarity?.uppercased() == "LEGENDARY",rarity:c?.rarity,height:h,compactArena:true)
                            }
                            Divider()
                        }
                        ForEach(ids,id:\.self) { id in
                            let c = catalog[id]
                            let m = stats.metrics(id,run:run)
                            HStack(spacing:0) {
                                if pick {
                                    Text(m.pickRate.map { String(format:"%.1f%%",$0) } ?? "–").frame(width:66)
                                        .foregroundStyle(ArenaMetricColor.rate(m.pickRate))
                                }
                                FirestoneDeckCardRow(artID:id,cost:c?.cost ?? 0,name:OfficialCardCatalog.shared.name(id) ?? c?.name ?? id,count:count[id] ?? 1,
                                    isLegendary:c?.rarity?.uppercased() == "LEGENDARY" && count[id] == 1,
                                    rarity:c?.rarity,height:h,compactArena:true)
                                if impact {
                                    let impact = m.displayedImpact
                                    Text(impact.map { String(format:"%.2f",$0) } ?? "–").frame(width:66)
                                        .foregroundStyle(ArenaMetricColor.impact(impact))
                                }
                            }.frame(height:h).background(discard ? Color(hex:0x08081D) : .clear)
                            .help(m.evidence ?? OfficialCardCatalog.shared.name(id) ?? c?.name ?? id)
                        }
                    }.padding(.horizontal,discard ? 0 : 18)
                }
                .scrollDisabled(true)
            }.font(FSFont.ui(11)).frame(width:geo.size.width,height:geo.size.height,alignment:.top)
                .background(Color(hex:discard ? 0x08081D : 0x10101F))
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
        runs = book.runs.filter { (allTime || $0.season == book.season) && (!$0.games.isEmpty || !$0.cards.isEmpty) }
        completed = runs.filter { $0.finished || ($0.id != book.active && !$0.games.isEmpty) }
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
                if run.games.isEmpty { Text("–") }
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
            Text("☆ " + (run.score.map { String(format:"%.1f",$0) } ?? "–")).foregroundStyle(arenaGold).frame(width:46)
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
            }.buttonStyle(.plain).frame(maxWidth:.infinity,alignment:.leading)
                .help(allTime ? "切换到本赛季" : "查看全部赛季")
            if prefs.flag(inGame ? "arenaSessionWidgetShowGroupInGame" : "arenaSessionWidgetShowGroup",!inGame) {
                ForEach(ArenaRecapSummary.groups,id:\.lowerBound) { group in
                    let matches = summary.completed.filter { group.contains($0.wins) }
                    HStack(spacing:5) {
                        badge(group.lowerBound)
                        Text(group.lowerBound == group.upperBound ? "\(group.lowerBound) 胜" : "\(group.lowerBound)–\(group.upperBound) 胜")
                            .frame(width:38)
                        Text("\(matches.count)").foregroundStyle(arenaGold).frame(width:26)
                            .accessibilityLabel("\(matches.count) 轮")
                        ForEach(matches.prefix(3)) { r in portrait(r) }
                        Spacer(minLength:0)
                    }.monospacedDigit().frame(height:28)
                }
            }
            if prefs.flag(inGame ? "arenaSessionWidgetShowMatchesInGame" : "arenaSessionWidgetShowMatches",!inGame), !summary.runs.isEmpty {
                Rectangle().fill(arenaBlue).frame(height:0.6).padding(.vertical,4)
                ScrollView(showsIndicators:false) {
                    VStack(spacing:3) {
                        ForEach(summary.runs.prefix(max(1,Int(prefs.amount("arenaSessionWidgetNumberOfMatchesToShow",100))))) { run in history(run) }
                    }
                }
            }
        }.font(FSFont.ui(11)).foregroundStyle(arenaBlue).lineLimit(1).minimumScaleFactor(0.75)
            .padding(7).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
            .background(LinearGradient(colors:[Color(hex:0x10101F),Color(hex:0x211E48),Color(hex:0x10101F)],startPoint:.top,endPoint:.bottom).opacity(0.97))
            .overlay(Rectangle().stroke(arenaBlue.opacity(0.25),lineWidth:1))
    }
}
