import SwiftUI

private struct ArenaHighWinDeckGroup: Identifiable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
}

struct ArenaHighWinsView: View {
    @EnvironmentObject private var backend: ArenaHighWinsBackend
    @EnvironmentObject private var store: PrototypeStore
    @EnvironmentObject private var refLib: ReferenceLibraryBackend

    @EnvironmentObject private var replays:ReplaysBackend
    var body: some View {
        Group {
            if let run = backend.selectedRun { deckDetail(run) }
            else { runsList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await refLib.loadIfNeeded() }
        .task(id:backend.key) { await backend.loadIfNeeded() }
        .onAppear { backend.applyLaunchArguments() }
    }

    private var runsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.classFilter, options: backend.classOptions, width: 145)
                FSFilterMenu(selection: $backend.winsFilter, options: backend.winsOptions, width: 145)
                Toggle("公开数据", isOn:$backend.community).toggleStyle(.switch).controlSize(.mini).foregroundStyle(FS.text)
                Spacer()
                if !backend.status.isEmpty { Text(backend.status).foregroundStyle(FS.loss) }
                if backend.community {
                    Text("Firestone · "+backend.updated).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                    Button { Task { await backend.loadIfNeeded(refresh:true) } } label: { Image(systemName:"arrow.clockwise") }
                        .buttonStyle(.plain).disabled(backend.isLoading).help("刷新公开数据")
                }
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        let filtered = backend.filteredRows
                        let days = filtered.map(\.dateGroup).reduce(into:[String]()) { if !$0.contains($1) { $0.append($1) } }
                        ForEach(days,id:\.self) { day in
                            Text(day).font(FSFont.ui(20, weight:.medium)).foregroundStyle(FS.accent).padding(.vertical,8)
                            LazyVGrid(columns:[GridItem(.adaptive(minimum:340),spacing:10)],spacing:6) {
                                ForEach(filtered.filter { $0.dateGroup == day }) { run in
                                    Button { backend.open(run) } label: { runRow(run).contentShape(Rectangle()) }.buttonStyle(.plain)
                                }
                            }
                        }
                        if backend.filteredRows.isEmpty {
                            Text("暂无符合条件的高胜轮次。").foregroundStyle(FS.textDim).padding(.top, 60)
                        }
                    }.padding(.bottom, 24)
                }
            }
        }
    }

    private func runRow(_ run: ArenaHighWinRun) -> some View {
        HStack(spacing: 7) {
            ArenaWinsMedal(wins:run.wins,size:34)
            Text(run.scoreLabel).font(FSFont.ui(17, weight: .semibold)).monospacedDigit()
                .foregroundStyle(run.wins >= 12 ? FS.win : FS.textBright).frame(width: 74, alignment: .leading)
            Rectangle().fill(FS.line).frame(width: 1, height: 24)
            if let crest = ClassCrestStore.image(run.heroClass) {
                Image(nsImage: crest).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 34, height: 34).clipShape(Circle())
            } else {
                Circle().fill(LinearGradient(colors: [FS.accent, FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                    .overlay(Text(String(run.heroClass.prefix(1))).font(FSFont.ui(13, weight: .bold)).foregroundStyle(FS.background))
            }
            Text(arenaClassZh(run.heroClass)).font(FSFont.ui(14)).foregroundStyle(FS.text)
            Spacer()
            if let score = run.score { Text(String(format:"%.1f",score)).foregroundStyle(FS.accent).help("套牌评分") }
            Text("套牌").font(FSFont.ui(13)).foregroundStyle(FS.textBright)
            Image(systemName: "rectangle.stack.fill").font(.system(size: 16)).foregroundStyle(FS.text).frame(width: 34, height: 26)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.text.opacity(0.7), lineWidth: 1))
        }
        .padding(.horizontal, 14).frame(height: 56)
        .background(FS.surface.opacity(0.42))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.55)).frame(height: 1) }
    }

    private func deckDetail(_ run: ArenaHighWinRun) -> some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 10) {
                Button { backend.closeDeck() } label: {
                    HStack(spacing: 6) { Image(systemName: "chevron.left"); Text("返回高胜轮次") }
                        .font(FSFont.ui(14)).foregroundStyle(FS.accent)
                }.buttonStyle(.plain)
                HStack(alignment: .top, spacing: 18) {
                    deckListColumn
                    VStack(alignment: .leading, spacing: 8) {
                        Text("轮次概览").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                        HStack(spacing: 12) {
                            Text(run.scoreLabel).font(FSFont.ui(19, weight: .semibold)).monospacedDigit().foregroundStyle(FS.win)
                            if let img = HeroPortraitStore.image(run.heroClass) {
                                Image(nsImage: img).resizable().scaledToFit().frame(width: 30, height: 30)
                            } else {
                                Circle().fill(FS.accent).frame(width: 30, height: 30)
                                    .overlay(Text(String(run.heroClass.prefix(1))).font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.background))
                            }
                            Text(arenaClassZh(run.heroClass)).font(FSFont.ui(15)).foregroundStyle(FS.textBright)
                            Spacer()
                            if let code = run.code {
                                Button("复制套牌代码") {
                                    NSPasteboard.general.clearContents()
                                    store.flash(NSPasteboard.general.setString(code,forType:.string) ? "套牌代码已复制" : "复制失败")
                                }.buttonStyle(.plain).foregroundStyle(FS.accent)
                            } else {
                            Button("查看轮次") {
                                guard let record = replays.records.first(where:{ $0.id == "arena-"+run.id }) else {
                                    store.flash("暂无本机轮次记录")
                                    return
                                }
                                replays.watch(record)
                                store.select(section:.replays)
                            }.buttonStyle(.plain).foregroundStyle(FS.textBright)
                            }
                        }
                        .padding(.horizontal, 14).frame(height: 42)
                        .background(FS.surface.opacity(0.5))
                        if run.code != nil {
                            if groupedDeck.isEmpty { Text("无法解析此套牌，可复制原始代码。").foregroundStyle(FS.loss) }
                            if let score = run.score { Text(String(format:"套牌评分  %.1f",score)).foregroundStyle(FS.accent) }
                            if !run.notable.isEmpty {
                                Text("关键卡牌").foregroundStyle(FS.accent)
                                ForEach(Array(run.notable.enumerated()),id:\.offset) { _,id in
                                    FirestoneDeckCardRow(artID:id,cost:OfficialCardCatalog.shared.cost(id) ?? 0,name:OfficialCardCatalog.shared.name(id) ?? id,count:1,isLegendary:false,rarity:nil,height:28).frame(width:270)
                                }
                            }
                            Text("公开记录未包含逐轮选牌。").foregroundStyle(FS.textDim)
                        } else {
                        Text("选牌记录").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 4)
                        draftPicksPanel
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(.bottom, 24)
        }
    }

    private var deckListColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Button {
                    let text = groupedDeck.map { "\($0.count)× \($0.name)" }.joined(separator:"\n")
                    guard !text.isEmpty else { return }
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    store.flash(pb.setString(text,forType:.string) ? "已复制竞技场卡表" : "复制失败")
                } label: {
                    HStack(spacing: 4) { Image(systemName: "doc.on.doc"); Text("复制卡表") }
                        .font(FSFont.ui(12)).foregroundStyle(FS.accent)
                }.buttonStyle(.plain).disabled(groupedDeck.isEmpty)
                Spacer()
            }
            VStack(spacing: 1) {
                ForEach(groupedDeck) { group in
                    FirestoneDeckCardRow(artID: group.id, cost: group.cost, name: group.name, count: group.count, isLegendary: refLib.card(named: group.name)?.rarity == "Legendary", rarity: refLib.card(named: group.name)?.rarity, height: 26)
                }
            }
        }.frame(width: 300)
    }

    private var draftPicksPanel: some View {
        VStack(spacing: 1) {
            ForEach(realPickRows) { row in
                HStack(spacing: 6) {
                    Text("\(row.id)").font(FSFont.ui(12)).foregroundStyle(FS.textDim).frame(width: 24, alignment: .trailing)
                    ForEach(row.picks.indices, id: \.self) { i in
                        draftPickCell(row.picks[i], chosen: i == row.chosen)
                    }
                }.frame(height: 25)
            }
        }
    }

    private func draftPickCell(_ pick: ArenaDraftPickChoice, chosen: Bool) -> some View {
        let refRarity = refLib.card(named: pick.name)?.rarity
        let isLegendary = refRarity == "Legendary"
        return HStack(spacing: 5) {
            Text(verbatim: "\(pick.cost)").font(FSFont.ui(12, weight: .bold)).monospacedDigit()
                .foregroundStyle(firestoneManaCostForeground(refRarity).opacity(chosen ? 1 : 0.55))
                .frame(width: 24, height: 22)
                .background(firestoneManaCostBackground(refRarity).opacity(chosen ? 1 : 0.32), in: RoundedRectangle(cornerRadius: 2))
            Text(pick.name).font(FSFont.ui(12, weight: chosen ? .semibold : .regular))
                .foregroundStyle(chosen ? FS.textBright : FS.textDim.opacity(0.55)).lineLimit(1)
            if isLegendary { FirestoneLegendaryStar().frame(width: 10, height: 9) }
        }
        .padding(.horizontal, 5).frame(maxWidth: .infinity, minHeight: 23, alignment: .leading)
        .background(chosen ? FS.accent.opacity(0.18) : Color.clear)
        .overlay(chosen ? Rectangle().stroke(FS.accent.opacity(0.7), lineWidth: 1) : nil)
    }

    private var groupedDeck: [ArenaHighWinDeckGroup] {
        let cards: [String]
        if let code = backend.selectedRun?.code {
            let deck = LiveDeck.decode(code,name:"竞技场")
            cards = (deck?.cards ?? [:]).flatMap { Array(repeating:$0.key,count:min(30,max(0,$0.value))) }
        } else { cards = backend.selectedDraftRun?.cards ?? [] }
        let groups = Dictionary(grouping: cards, by: { $0 })
        return groups.map { id, ids in
            let c = refLib.cards.first { $0.id == id }
            return ArenaHighWinDeckGroup(id: id, name: OfficialCardCatalog.shared.name(id) ?? c?.name ?? id, cost: OfficialCardCatalog.shared.cost(id) ?? c?.cost ?? 0, count: ids.count)
        }.sorted { $0.cost == $1.cost ? $0.name < $1.name : $0.cost < $1.cost }
    }

    private var realPickRows: [ArenaDraftPickRow] {
        guard let picks = backend.selectedDraftRun?.picks else { return [] }
        return picks.enumerated().map { i, p in
            let choices = p.offered.map { id -> ArenaDraftPickChoice in
                let c = refLib.cards.first { $0.id == id }
                return ArenaDraftPickChoice(cost: c?.cost ?? 0, name: OfficialCardCatalog.shared.name(id) ?? c?.name ?? id)
            }
            return ArenaDraftPickRow(id: i+1, picks: choices, chosen: p.offered.firstIndex(of: p.selected) ?? -1)
        }
    }

}
