import AppKit
import SwiftUI

struct ReplaysListView: View {
    @EnvironmentObject private var backend: ReplaysBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        Group {
            if backend.showingDetail { ReplayMatchDetailsView() }
            else { listBody }
        }
    }

    private var listBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.gameMode, options: backend.gameModeOptions, width: 170)
                searchField("Search hero...", text: $backend.heroQuery, width: 190)
                searchField("Search opponent...", text: $backend.opponentQuery, width: 190)
                Spacer()
                Toggle("Use class icons", isOn: $backend.useClassIcons).toggleStyle(.switch).tint(FS.lineStrong).controlSize(.small)
                    .font(FSFont.ui(13)).foregroundStyle(FS.text)
            }.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(backend.dateGroups, id: \.date) { group in
                            Text(group.date).font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 5)
                            ForEach(group.records) { record in replayRow(record) }
                        }
                        if backend.filteredRecords.isEmpty { Text("No replays match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    @ViewBuilder private func replayRow(_ record: ReplayRecord) -> some View {
        if record.isBattlegrounds { battlegroundsReplayRow(record) }
        else { constructedReplayRow(record) }
    }

    private func constructedReplayRow(_ record: ReplayRecord) -> some View {
        HStack(spacing: 0) {
            Rectangle().fill(record.outcome.color).frame(width: 4)
            rankBadge(record).frame(width: 64)
            replayHeroIcon(record.playerClass, size: 30)
            Text("VS").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.horizontal, 9)
            replayHeroIcon(record.opponentClass, size: 30)
            Text(record.opponent).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright).padding(.leading, 8).lineLimit(1)
            coinIcon(record.isFirst).padding(.leading, 10)
            Spacer(minLength: 8)
            Text(record.duration == "—" ? "—" : record.duration + " min")
                .font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.text).frame(width: 90, alignment: .leading)
            watchButtons(record)
        }
        .padding(.horizontal, 10).frame(height: 56)
        .background(LinearGradient(colors: [FS.surface.opacity(0.7), record.outcome.color.opacity(0.12)], startPoint: .leading, endPoint: .trailing))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.55)).frame(height: 1) }
    }

    @ViewBuilder private func rankBadge(_ record: ReplayRecord) -> some View {
        if record.gameMode == "Arena" {
            AsyncImage(url: URL(string: "https://static.zerotoheroes.com/hearthstone/asset/firestone/images/deck/ranks/arena/arena\(record.arenaWins ?? 0)wins.png")) { phase in
                if let image = phase.image { image.resizable().scaledToFit() }
                else {
                    ZStack {
                        Image(systemName: "rosette").font(.system(size: 31)).foregroundStyle(Color(hex: 0xf0b93a))
                        Text("\(record.arenaWins ?? 0)").font(FSFont.ui(11, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                    }
                }
            }.frame(width: 28, height: 28)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 1) {
                    let n = min(max(record.stars ?? 0, 0), 3)
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < n ? "star.fill" : "star").font(.system(size: 6))
                            .foregroundStyle(i < n ? Color(hex: 0xf0c24a) : FS.textDim)
                    }
                }
                if let medal = RankMedalStore.image(record.rankName) {
                    Image(nsImage: medal).resizable().interpolation(.high).scaledToFit()
                        .frame(width: 46, height: 34).clipShape(RoundedRectangle(cornerRadius: 3))
                        .overlay(alignment: .bottom) {
                            Text(rankLevel(record.rankName)).font(FSFont.ui(13, weight: .heavy)).monospacedDigit()
                                .foregroundStyle(.white).shadow(color: .black, radius: 1.5, x: 0, y: 1)
                                .offset(y: 4)
                        }
                } else {
                    ZStack {
                        Image(systemName: "hexagon.fill").font(.system(size: 30)).foregroundStyle(LinearGradient(colors: [FS.accent, Color(hex: 0x8a4c1c)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Text(shortRank(record.rankName)).font(FSFont.ui(8, weight: .bold)).monospacedDigit().foregroundStyle(FS.background).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(width: 30)
                    }
                }
            }
        }
    }

    private func rankLevel(_ s: String?) -> String {
        guard let s else { return "—" }
        return s.split(separator: " ").last.map(String.init) ?? s
    }

    private func shortRank(_ s: String?) -> String {
        guard let s else { return "—" }
        let parts = s.split(separator: " ")
        if parts.count >= 2 { return "\(parts[0].prefix(1))\(parts[1])" }
        return String(s.prefix(4))
    }

    @ViewBuilder private func heroPortrait(_ heroClass: String, size: CGFloat) -> some View {
        if let art = HeroPortraitStore.image(heroClass) {
            Image(nsImage: art).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size).clipShape(Circle())
        } else if let crest = ClassCrestStore.image(heroClass) {
            Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size).clipShape(Circle())
        } else { heroIcon(heroClass, size: size) }
    }

    @ViewBuilder private func replayHeroIcon(_ heroClass: String, size: CGFloat) -> some View {
        if backend.useClassIcons, let crest = ClassCrestStore.image(heroClass) {
            Image(nsImage: crest).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size).clipShape(Circle())
        } else {
            heroPortrait(heroClass, size: size)
        }
    }

    @ViewBuilder private func coinIcon(_ isFirst: Bool?) -> some View {
        if isFirst == false {
            ClassicCoinView()
        }
    }

    private func battlegroundsReplayRow(_ record: ReplayRecord) -> some View {
        HStack(spacing: 10) {
            Rectangle().fill(record.outcome.color).frame(width: 4)
            ZStack {
                Image(systemName: "shield.fill").font(.system(size: 32)).foregroundStyle(Color(hex: 0x5d708c))
                Text(record.bgAfter.map(String.init) ?? "—")
                    .font(FSFont.ui(12, weight: .heavy)).monospacedDigit().foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.8), radius: 1, x: 0, y: 1)
            }.frame(width: 62, alignment: .leading)
            if let hid = record.bgHero, let art = BGHeroArtStore.heroImage(heroID: hid) {
                Image(nsImage: art).resizable().interpolation(.high).scaledToFill()
                    .frame(width: 38, height: 38).clipShape(Circle()).overlay(Circle().stroke(FS.accent.opacity(0.7), lineWidth: 1))
            } else {
                Circle().fill(FS.accent.opacity(0.4)).frame(width: 38, height: 38)
            }
            Text(placementLabel(record.bgPlacement)).font(FSFont.ui(16, weight: .semibold)).foregroundStyle(FS.textBright).frame(width: 42, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(Array(record.bgBoard.prefix(7).enumerated()), id: \.offset) { _, id in
                    BGRoundArt(size: 24) { CardArtView(cardID: id, height: 24) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let d = record.bgDelta {
                Text(d > 0 ? "+\(d)" : "\(d)").font(FSFont.ui(15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(d >= 0 ? FS.win : FS.loss).frame(width: 52, alignment: .trailing)
            }
            Text(record.duration == "—" ? "—" : record.duration + " min").font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.text).frame(width: 80, alignment: .leading)
            watchButtons(record)
        }
        .padding(.horizontal, 10).frame(height: 56)
        .background(LinearGradient(colors: [FS.surface.opacity(0.7), record.outcome.color.opacity(0.12)], startPoint: .leading, endPoint: .trailing))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.55)).frame(height: 1) }
    }

    private func placementLabel(_ p: Int?) -> String {
        guard let p else { return "—" }
        switch p { case 1: return "1st"; case 2: return "2nd"; case 3: return "3rd"; default: return "\(p)th" }
    }

    private func watchButtons(_ record: ReplayRecord) -> some View {
        HStack(spacing: 0) {
            Button("Watch") { watch(record) }.buttonStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
                .padding(.trailing, 10)
            Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(FS.textBright).frame(width: 28, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.text.opacity(0.65), lineWidth: 1))
            Button { copyLink(record) } label: {
                HStack(spacing: 4) { Text("Copy link"); Image(systemName: "doc.on.doc") }
            }.buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright).padding(.leading, 14)
            Rectangle().fill(FS.line).frame(width: 1, height: 22).padding(.leading, 10)
        }
    }

    private func copyLink(_ record: ReplayRecord) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString("firestone://replay/\(record.id)", forType: .string)
    }

    private func watch(_ record: ReplayRecord) {
        backend.watch(record)
    }

    private func searchField(_ placeholder: String, text: Binding<String>, width: CGFloat) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
            TextField(placeholder, text: text).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
        }
        .padding(.horizontal, 8).frame(width: width, height: 30)
        .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
    }

    private func heroIcon(_ heroClass: String, size: CGFloat) -> some View {
        Group {
            if backend.useClassIcons, let crest = ClassCrestStore.image(heroClass) {
                Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
            } else if backend.useClassIcons {
                Circle().fill(classColor(heroClass)).frame(width: size, height: size)
                    .overlay(Text(String(heroClass.prefix(1))).font(FSFont.ui(size * 0.36, weight: .bold)).foregroundStyle(FS.background))
                    .overlay(Circle().stroke(FS.accent.opacity(0.65), lineWidth: 1))
            } else {
                RoundedRectangle(cornerRadius: 3).fill(FS.surfaceRaised).frame(width: size, height: size)
                    .overlay(Text(String(heroClass.prefix(2))).font(FSFont.ui(size * 0.28, weight: .semibold)).foregroundStyle(FS.textBright))
            }
        }
    }

    private func classColor(_ heroClass: String) -> Color {
        let colors: [String: Color] = ["Death Knight": Color(hex: 0x557f9b), "Mage": Color(hex: 0x4c92d6), "Shaman": Color(hex: 0x527bb6), "Warlock": Color(hex: 0x9162af), "Druid": Color(hex: 0xb4783f), "Demon Hunter": Color(hex: 0x8869c9), "Warrior": Color(hex: 0xb05f50), "Rogue": Color(hex: 0x9a9255), "Priest": Color(hex: 0xa3a4b5), "Hunter": Color(hex: 0x6f9c5d)]
        return colors[heroClass] ?? FS.accent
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
