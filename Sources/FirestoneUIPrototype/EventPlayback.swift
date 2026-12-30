import SwiftUI

struct PlaybackBar:View {
    let count:Int
    @Binding var index:Int
    @State private var playing = false
    @State private var speed = 1.0
    var body:some View {
        HStack(spacing:12) {
            Button { index = max(0,index-1) } label:{ Image(systemName:"backward.end.fill") }.disabled(index==0).help("上一步")
            Button {
                if index >= count-1 { index = 0 }
                playing.toggle()
            } label:{ Image(systemName:playing ? "pause.fill":"play.fill").frame(width:20) }.help(playing ? "暂停":"播放")
            Button { index = min(count-1,index+1) } label:{ Image(systemName:"forward.end.fill") }.disabled(index+1>=count).help("下一步")
            Slider(value:Binding(get:{ Double(index) },set:{ index = Int($0) }),in:0...Double(max(1,count-1)),step:1).tint(FS.accent)
            Text("\(index+1) / \(count)").monospacedDigit()
            Picker("",selection:$speed) {
                ForEach([0.5,1.0,2.0,4.0],id:\.self) { Text(String(format:"%g×",$0)).tag($0) }
            }.labelsHidden().frame(width:76)
        }.disabled(count<2).padding(10).background(FS.surface,in:RoundedRectangle(cornerRadius:8))
        .task(id:"\(playing)-\(speed)") {
            while playing && !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(1.25/speed)) } catch { return }
                guard index+1<count else { playing = false; return }
                index += 1
            }
        }
    }
}

struct EventPlayback:View {
    let events:[MatchEvent]
    let me:Int
    @State private var index = 0
    private func name(_ card:String) -> String {
        OfficialCardCatalog.shared.name(card) ?? LiveOverlay.shared.catalog[card]?.name ?? ReplayCardNames.fallback[card] ?? card
    }
    var body:some View {
        if events.indices.contains(index) {
            let event = events[index]
            HStack(spacing:16) {
                Text("第 \(event.turn) 回合").foregroundStyle(FS.accent)
                Text(event.player == me ? "我方":"对方").foregroundStyle(event.player == me ? FS.win : FS.loss)
                Text(event.action == "Draw" ? "抽牌":"打出")
                Text(name(event.card)).foregroundStyle(FS.textBright).font(FSFont.ui(18,weight:.semibold))
                Spacer()
            }.padding(16).background(FS.background,in:RoundedRectangle(cornerRadius:8))
            PlaybackBar(count:events.count,index:$index)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(events.indices,id:\.self) { i in
                            let e = events[i]
                            Button { index = i } label:{
                                HStack {
                                    Text("T\(e.turn)").monospacedDigit().frame(width:45)
                                    Text(e.player == me ? "我方":"对方").foregroundStyle(e.player == me ? FS.win:FS.loss)
                                    Text(e.action == "Draw" ? "抽牌":"打出").foregroundStyle(FS.textDim)
                                    Text(name(e.card))
                                    Spacer()
                                }.padding(6).background(index == i ? FS.accent.opacity(0.18):Color.clear)
                            }.buttonStyle(.plain).id(i)
                        }
                    }
                }.frame(height:222).onChange(of:index) { i in reader.scrollTo(i,anchor:.center) }
            }
        } else { Text("这场没有可播放的抽牌和出牌事件。").foregroundStyle(FS.textDim) }
    }
}

struct ArenaPlayback:View {
    let run:DraftRun
    let useClassIcons:Bool
    let onSelect:((String) -> Void)?
    @State private var selected:Int

    init(run:DraftRun,gameKey:String? = nil,useClassIcons:Bool = false,onSelect:((String) -> Void)? = nil) {
        self.run = run
        self.useClassIcons = useClassIcons
        self.onSelect = onSelect
        _selected = State(initialValue:run.games.firstIndex { $0.key == gameKey } ?? 0)
    }

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            if run.games.indices.contains(selected) {
                let game = run.games[selected]
                HStack(spacing:8) {
                    ArenaClassArt(name:run.replayHeroClass,icons:useClassIcons,size:30,portraitScale:1.52)
                    Text(arenaClassZh(run.replayHeroClass))
                    Text("对阵").foregroundStyle(FS.textDim)
                    ArenaClassArt(name:game.opponentClass,icons:useClassIcons,size:30,portraitScale:1.52)
                    Text(arenaClassZh(game.opponentClass))
                    ReplayResultBadge(outcome:.result(game.won))
                    Spacer()
                    Text("\(run.mode == "Underground" ? "地下竞技场":"竞技场") · 本轮 \(run.wins) 胜 \(run.losses) 负").foregroundStyle(FS.accent)
                }
            }
            Picker("选择场次",selection:$selected) {
                ForEach(run.games.indices,id:\.self) { i in
                    let g = run.games[i]
                    Text("第 \(i+1) 场 · \(arenaClassZh(g.opponentClass)) · \(ReplayOutcome.result(g.won).label)").tag(i)
                }
            }.onChange(of:selected) { i in
                if run.games.indices.contains(i) { onSelect?(run.games[i].key) }
            }
            if run.games.indices.contains(selected) {
                let g = run.games[selected]
                EventPlayback(events:g.events ?? [],me:g.seat ?? 0).id(selected)
                if g.events == nil { Text("旧记录仅保留赛果及部分抽牌信息。") }
            }
        }.padding(14).foregroundStyle(FS.textBright)
    }
}
