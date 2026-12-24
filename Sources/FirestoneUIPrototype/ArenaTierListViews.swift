import SwiftUI

struct ArenaTierListView: View {
    @EnvironmentObject private var backend: ArenaTierListBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.arenaType, options: backend.arenaOptions, width: 150)
                FSFilterMenu(selection: $backend.patchFilter, options: backend.patchOptions, width: 130)
                Toggle("使用职业图标", isOn: $backend.useClassIcons)
                    .toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(13)).foregroundStyle(FS.text)
                Spacer()
                Text("本机对局 · \(backend.totalGames.formatted())")
                    .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
            }.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { tierList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private var tierList: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 0) {
                    Text("职业").frame(width: 330, alignment: .leading)
                    Text("胜率").frame(width: 120, alignment: .leading)
                    Text("胜场分布").frame(width: 430, alignment: .leading)
                    Text("玩法").frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(FSFont.ui(14)).foregroundStyle(FS.text).padding(.horizontal, 16).frame(height: 30)

                if backend.tiers.isEmpty { Text("暂无可用于评级的本机对局。").foregroundStyle(FS.textDim).padding() }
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
                    Text(row.heroClass).font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent)
                    Text("\(row.games.formatted()) 场").font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                }
            }.frame(width: 330, alignment: .leading)
            Text(row.winrateLabel).font(FSFont.ui(17)).monospacedDigit().foregroundStyle(FS.textBright)
                .frame(width: 120, alignment: .leading)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(row.winsProfile.enumerated()), id: \.offset) { index, value in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xcba0c9).opacity(0.85))
                            .frame(width: 23, height: max(2, CGFloat(value / maxProfile) * 34))
                        Text("\(index)").font(FSFont.ui(9)).foregroundStyle(FS.textDim)
                    }
                }
            }.frame(width: 430, alignment: .center)
            Text(row.howToPlay ?? "").font(FSFont.ui(13)).foregroundStyle(FS.text).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16).frame(height: 82)
        .background(FS.surface.opacity(0.30), in: RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
    }
}
