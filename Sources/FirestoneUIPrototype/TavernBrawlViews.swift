import AppKit
import SwiftUI

struct TavernBrawlMetaView: View {
    @EnvironmentObject private var backend: TavernBrawlMetaBackend
    @EnvironmentObject private var store: PrototypeStore
    @ObservedObject private var history = LocalHistory.shared
    @EnvironmentObject private var replays:ReplaysBackend
    @State private var hero = "所有职业"
    @State private var order = "按对局数排序"
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.activeTabID == "personal" ? "个人套牌 · 本机乱斗记录" : backend.startedLabel).font(FSFont.ui(18))
                Spacer()
                if store.activeTabID != "personal" {
                    if let error = backend.error { Text(error).foregroundStyle(FS.loss) }
                    Button("刷新") { Task { await backend.loadIfNeeded() } }.disabled(backend.isLoading)
                }
            }.foregroundStyle(FS.text)
            if store.activeTabID == "personal" { personal }
            else if store.activeTabID == "meta" { meta }
            else if backend.isLoading { ProgressView() }
            else if backend.entries.isEmpty { Text("暂无乱斗统计").foregroundStyle(FS.textDim) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(Array(backend.entries.enumerated()), id: \.offset) { index, entry in
                            card(entry, index: index)
                        }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 6)
        .task { await backend.loadIfNeeded() }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }

    private var personal:some View {
        let games = history.brawls
        let groups = Dictionary(grouping:games,by:{ $0.deck.id })
        return FSPageScroll {
            if games.isEmpty { Text("暂无本机乱斗记录").foregroundStyle(FS.textDim) }
            ForEach(groups.keys.sorted(),id:\.self) { key in
                let rows = groups[key] ?? []
                DisclosureGroup((rows.first?.deck.deckName ?? "未识别套牌")+" · \(rows.count) 场 · \(rows.filter { $0.won == true }.count) 胜") {
                    ForEach(rows) { game in
                        Button(game.started.formatted()+" · "+game.opponent+" · "+game.result) {
                            replays.watch(game.record)
                            store.select(section:.replays)
                        }.buttonStyle(.plain)
                    }
                }.padding(12).background(FS.surface).foregroundStyle(FS.text)
            }
        }
    }

    private var meta:some View {
        let all = backend.details?.stats.filter { $0.valid && $0.decklist != nil } ?? []
        let options = ["所有职业"] + Set(all.map(\.heroClass)).sorted()
        let decks = all.filter { hero == "所有职业" || $0.heroClass == hero }.sorted {
            order == "按胜率排序" ? $0.winrate > $1.winrate : $0.matches > $1.matches
        }
        return VStack(alignment:.leading) {
            HStack {
                FSFilterMenu(selection:$hero,options:options)
                FSFilterMenu(selection:$order,options:["按对局数排序","按胜率排序"])
            }.zIndex(1)
            if backend.isLoading { ProgressView() }
            else if decks.isEmpty { Text("暂无可用的环境套牌").foregroundStyle(FS.textDim) }
            FSPageScroll {
                LazyVStack(spacing:4) {
                    ForEach(Array(decks.enumerated()),id:\.offset) { _,row in
                        HStack {
                            Text(row.heroClass).frame(width:150,alignment:.leading)
                            Text(row.winrateLabel).frame(width:145)
                            Text(row.gamesLabel).frame(width:135)
                            Text(row.decklist ?? "").lineLimit(1).truncationMode(.middle).foregroundStyle(FS.textDim)
                            Spacer()
                            Button("复制套牌码") { copy(row) }
                        }.padding(10).background(FS.surface.opacity(0.5))
                    }
                }.foregroundStyle(FS.text)
            }
        }
    }

    private func card(_ entry: BrawlFeed.Stat, index: Int) -> some View {
        Button { copy(entry) } label: {
            VStack(spacing: 12) {
                Group {
                    if let crest = ClassCrestStore.image(entry.heroClass) {
                        Image(nsImage: crest).resizable().interpolation(.high).scaledToFit()
                            .frame(width: 96, height: 96)
                    } else {
                        ZStack {
                            Circle().fill(LinearGradient(colors: [Color(hex: 0x6d5a7a), Color(hex: 0x2f2340)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 92, height: 92)
                            Image(systemName: "shield.fill").font(.system(size: 35, weight: .semibold)).foregroundStyle(FS.accent)
                        }
                    }
                }
                Text(entry.winrateLabel).font(FSFont.ui(15)).monospacedDigit().foregroundStyle(FS.textBright)
                Text(entry.gamesLabel).font(FSFont.ui(15)).monospacedDigit().foregroundStyle(FS.text)
            }
            .frame(maxWidth: .infinity, minHeight: 232)
            .background(FS.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.8), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(entry.deckCode == nil).help(entry.heroClass+" · 复制推荐套牌码")
    }

    private func copy(_ entry: BrawlFeed.Stat) {
        guard let code = entry.deckCode, LiveDeck.decode(code,name:"") != nil else {
            store.flash("未取得有效套牌码")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        store.flash("已复制 \(entry.heroClass) 套牌码")
    }
}
