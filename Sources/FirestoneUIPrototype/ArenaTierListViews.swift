import SwiftUI

struct ArenaTierListView: View {
    @EnvironmentObject private var backend: ArenaTierListBackend

    @State private var expanded: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.arenaType, options: backend.arenaOptions, width: 150)
                FSFilterMenu(selection: $backend.patchFilter, options: backend.patchOptions, width: 130)
                Toggle("使用职业图标", isOn: $backend.useClassIcons)
                    .toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(13)).foregroundStyle(FS.text)
                Toggle("公开数据", isOn:$backend.community).toggleStyle(.switch).controlSize(.mini).foregroundStyle(FS.text)
                Spacer()
                if !backend.status.isEmpty { Text(backend.status).foregroundStyle(FS.loss) }
                if backend.community {
                    Text("Firestone · "+backend.updated).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                    Button { Task { await backend.loadIfNeeded(refresh:true) } } label: { Image(systemName:"arrow.clockwise") }
                        .buttonStyle(.plain).disabled(backend.isLoading).help("刷新公开数据")
                }
                Text("对局 · \(backend.totalGames.formatted())")
                    .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
            }.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { tierList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task(id:backend.key) { await backend.loadIfNeeded() }
    }

    private var tierList: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 0) {
                    Text("职业").frame(width: 230, alignment: .leading)
                    Text("胜率").frame(width: 90, alignment: .leading)
                    Text("胜场分布").frame(width: 352, alignment: .leading)
                    Text("职业对阵").frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(FSFont.ui(14)).foregroundStyle(FS.text).padding(.horizontal, 16).frame(height: 30)

                if backend.tiers.isEmpty { Text("暂无符合条件的对局。").foregroundStyle(FS.textDim).padding() }
                ForEach(backend.tiers, id: \.name) { group in
                    Text(group.name).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 2)
                    ForEach(group.rows) { row in tierRow(row) }
                }
            }.padding(.bottom, 24)
        }
    }

    private func tierRow(_ row: ArenaTierClassRow) -> some View {
        let maxProfile = max(row.winsProfile.max() ?? 0, 1)
        return HStack(spacing: 0) {
            HStack(spacing: 10) {
                if backend.useClassIcons, let crest = ClassCrestStore.image(row.heroClass) {
                    Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: 44, height: 44)
                } else {
                    Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x3b576d)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 44, height: 44)
                        .overlay(Text(String(row.heroClass.prefix(1))).font(FSFont.ui(18, weight: .bold)).foregroundStyle(FS.background))
                        .overlay(Circle().stroke(FS.accent.opacity(0.7), lineWidth: 1))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(arenaClassZh(row.heroClass)).font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent)
                    Text("\(row.games.formatted()) 场").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                }
            }.frame(width: 230, alignment: .leading)
            Text(row.winrateLabel).font(FSFont.ui(17)).monospacedDigit().foregroundStyle(FS.textBright)
                .frame(width: 90, alignment: .leading)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(row.winsProfile.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xcba0c9).opacity(0.85))
                            .frame(width: 20, height: max(0, CGFloat(value / maxProfile) * 34))
                        Text("\(index)").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
                    }.contentShape(Rectangle()).help(row.counts.indices.contains(index)
                        ? "\(index) 胜 · \(Int(row.counts[index])) 条记录 · 相对全职业 \(String(format:"%.1f",value))%"
                        : "\(index) 胜 · \(Int(value)) 轮")
                }
            }.frame(width: 352, alignment: .leading)
            if let best = row.matchups.first {
                Button { expanded = expanded == row.id ? nil : row.id } label: {
                    Text("对阵 \(arenaClassZh(best.name))  \(String(format:"%.1f%%",best.winrate))   查看全部 ›")
                        .font(FSFont.ui(13)).foregroundStyle(FS.accent)
                }.buttonStyle(.plain).popover(isPresented:Binding(get:{ expanded == row.id },set:{ if !$0 { expanded = nil } })) {
                    VStack(alignment:.leading,spacing:8) {
                        Text(arenaClassZh(row.heroClass)+" · 对阵胜率").bold()
                        ForEach(row.matchups,id:\.name) { match in
                            HStack {
                                Text(arenaClassZh(match.name)).frame(width:90,alignment:.leading)
                                Text("\(match.games.formatted()) 场").frame(width:110,alignment:.trailing)
                                Text(String(format:"%.1f%%",match.winrate)).frame(width:72,alignment:.trailing)
                            }.monospacedDigit()
                        }
                    }.padding(16)
                }
            } else { Text(row.howToPlay ?? "–").foregroundStyle(FS.textDim) }
            Spacer(minLength:0)
        }
        .padding(.horizontal, 16).frame(height: 62)
        .background(FS.surface.opacity(0.30), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
    }
}
