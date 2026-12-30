import SwiftUI

struct ArenaRunsView: View {
    @EnvironmentObject private var backend: ArenaRunsBackend
    @ObservedObject private var arena = ArenaStore.shared
    @EnvironmentObject private var library:ReferenceLibraryBackend
    @State private var confirmSeason = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            controls.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                HStack(alignment: .top, spacing: 16) {
                    Group {
                        if backend.filteredRuns.isEmpty { emptyState } else { runList }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    statsOverview.frame(width: 250, alignment: .topLeading)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            menu($backend.arenaType, backend.arenaOptions, 150)
            menu($backend.patchFilter, backend.patchOptions, 130)
            menu($backend.classFilter, backend.classOptions, 135)
            Toggle("使用职业图标", isOn: $backend.useClassIcons)
                .toggleStyle(FirestoneSwitch(tint:BGInk.light)).font(FSFont.ui(13)).foregroundStyle(BGInk.light)
            Spacer()
            if let error = arena.error { Text(error).foregroundStyle(FS.loss).font(FSFont.ui(12)) }
        }
    }

    private var emptyState: some View {
        ModeEmptyState(arena:true,subtitle:"快去玩一场竞技模式以开启记录")
    }

    private var statsOverview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("统计概览").font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.textBright)
            if !backend.filteredRuns.isEmpty {
                let rs = backend.filteredRuns
                let w = rs.reduce(0) { $0 + $1.wins }, l = rs.reduce(0) { $0 + $1.losses }
                Text("\(rs.count) 轮").font(FSFont.ui(13)).foregroundStyle(FS.text)
                Text("胜率 \(w + l == 0 ? "–" : String(format: "%.1f%%", Double(w) / Double(w + l) * 100))").font(FSFont.ui(13)).foregroundStyle(FS.textDim)
            }
            Spacer(minLength: 0)
            if arena.stats.season == nil {
                Button("开始本机新赛季") { confirmSeason = true }
                    .buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.accent)
                    .confirmationDialog("开启新的本机竞技赛季？已有轮次将保留。", isPresented: $confirmSeason) {
                        Button("开始新赛季") { arena.beginSeason() }
                    }
            }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FS.surface.opacity(0.20))
    }

    private var runList: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(backend.dateGroups, id: \.date) { group in
                    Text(group.date).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8)
                    ForEach(group.runs) { run in
                        VStack(spacing: 0) {
                            Button { backend.toggleExpanded(run.id) } label: {
                                runHeader(run).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if backend.expandedIDs.contains(run.id) {
                                ForEach(run.matches) { match in matchRow(run: run, match: match) }
                                if run.matches.isEmpty {
                                    Text("暂无对局。").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
                                }
                                if !run.rewards.isEmpty {
                                    Text("Rewards: \(run.rewards.joined(separator: ", "))").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 10)
                                }
                            }
                        }
                        .background(FS.surface.opacity(0.38), in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(backend.expandedIDs.contains(run.id) ? FS.accent.opacity(0.8) : FS.line.opacity(0.4), lineWidth: 1))
                    }
                }
                if backend.filteredRuns.isEmpty { Text("暂无符合条件的本机轮次。").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private func runHeader(_ run: ArenaRunRow) -> some View {
        HStack(spacing: 12) {
            ArenaWinsMedal(wins:run.wins).overlay(alignment:.bottomTrailing) { ArenaEmblem(underground:run.mode == "Underground",size:16).offset(x:4,y:2) }
            Text(run.scoreLabel).font(FSFont.ui(17, weight: .semibold)).monospacedDigit()
                .foregroundStyle(run.wins > run.losses ? FS.win : FS.loss).frame(width: 58, alignment: .leading)
            ArenaClassArt(name:run.heroClass,icons:backend.useClassIcons)
            Text(arenaClassZh(run.heroClass)).font(FSFont.ui(14)).foregroundStyle(FS.text)
            if let r = arena.book.runs.first(where:{$0.id == run.id}) {
                Text(r.mode == "Underground" ? "地下竞技场" : "竞技场").foregroundStyle(FS.textDim)
                if r.includesCorrection { Text("含补记").foregroundStyle(FS.accent).help("补记仅校正本轮战绩，不生成对局明细。") }
                if let id = r.first {
                    BGRoundArt(size: 28) { CardArtView(cardID: id, height: 28) }
                    Text(OfficialCardCatalog.shared.name(id) ?? library.data?.cards.first(where:{$0.id == id})?.name ?? id).lineLimit(1)
                }
                Text("☆ " + (r.score.map { String(format:"%.1f",$0) } ?? "–")).foregroundStyle(FS.accent)
            }
            Spacer()
            Text(backend.expandedIDs.contains(run.id) ? "收起" : "查看轮次").foregroundStyle(FS.accent)
            Image(systemName: backend.expandedIDs.contains(run.id) ? "chevron.up" : "chevron.down").foregroundStyle(FS.accent)
        }
        .padding(.horizontal, 16).frame(height: 64)
    }

    private func matchRow(run: ArenaRunRow, match: ArenaRunMatch) -> some View {
        HStack(spacing: 12) {
            Text(match.scoreBefore).font(FSFont.ui(15, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright).frame(width: 56, alignment: .leading)
            Text("VS").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            ArenaClassArt(name:match.opponentClass,icons:backend.useClassIcons,size:30,portraitScale:1.52)
            if let result = match.outcome { ReplayResultBadge(outcome:result) }
            if !match.opponent.isEmpty { Text(match.opponent).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright) }
            Text(arenaClassZh(match.opponentClass)).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            Spacer()

        }
        .padding(.horizontal, 16).frame(height: 52)
        .background(FS.background.opacity(0.25))
    }

    private func menu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        FSFilterMenu(selection: selection, options: options, width: width)
    }
}

struct ArenaClassArt: View {
    let name:String
    let icons:Bool
    var size:CGFloat = 26
    var portraitScale:CGFloat = 1
    private static let images = NSCache<NSString,NSImage>()

    private func image(crest:Bool) -> NSImage? {
        let key = ((crest ? "crest-" : "hero-") + name) as NSString
        if let art = Self.images.object(forKey:key) { return art }
        guard let art = crest ? ClassCrestStore.image(name) : HeroPortraitStore.image(name),
              art.isValid else { return nil }
        Self.images.setObject(art,forKey:key)
        return art
    }

    var body:some View {
        Group {
            if !icons, let art = image(crest:false) {
                Image(nsImage:art).resizable().interpolation(.high).scaledToFill().scaleEffect(portraitScale)
            } else if let crest = image(crest:true) {
                Image(nsImage:crest).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName:"questionmark.circle.fill").foregroundStyle(FS.textDim)
            }
        }.frame(width:size,height:size).clipShape(Circle()).help(arenaClassZh(name))
    }
}
