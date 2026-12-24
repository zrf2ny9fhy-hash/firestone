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
                .toggleStyle(FirestoneSwitch(tint:FS.text)).font(FSFont.ui(13)).foregroundStyle(FS.text)
            Spacer()
            if let error = arena.error { Text(error).foregroundStyle(FS.loss).font(FSFont.ui(12)) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            ZStack {
                Image(systemName: "key.fill").font(.system(size: 72)).foregroundStyle(FS.accent.opacity(0.85))
            }.frame(width: 140, height: 140)
            Text("暂无轮次").font(FSFont.ui(16, weight: .semibold)).foregroundStyle(FS.textBright)
            Text("开始竞技模式后，这里会显示本机轮次。").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .confirmationDialog("Start a new local Arena season? All previous runs will remain available.", isPresented: $confirmSeason) {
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
                            runHeader(run)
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
            if backend.useClassIcons, let crest = ClassCrestStore.image(run.heroClass) {
                Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: 36, height: 36)
            } else {
                Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x3e5b7d)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 36, height: 36)
                    .overlay(Text(String(run.heroClass.prefix(1))).font(FSFont.ui(15, weight: .bold)).foregroundStyle(FS.background))
                    .overlay(Circle().stroke(FS.accent.opacity(0.7), lineWidth: 1))
            }
            Text(run.heroClass).font(FSFont.ui(14)).foregroundStyle(FS.text)
            if let r = arena.book.runs.first(where:{$0.id == run.id}) {
                Text(r.mode).foregroundStyle(FS.textDim)
                if let id = r.first {
                    BGRoundArt(size: 28) { CardArtView(cardID: id, height: 28) }
                    Text(OfficialCardCatalog.shared.name(id) ?? library.data?.cards.first(where:{$0.id == id})?.name ?? id).lineLimit(1)
                }
                Text("☆ " + (r.score.map { String(format:"%.1f",$0) } ?? "–")).foregroundStyle(FS.accent)
            }
            Spacer()
            Button(backend.expandedIDs.contains(run.id) ? "Minimize view" : "View run") { backend.toggleExpanded(run.id) }
                .buttonStyle(.plain).foregroundStyle(FS.accent).font(FSFont.ui(14))
            Image(systemName: backend.expandedIDs.contains(run.id) ? "chevron.up" : "chevron.down").foregroundStyle(FS.accent)
        }
        .padding(.horizontal, 16).frame(height: 64)
    }

    private func matchRow(run: ArenaRunRow, match: ArenaRunMatch) -> some View {
        HStack(spacing: 12) {
            Text(match.scoreBefore).font(FSFont.ui(15, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright).frame(width: 56, alignment: .leading)
            Text("VS").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            Circle().fill(Color(hex: 0x3d6475)).frame(width: 30, height: 30)
                .overlay(Text(String(match.opponentClass.prefix(1))).font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.background))
            Text(match.opponent).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright)
            Text(match.opponentClass).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
            Spacer()

        }
        .padding(.horizontal, 16).frame(height: 52)
        .background(FS.background.opacity(0.25))
    }

    private func menu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        FSFilterMenu(selection: selection, options: options, width: width)
    }
}
