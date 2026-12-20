import SwiftUI

struct ConstructedLivePanel:View {
    @ObservedObject private var history = LocalHistory.shared
    @ObservedObject private var live = LiveOverlay.shared
    @State private var opened: String?

    private var status:String {
        if live.writeFailed { return "本地保存失败，正在重试" }
        if !live.enabled { return "已暂停" }
        if live.state.scene == "TOURNAMENT" {
            return live.ladder?.localized ?? "等待选牌识别"
        }
        if live.state.scene == "GAMEPLAY", let deck = live.liveSummary {
            return [deck.format,deck.rankLabel,"T"+String(live.state.match.turn)].joined(separator:" · ")
        }
        return "等待构筑选牌"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:6) {
                    Text(status).font(FSFont.ui(18,weight:.semibold)).foregroundStyle(FS.accent)
                    if let sample = history.selection {
                        Text("最近识别  "+sample.reading.localized+"    "+sample.observed.formatted()).foregroundStyle(FS.textDim)
                    }
                    if !DeckSelectOCR.hasPermission {
                        Button("允许录屏以识别段位与套牌") {
                            DeckSelectOCR.requestPermissionIfNeeded()
                            if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
                Spacer()
                Text(live.selected?.name ?? "—").lineLimit(1)
                Toggle("实战采集",isOn:$live.enabled).toggleStyle(.switch)
            }.padding(14).background(FS.surface.opacity(0.6))
            Text("本地对局  ·  "+String(history.games.count)).foregroundStyle(FS.accent)
            if history.games.isEmpty { Text("完成一局构筑对战后，在这里查看起手、抽牌和出牌记录。").foregroundStyle(FS.textDim) }
            ScrollView {
                LazyVStack(spacing:4) {
                    ForEach(history.games) { game in
                        Button { opened = opened == game.id ? nil : game.id } label: {
                            HStack {
                                Text(game.result).foregroundStyle(game.won.map { $0 ? FS.win : FS.loss } ?? FS.textDim).frame(width:42)
                                Text(game.ended.formatted(date:.numeric,time:.shortened)).foregroundStyle(FS.textDim)
                                Text(game.deck.deckName).lineLimit(1)
                                Text("vs "+game.opponent)
                                Spacer()
                                Text(game.deck.format+" · "+game.progression).foregroundStyle(FS.accent)
                                Image(systemName:opened == game.id ? "chevron.up" : "chevron.down")
                            }.padding(12).background(FS.surface.opacity(0.5))
                        }.buttonStyle(.plain)
                        if opened == game.id { LocalReplayView(game:game) }
                    }
                }
            }
        }.font(FSFont.ui(13)).foregroundStyle(FS.textBright).padding(.horizontal,20)
    }
}
