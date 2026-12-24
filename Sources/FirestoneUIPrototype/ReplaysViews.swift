import AppKit
import SwiftUI

struct ReplaysListView: View {
    @EnvironmentObject private var backend: ReplaysBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        Group {
            if backend.showingDetail && game(backend.selectedReplay) == nil { ReplayMatchDetailsView() }
            else { listBody }
        }
    }

    private var tint: Color { Color(hex:0xA5BADF) }
    private var ink: Color { Color(hex:0xFCE3C9) }
    @State private var choosingMode = false
    @State private var hoveredMode: String?
    @State private var statsGame: BGGame?
    @EnvironmentObject private var library: ReferenceLibraryBackend
    private func game(_ record: ReplayRecord) -> BGGame? {
        guard let key = record.bgGameID else { return nil }
        return BGStore.shared.games.first { $0.id == key }
    }
    private var bgWatch: Binding<Bool> {
        Binding(get:{ backend.showingDetail && game(backend.selectedReplay) != nil },set:{ if !$0 { backend.showingDetail = false } })
    }

    private func modeLabel(_ mode:String) -> String {
        ["All game modes":"所有模式","Ranked":"天梯（所有）","Standard":"标准天梯","Wild":"狂野天梯","Classic":"经典天梯","Twist":"幻变天梯","Battlegrounds Private":"酒馆战棋（私人对局）","Casual":"休闲","Friendly":"好友","Arena":"竞技模式（全部）","Arena Normal":"竞技场","Arena Underground":"地下竞技场","Battlegrounds":"酒馆战棋（全部）","Battlegrounds Solo":"单人战棋","Battlegrounds Duos":"战棋双打","Brawl":"乱斗模式"][mode] ?? mode
    }

    private var listBody: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:8) {
                Button { choosingMode.toggle() } label: {
                    HStack {
                        Text(modeLabel(backend.gameMode))
                        Spacer()
                        Image(systemName:choosingMode ? "chevron.up" : "chevron.down").font(.system(size:10,weight:.bold))
                    }.padding(.horizontal,10).frame(width:163,height:30)
                        .background(Color(hex:0x1E2032)).border(choosingMode ? FS.accent : tint.opacity(0.55))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("replay.mode")
                    .popover(isPresented:$choosingMode,arrowEdge:.bottom) {
                        ScrollViewReader { reader in
                          ScrollView {
                           VStack(spacing:1) {
                            ForEach(backend.gameModeOptions,id:\.self) { mode in
                                Button {
                                    backend.gameMode = mode
                                    choosingMode = false
                                } label: {
                                    HStack {
                                        Text(modeLabel(mode))
                                        Spacer()
                                        if backend.gameMode == mode { Image(systemName:"checkmark") }
                                    }.padding(.horizontal,10).frame(width:185,height:28)
                                        .foregroundStyle(backend.gameMode == mode ? FS.accent : tint)
                                        .background(hoveredMode == mode ? tint.opacity(0.15) : Color.clear)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityIdentifier("replay.mode."+mode).id(mode)
                                    .onHover { hoveredMode = $0 ? mode : nil }
                            }
                           }
                          }.frame(width:201,height:348)
                            .onAppear { reader.scrollTo(backend.gameMode,anchor:.center) }
                        }.padding(5).background(Color(hex:0x181A2F))
                            .onExitCommand { choosingMode = false }
                            .onDisappear { hoveredMode = nil }
                    }
                searchField("搜索英雄…",text:$backend.heroQuery,width:201)
                searchField("搜索对手…",text:$backend.opponentQuery,width:201)
                Spacer()
                Toggle("使用职业图标",isOn:$backend.useClassIcons).toggleStyle(FirestoneSwitch(tint:tint))
                    .padding(.trailing,20)
            }.foregroundStyle(tint).font(FSFont.ui(13))
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(backend.dateGroups,id:\.date) { group in
                        Text(group.records.first?.playedAt.formatted(.dateTime.year().month().day().locale(Locale(identifier:"zh_CN"))) ?? group.date).font(FSFont.ui(15,weight:.medium)).foregroundStyle(FS.accent)
                            .padding(.top,10).padding(.bottom,5)
                        ForEach(group.records) { record in replayRow(record) }
                    }
                    if backend.filteredRecords.isEmpty {
                        Text("暂无匹配的回放").foregroundStyle(tint).padding(.top,60)
                        if !backend.heroQuery.isEmpty || !backend.opponentQuery.isEmpty || backend.gameMode != "All game modes" || backend.region != "All regions" {
                            Button("清除筛选") {
                                backend.heroQuery = ""
                                backend.opponentQuery = ""
                                backend.region = "All regions"
                                backend.gameMode = "All game modes"
                            }.buttonStyle(.plain).foregroundStyle(FS.accent).padding(.top,6)
                        }
                    }
                }.padding(.bottom,24)
            }
        }
        .padding(.leading,14).padding(.trailing,14).padding(.top,2)
        .background(RadialGradient(colors:[Color(hex:0x241E53),Color(hex:0x14142B),Color(hex:0x10101B)],
                                   center:UnitPoint(x:0.42,y:0.44), startRadius:0,endRadius:860))
        .task { await backend.loadIfNeeded() }
        .sheet(isPresented:bgWatch) {
            if let g = game(backend.selectedReplay) { BGReplay(game:g).environmentObject(library) }
        }
        .sheet(item:$statsGame) { g in
            VStack {
                HStack {
                    Text(g.placementLabel)
                    BGCrown(duos:g.duos)
                    Text(g.ratingBefore.map(String.init) ?? "–")
                    Text("→")
                    Text(g.ratingAfter.map(String.init) ?? "–")
                    Text(bgDelta(g.change)+" Rating")
                    Spacer()
                    Button("Close") { statsGame = nil }
                }
                BGMonitor(store:BGStore.shared,initialPage:"Post-match stats").environmentObject(library)
            }.padding(18).frame(width:920,height:580).background(FS.background)
        }
    }

    private var divider: some View {
        Rectangle().fill(ink.opacity(0.78)).frame(width:1,height:25)
    }
    private func replayRow(_ record: ReplayRecord) -> some View {
        let tone = record.outcome.color
        return HStack(spacing:0) {
            Rectangle().fill(tone).frame(width:3)
            if let g = game(record) {
                ratingBadge(g).frame(width:55)
                divider
                Group {
                    if let art = BGHeroArtStore.heroImage(heroID:g.hero) {
                        Image(nsImage:art).resizable().scaledToFill().frame(width:43,height:43)
                    } else {
                        CardArtView(cardID:g.hero,height:43).frame(width:43)
                    }
                }.frame(width:30,height:30).clipShape(Circle()).padding(.horizontal,10)
                    .help(library.bgName(g.hero))
                divider
                Text(g.placementLabel).frame(width:64)
                divider
                BGLineup(units:Array(g.last.prefix(7)),size:32,replay:true)
                    .padding(.leading,14).frame(width:290,alignment:.leading)
                divider
                HStack(spacing:4) {
                    Text(bgDelta(g.change)).foregroundStyle(g.change.map { $0 == 0 ? tint : ($0 > 0 ? Color.green : Color.red) } ?? tint)
                    Text("排名积分")
                }.frame(width:98).lineLimit(1).minimumScaleFactor(0.8).help(record.rankText)
            } else {
                ReplayMatchup(record:record,useClassIcons:backend.useClassIcons,compact:false)
            }
            divider
            Text(record.duration == "—" ? "—" : record.duration+" 分")
                .monospacedDigit().padding(.leading,28)
            Spacer(minLength:8)
            if let g = game(record) {
                Button {
                    BGStore.shared.focusGame = g.id
                    statsGame = g
                } label: { action("统计数据","chart.line.uptrend.xyaxis") }
                divider
            }
            Button { backend.watch(record) } label: { action("观看","play.fill") }
            divider
            Button { copyLink(record) } label: {
                HStack(spacing:14) {
                    Text("复制链接")
                    Image(systemName:"doc.on.doc").foregroundStyle(ink.opacity(0.7))
                }.padding(.horizontal,12).frame(height:38).contentShape(Rectangle())
            }.help("复制本机 Firestone 回放链接")
        }
        .buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(ink)
        .frame(height:45)
        .background(LinearGradient(colors:[tone.opacity(0.23),tone.opacity(0.11),tone.opacity(0.012)],startPoint:.leading,endPoint:.trailing))
        .padding(.bottom,5)
    }

    private func action(_ title:String,_ icon:String) -> some View {
        HStack(spacing:10) {
            Text(title)
            Image(systemName:icon).font(.system(size:icon == "play.fill" ? 8 : 13))
                .frame(width:30,height:20).border(ink.opacity(0.8))
        }.padding(.horizontal,10).frame(height:38).contentShape(Rectangle())
    }

    private func ratingBadge(_ g:BGGame) -> some View {
        let before = g.ratingBefore.map(String.init) ?? "–"
        let after = g.ratingAfter.map(String.init) ?? "–"
        return BGRatingMedal(score:g.ratingBefore,duos:g.duos).help("赛前 "+before+" · 赛后 "+after)
    }

    private func copyLink(_ record: ReplayRecord) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString("firestone://replay/\(record.id)", forType:.string)
        store.flash("已复制本机回放链接")
    }

    private func searchField(_ placeholder:String,text:Binding<String>,width:CGFloat) -> some View {
        HStack(spacing:5) {
            Image(systemName:"magnifyingglass").font(.system(size:12))
            TextField(placeholder,text:text).textFieldStyle(.plain)
        }.padding(.horizontal,8).frame(width:width,height:30).border(tint.opacity(0.72))
    }
}


struct ReplayMatchDetailsView: View {
    @EnvironmentObject private var backend: ReplaysBackend
    @EnvironmentObject private var store: PrototypeStore
    @State private var turnIndex = 0
    @State private var isPlaying = false
    @State private var speed = 1.0

    @ObservedObject private var history = LocalHistory.shared
    private var record: ReplayRecord { backend.selectedReplay }

    var body: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button { backToList() } label: {
                        HStack(spacing: 6) { Image(systemName: "chevron.left"); Text(record.dateGroup) }
                            .font(FSFont.ui(17)).foregroundStyle(FS.accent)
                    }.buttonStyle(.plain)
                    Spacer()
                    Text("对局详情").font(FSFont.ui(15)).foregroundStyle(FS.textDim)
                }
                if !record.isBattlegrounds { replayHeader }
                if let game = (history.games + history.brawls).first(where:{ $0.id == record.id }) { LocalReplayView(game:game) }
                else if record.id.isEmpty { Text("暂无本地对局") }
                else { viewer }
            }
            .padding(.horizontal, 24).padding(.top, 2).padding(.bottom, 24)
        }
        .id(record.id)
        .onAppear { turnIndex = 0 }
        .task { await backend.loadIfNeeded() }
        .task(id: "\(isPlaying)-\(speed)") {
            guard isPlaying else { return }
            while isPlaying {
                try? await Task.sleep(nanoseconds: UInt64(1_600_000_000 / max(speed, 0.25)))
                if Task.isCancelled { return }
                if turnIndex < record.timeline.count - 1 {
                    turnIndex += 1
                } else {
                    isPlaying = false
                    return
                }
            }
        }
    }

    private var replayHeader: some View {
        HStack(spacing: 10) {
            Circle().fill(record.outcome.color).frame(width: 8, height: 8)
            Text(record.outcome.rawValue.capitalized).font(FSFont.ui(13, weight: .semibold)).foregroundStyle(record.outcome.color)
            Text(record.playerClass).font(FSFont.ui(14)).foregroundStyle(FS.text)
            Text("对阵").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
            Text(record.opponent).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright)
            Text(record.opponentClass).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            Spacer()
            Text(record.duration).font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.text)
            Text(record.rankText).foregroundStyle(FS.accent)
        }
        .padding(.horizontal, 14).frame(height: 44)
        .background(FS.surface.opacity(0.45))
        .overlay(alignment: .leading) { Rectangle().fill(record.outcome.color).frame(width: 3) }
    }

    @ViewBuilder private var viewer:some View {
        if record.timeline.isEmpty { Text("暂无时间线") }
        else {
            VStack(spacing:16) {
                Text(record.timeline[min(turnIndex,record.timeline.count-1)].text)
                    .font(FSFont.ui(19)).foregroundStyle(FS.text).padding(22)
                playbackControls
                timelineList
            }.background(FS.surface.opacity(0.35))
        }
    }

    private var playbackControls: some View {
        HStack(spacing: 12) {
            Button("复制本机回放链接") {
                let pb = NSPasteboard.general
                pb.clearContents()
                store.flash(pb.setString("firestone://replay/\(record.id)",forType:.string) ? "已复制本机回放链接" : "复制失败")
            }.controlSize(.small)
            Spacer()
            Button { turnIndex = 0 } label: { Image(systemName:"backward.end.fill") }.buttonStyle(.plain).foregroundStyle(FS.text)
            Button { turnIndex = max(0, turnIndex - 1) } label: { Image(systemName: "backward.frame.fill") }.buttonStyle(.plain).foregroundStyle(FS.textBright)
            Button { isPlaying.toggle() } label: { Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: 18)) }.buttonStyle(.plain).foregroundStyle(FS.accent)
            Button { turnIndex = min(record.timeline.count - 1, turnIndex + 1) } label: { Image(systemName: "forward.frame.fill") }.buttonStyle(.plain).foregroundStyle(FS.textBright)
            Button { turnIndex = record.timeline.count - 1 } label: { Image(systemName:"forward.end.fill") }.buttonStyle(.plain).foregroundStyle(FS.text)
            ForEach([1.0, 2.0, 4.0, 8.0], id: \.self) { value in
                Button(value == 1 ? "1x" : "\(Int(value))x") { speed = value }
                    .buttonStyle(.plain).font(FSFont.ui(14, weight: speed == value ? .bold : .regular))
                    .foregroundStyle(speed == value ? FS.accent : FS.textDim)
            }
            Spacer()
            Text(speed == 1 ? "1x" : "\(Int(speed))x").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
        }
        .padding(.horizontal, 16).frame(height: 46)
        .background(FS.background.opacity(0.35))
    }

    private var timelineList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(record.timeline.enumerated()), id: \.element.id) { index, event in
                    Button { turnIndex = index } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Text(event.turn).font(FSFont.ui(13, weight: .semibold)).foregroundStyle(index == turnIndex ? FS.accent : FS.textDim).frame(width: 74, alignment: .leading)
                            Text(event.text).font(FSFont.ui(13)).foregroundStyle(index == turnIndex ? FS.textBright : FS.text).multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(index == turnIndex ? FS.lineStrong.opacity(0.35) : Color.clear)
                    }.buttonStyle(.plain)
                }
            }.padding(.vertical, 4)
        }.frame(maxHeight: 170)
    }

    private func backToList() {
        backend.showingDetail = false
    }
}


struct LocalReplayView:View {
    let game:LocalGame
    private var details:String {
        let seat = game.first.map { $0 ? "先手" : "后手" } ?? "—"
        return [game.started.formatted(),game.result,"vs "+game.opponent,seat].joined(separator:"   ")
    }
    private func name(_ id:String) -> String {
        OfficialCardCatalog.shared.name(id) ?? LiveOverlay.shared.catalog[id]?.name ?? ReplayCardNames.fallback[id]
            ?? game.deck.cards.first(where:{ $0.id == id })?.name ?? id
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(game.deck.deckName+" · "+game.deck.format+" · "+game.progression).foregroundStyle(FS.accent)
            Text(details)
            Text("起手   " + game.opening.sorted(by: { $0.key < $1.key }).map { name($0.value) }.joined(separator:" · "))
            Text("留牌   " + game.kept.filter { $0.value }.keys.sorted().map(name).joined(separator:" · "))
            Divider()
            ForEach(Array(game.events.enumerated()),id:\.offset) { _, event in
                HStack {
                    Text("T\(event.turn)").monospacedDigit().frame(width:45)
                    Text(event.player == game.me ? "我方" : "对方").foregroundStyle(event.player == game.me ? FS.win : FS.loss)
                    Text(event.action == "Draw" ? "抽牌" : "打出").foregroundStyle(FS.textDim)
                    Text(name(event.card))
                }
            }
            Text("T\(game.turns)   "+game.result).foregroundStyle(FS.accent)
        }.font(FSFont.ui(14)).foregroundStyle(FS.textBright).padding(14).frame(maxWidth:.infinity,alignment:.leading)
        .background(FS.surface.opacity(0.4))
    }
}

struct ClassicCoinView: View {
    var size: CGFloat = 22
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else { Color.clear }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task { image = await ConstructedCardArtCache.shared.load("GAME_005") }
    }
}

struct LadderMedal: View {
    let rank: String?
    let mode: String
    private static let names = ["青铜","白银","黄金","白金","钻石"]
    static func parts(_ rank: String?) -> (league: String, number: String)? {
        guard let rank else { return nil }
        let text = rank.trimmingCharacters(in:.whitespaces)
        let digits = text.drop(while:{ !$0.isNumber }).prefix(while:{ $0.isNumber })
        if text.lowercased().hasPrefix("legend") || text.hasPrefix("传说") {
            return ("Legend",String(digits))
        }
        for (i,league) in LadderInferenceEngine.leagues.enumerated()
            where text.lowercased().hasPrefix(league.lowercased()) || text.hasPrefix(names[i]) || (i == 3 && text.hasPrefix("铂金")) {
            return (league,Int(digits).flatMap { (1...10).contains($0) ? String($0) : nil } ?? "")
        }
        return nil
    }
    static let root = FSResources.roots.map { $0.appendingPathComponent("RankIcons") }
        .first { FileManager.default.fileExists(atPath:$0.appendingPathComponent("Medal_Wild.png").path) }
    private static let images = NSCache<NSString,NSImage>()
    static func asset(_ name: String, ext:String = "png") -> NSImage? {
        guard let path = root?.appendingPathComponent(name+"."+ext).path else { return nil }
        if let cached = images.object(forKey:path as NSString) { return cached }
        guard let image = NSImage(contentsOfFile:path) else { return nil }
        images.setObject(image,forKey:path as NSString)
        return image
    }
    @ViewBuilder private func layer(_ name:String, size:CGFloat) -> some View {
        if let art = Self.asset(name) {
            Image(nsImage:art).resizable().interpolation(.high).scaledToFit().frame(width:size,height:size)
        }
    }
    var body: some View {
        let wild = mode == "Wild" || mode == "狂野"
        let standard = mode == "Standard" || mode == "标准"
        if (standard || wild), let (league,number) = Self.parts(rank) {
            let legend = league == "Legend"
            ZStack {
                if legend {
                    layer("legend",size:41)
                } else {
                    if let n = Int(number) {
                        layer("RankedPlay_Medal_Portrait_"+league+String(format:"_%02d",n),size:29)
                            .clipShape(Circle()).offset(y:-1.2)
                    }
                    layer("Ranked_Medal_Frame_"+league,size:41)
                }
                if wild { layer("Medal_Wild",size:42) }
                if !number.isEmpty {
                    Text(number).font(.system(size:legend ? 14 : 13,weight:.black,design:.rounded))
                        .monospacedDigit().foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.58).frame(width:legend ? 31 : 22)
                        .shadow(color:.black,radius:0.6,x:1,y:1).shadow(color:.black,radius:0.6,x:-1,y:1)
                        .shadow(color:.black,radius:0.6,x:0,y:-1)
                        .offset(y:legend ? 5 : 13)
                }
            }.frame(width:42,height:42)
            .accessibilityElement(children:.ignore).accessibilityLabel((wild ? "狂野 " : "标准 ")+(rank ?? ""))
        } else {
            Text(wild ? "狂野" : standard ? "标准" : mode == "Casual" ? "休闲" : mode == "Friendly" ? "友谊" : mode == "Brawl" ? "乱斗" : "—")
                .font(FSFont.ui(10)).foregroundStyle(Color(hex:0xA5BADF))
        }
    }
}

struct ReplayMatchup:View {
    let record:ReplayRecord
    let useClassIcons:Bool
    let compact:Bool
    private let tint = Color(hex:0xA5BADF)
    private let ink = Color(hex:0xFCE3C9)
    private var divider:some View { Rectangle().fill(ink.opacity(0.68)).frame(width:1,height:23) }
    var body:some View {
        HStack(spacing:0) {
            rankBadge(record).frame(width:compact ? 48 : 55).help(record.rankText)
            divider
            HStack(spacing:8) {
                replayHeroIcon(record.playerClass,size:30)
                Text("对阵").font(FSFont.ui(11))
                replayHeroIcon(record.opponentClass,size:30)
                Text(record.opponent).foregroundStyle(ink.opacity(0.75)).lineLimit(1)
                    .help(record.opponent+" · "+record.opponentClass)
            }.padding(.leading,10).frame(width:compact ? nil : 220,alignment:.leading)
                .frame(maxWidth:compact ? .infinity : nil,alignment:.leading)
            divider
            coinIcon(record.isFirst).frame(width:compact ? 44 : 50)
        }
    }

    @ViewBuilder private func rankBadge(_ record: ReplayRecord) -> some View {
        if record.gameMode == "Arena" {
            ArenaEmblem(underground:record.variant == "Arena Underground",size:40)
                .overlay(alignment:.bottomTrailing) {
                    if let wins = record.arenaWins {
                        Text(String(wins)).font(.system(size:13,weight:.black,design:.rounded))
                            .foregroundStyle(.white).shadow(color:.black,radius:1).shadow(color:.black,radius:1)
                    }
                }
        } else {
            LadderMedal(rank:record.rankName,mode:record.gameMode)
        }
    }

    @ViewBuilder private func replayHeroIcon(_ heroClass:String,size:CGFloat) -> some View {
        let crest = ClassCrestStore.image(heroClass)
        if let art = (useClassIcons ? crest : HeroPortraitStore.image(heroClass)) ?? crest {
            Image(nsImage:art).resizable().interpolation(.high).scaledToFill()
                .frame(width:size,height:size).scaleEffect(useClassIcons ? 1 : 1.52)
                .clipShape(Circle()).help(heroClass)
        } else {
            Text(String(heroClass.prefix(1))).frame(width:size,height:size).background(FS.surfaceRaised,in:Circle())
        }
    }

    @ViewBuilder private func coinIcon(_ first:Bool?) -> some View {
        if let first {
            ZStack {
                Circle().fill(Color(hex:0xD49010))
                if first {
                    Image(systemName:"bolt.fill").foregroundStyle(Color(hex:0x4B2839))
                } else {
                    Circle().fill(FS.accent).padding(4)
                }
            }.frame(width:20,height:20).help(first ? "先手" : "后手 · 幸运币")
        } else { Text("–") }
    }

}
