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
    @State private var statsGame: BGGame?
    @EnvironmentObject private var library: ReferenceLibraryBackend
    private func game(_ record: ReplayRecord) -> BGGame? {
        guard let key = record.bgGameID else { return nil }
        return BGStore.shared.games.first { $0.id == key }
    }
    private var bgWatch: Binding<Bool> {
        Binding(get:{ backend.showingDetail && game(backend.selectedReplay) != nil },set:{ if !$0 { backend.showingDetail = false } })
    }

    private var listBody: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:8) {
                Menu {
                    ForEach(backend.gameModeOptions,id:\.self) { mode in
                        Button(mode) { backend.gameMode = mode }
                    }
                } label: {
                    Text(backend.gameMode).frame(width:163,height:30)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .frame(width:163,height:30).opacity(0.02).overlay {
                    HStack {
                        Text(backend.gameMode)
                        Spacer()
                        Image(systemName:"triangle.fill").font(.system(size:8))
                    }.padding(.horizontal,10).frame(width:163,height:30)
                        .background(Color(hex:0x1E2032)).border(tint.opacity(0.55))
                        .allowsHitTesting(false)
                }
                searchField("Search hero...",text:$backend.heroQuery,width:201)
                searchField("Search opponent...",text:$backend.opponentQuery,width:201)
                Spacer()
                Toggle("Use class icons",isOn:$backend.useClassIcons).toggleStyle(.switch).controlSize(.small)
                    .padding(.trailing,20)
            }.foregroundStyle(tint).font(FSFont.ui(13))
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(backend.dateGroups,id:\.date) { group in
                        Text(group.date).font(FSFont.ui(15,weight:.medium)).foregroundStyle(FS.accent)
                            .padding(.top,10).padding(.bottom,5)
                        ForEach(group.records) { record in replayRow(record) }
                    }
                    if backend.filteredRecords.isEmpty {
                        Text("No replays match these filters.").foregroundStyle(tint).padding(.top,60)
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
                    Text(bgDelta(g.change)).foregroundStyle(g.change == nil ? tint : tone)
                    Text("Rating")
                }.frame(width:84).help(record.rankText)
            } else {
                rankBadge(record).frame(width:55).help(record.rankText)
                divider
                HStack(spacing:8) {
                    replayHeroIcon(record.playerClass,size:30)
                    Text("VS").font(FSFont.ui(11))
                    replayHeroIcon(record.opponentClass,size:30)
                    Text(record.opponent).foregroundStyle(ink.opacity(0.75)).lineLimit(1)
                        .help(record.opponent+" · "+record.opponentClass)
                }.padding(.leading,10).frame(width:220,alignment:.leading)
                divider
                coinIcon(record.isFirst).frame(width:50)
            }
            divider
            Text(record.duration == "—" ? "—" : record.duration+" min")
                .monospacedDigit().padding(.leading,28)
            Spacer(minLength:8)
            if let g = game(record) {
                Button {
                    BGStore.shared.focusGame = g.id
                    statsGame = g
                } label: { action("Stats","chart.line.uptrend.xyaxis") }
                divider
            }
            Button { backend.watch(record) } label: { action("Watch","play.fill") }
            divider
            Button { copyLink(record) } label: {
                HStack(spacing:14) {
                    Text("Copy link")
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
        return ZStack {
            Image(systemName:"star.fill").resizable().frame(width:31,height:30)
                .foregroundStyle(LinearGradient(colors:[Color(hex:0xF4DEFF),Color(hex:0x5F4276),Color(hex:0xCE73B3)],startPoint:.top,endPoint:.bottom))
            Image(systemName:"diamond.fill").font(.system(size:18)).foregroundStyle(Color(hex:0x42175C))
            Text(before).font(FSFont.ui(11,weight:.heavy))
                .foregroundStyle(Color.white).shadow(color:.black,radius:1)
                .padding(.horizontal,2).background(Color(hex:0x281334).opacity(0.88),in:Capsule()).offset(y:3)
        }.help("赛前 "+before+" · 赛后 "+after)
    }

    @ViewBuilder private func rankBadge(_ record: ReplayRecord) -> some View {
        if record.gameMode == "Arena" {
            ZStack {
                Image(systemName:"rosette").font(.system(size:31)).foregroundStyle(FS.accent)
                Text(String(record.arenaWins ?? 0)).bold()
            }
        } else if let medal = RankMedalStore.image(record.rankName) {
            let rank = record.rankName ?? ""
            let number = rank.filter(\.isNumber)
            ZStack(alignment:.bottom) {
                Image(nsImage:medal).resizable().interpolation(.high).scaledToFill()
                    .frame(width:31,height:35,alignment:.bottom).clipShape(BGHex())
                    .overlay(BGHex().stroke(tint,lineWidth:1))
                Text(number).font(FSFont.ui(number.count>2 ? 10 : 13,weight:.heavy))
                    .foregroundStyle(.white).shadow(color:.black,radius:1).shadow(color:.black,radius:1)
                    .offset(y:2)
            }
        } else {
            Image(systemName:"shield").font(.system(size:23)).foregroundStyle(tint)
        }
    }

    @ViewBuilder private func replayHeroIcon(_ heroClass:String,size:CGFloat) -> some View {
        let crest = ClassCrestStore.image(heroClass)
        if let art = (backend.useClassIcons ? crest : HeroPortraitStore.image(heroClass)) ?? crest {
            Image(nsImage:art).resizable().interpolation(.high).scaledToFill()
                .frame(width:size,height:size).scaleEffect(backend.useClassIcons ? 1 : 1.52)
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
                    Text("Match details").font(FSFont.ui(15)).foregroundStyle(FS.textDim)
                }
                if !record.isBattlegrounds { replayHeader }
                if let game = history.games.first(where:{ $0.id == record.id }) { LocalReplayView(game:game) }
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
            Text("VS").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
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

    private var viewer: some View {
        Group {
            if record.isBattlegrounds { battlegroundsViewer } else { constructedViewer }
        }
    }

    private var constructedViewer: some View {
        VStack(spacing: 0) {
            if let board = ReplayCaptureStore.image("replay_board_091") {
                Image(nsImage: board).resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: .infinity)
            } else {
                Text("Replay board capture is not available.").font(FSFont.ui(15)).foregroundStyle(FS.textDim)
                    .frame(maxWidth: .infinity).frame(height: 300).background(FS.surface)
            }
            Text(record.timeline[turnIndex].text)
                .font(FSFont.ui(14)).foregroundStyle(FS.text).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.horizontal, 24).padding(.vertical, 8)
            playbackControls
            timelineList
        }
        .background(FS.surface.opacity(0.35))
        .overlay(Rectangle().stroke(FS.line, lineWidth: 1))
    }

    private var battlegroundsViewer: some View {
        Group {
            if let recap = ReplayCaptureStore.image("replay_bg_recap_092") {
                Image(nsImage: recap).resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Battlegrounds recap capture is not available.").font(FSFont.ui(15)).foregroundStyle(FS.textDim)
            }
        }
    }

    private var playbackControls: some View {
        HStack(spacing: 12) {
            Button("View online") { store.flash("Opening replay online is not available in the mock") }.buttonStyle(.bordered).controlSize(.small)
            Spacer()
            Image(systemName: "backward.end.fill").font(.system(size: 15)).foregroundStyle(FS.text)
            Button { turnIndex = max(0, turnIndex - 1) } label: { Image(systemName: "backward.frame.fill") }.buttonStyle(.plain).foregroundStyle(FS.textBright)
            Button { isPlaying.toggle() } label: { Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.system(size: 18)) }.buttonStyle(.plain).foregroundStyle(FS.accent)
            Button { turnIndex = min(record.timeline.count - 1, turnIndex + 1) } label: { Image(systemName: "forward.frame.fill") }.buttonStyle(.plain).foregroundStyle(FS.textBright)
            Image(systemName: "forward.end.fill").font(.system(size: 15)).foregroundStyle(FS.text)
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


enum ReplayCaptureStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL?) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" && url.deletingLastPathComponent().lastPathComponent == "ReplayAssets" {
                result[url.deletingPathExtension().lastPathComponent] = url
            }
        }
        collect(from: Bundle.main.resourceURL)
        FSResources.roots.forEach { collect(from: $0) }
        return result
    }()

    static func image(_ name: String) -> NSImage? {
        guard let url = index[name] else { return nil }
        return NSImage(contentsOf: url)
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

enum RankMedalStore {
    private static let index: [String: URL] = {
        var r = [String: URL]()
        for root in FSResources.roots {
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where url.pathExtension.lowercased() == "png" && url.deletingLastPathComponent().lastPathComponent == "RankIcons" {
                r[url.deletingPathExtension().lastPathComponent] = url
            }
        }
        return r
    }()
    static func image(_ rank: String?) -> NSImage? {
        guard let rank else { return nil }
        let l = rank.lowercased()
        let key: String?
        if l.contains("legend") || rank.contains("传说") { key = "legend" }
        else if l.contains("diamond") || rank.contains("钻石") { key = "diamond" }
        else if l.contains("platinum") || rank.contains("白金") { key = "platinum" }
        else if l.contains("gold") || rank.contains("黄金") { key = "gold" }
        else if l.contains("silver") || rank.contains("白银") { key = "silver" }
        else if l.contains("bronze") || rank.contains("青铜") { key = "bronze" }
        else { key = nil }
        guard let key, let url = index[key] else { return nil }
        return NSImage(contentsOf: url)
    }
}
