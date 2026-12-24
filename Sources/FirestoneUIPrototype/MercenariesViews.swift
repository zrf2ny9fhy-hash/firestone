import SwiftUI

struct MercenariesProgressionView: View {
    @EnvironmentObject private var backend: MercenariesBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.upgradeFilter, options: backend.upgradeOptions, width: 160)
                FSFilterMenu(selection: $backend.ownershipFilter, options: backend.ownershipOptions, width: 170)
                Button("导入佣兵 JSON") { ProgressFile.choose { backend.update($0) } }
                Text(backend.issue).foregroundStyle(FS.loss)
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("搜索佣兵…", text: $backend.searchText).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }
                .padding(.horizontal, 10).frame(width: 260, height: 30)
                .background(Color.white.opacity(0.08))
                .overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { progressionTable }
        }
        .padding(.horizontal, 24).padding(.top, 2)

    }

    private var progressionTable: some View {
        FSPageScroll {
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    Text("等级").frame(width: 38, alignment: .leading)
                    Text("身份").frame(width: 66, alignment: .leading)
                    FSSortHeader(title: "名称", ascending: backend.nameAscending, fontSize: 13) { backend.toggleNameSort() }
                        .frame(width: 180, alignment: .leading)
                    Text("经验").frame(width: 105, alignment: .leading)
                    Text("剩余硬币").frame(width: 58, alignment: .trailing)
                    Text("升级所需").frame(width: 69, alignment: .trailing)
                    Text("还需获取").frame(width: 70, alignment: .trailing)
                    Text("已完成任务").frame(width: 84, alignment: .center)
                    Text("技能").frame(width: 140, alignment: .center)
                    Text("装备").frame(maxWidth: .infinity, alignment: .center)
                }
                .font(FSFont.ui(12)).foregroundStyle(FS.textDim).frame(height: 38).padding(.horizontal, 14)

                ForEach(backend.filteredRows) { row in mercenaryRow(row) }
                if backend.filteredRows.isEmpty { Text(backend.rows.isEmpty ? "尚未接入个人佣兵进度，请导入本机记录。" : "没有符合筛选条件的佣兵。").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private func mercenaryRow(_ row: MercenaryProgressionRow) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: "\(row.level)").font(FSFont.ui(14, weight: .bold)).monospacedDigit().foregroundStyle(FS.textBright)
                .frame(width: 38, alignment: .leading)
            HStack(spacing: 4) {
                Image(systemName: roleSymbol(row.role)).font(.system(size: 12)).foregroundStyle(roleColor(row.role))
                Text(row.role).font(FSFont.ui(10)).foregroundStyle(FS.textDim).lineLimit(1)
            }.frame(width: 66, alignment: .leading)
            HStack(spacing: 8) {
                Circle().fill(LinearGradient(colors: [FS.accent, FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 30, height: 30)
                    .overlay(Text(String(row.name.prefix(1))).font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.background))
                Text(row.name).font(FSFont.ui(14, weight: .medium)).foregroundStyle(row.owned ? FS.accent : FS.textDim).lineLimit(1)
            }.frame(width: 180, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(row.xp).font(FSFont.ui(11)).foregroundStyle(FS.text)
                Rectangle().fill(FS.line).frame(height: 3).overlay(alignment: .leading) {
                    Rectangle().fill(FS.accent).frame(width: row.maxLevel ? 72 : 0)
                }.frame(width: 72)
            }.frame(width: 105, alignment: .leading)
            coinColumn(row.coinsLeft).frame(width: 58, alignment: .trailing)
            coinColumn(row.coinsNeeded).frame(width: 69, alignment: .trailing)
            coinColumn(row.coinsToFarm).frame(width: 70, alignment: .trailing)
            Text(row.taskLabel).font(FSFont.ui(13, weight: row.maxedTasks ? .semibold : .regular)).foregroundStyle(row.maxedTasks ? FS.accent : FS.text)
                .frame(width: 84, alignment: .center)
            HStack(spacing: 4) { ForEach(Array(row.abilityProgress.enumerated()), id: \.offset) { i, v in abilityCircle(v, lower: row.abilityLevels[i]) } }.frame(width: 140)
            HStack(spacing: 6) { ForEach(Array(row.equipmentLevels.enumerated()), id: \.offset) { i, v in equipmentBadge(v, seed: i) } }.frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 14).frame(height: 58)
        .background(FS.surface.opacity(0.34))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.4)).frame(height: 1) }
    }

    private func coinColumn(_ value: Int) -> some View {
        VStack(spacing: 1) {
            Image(systemName: "circle.fill").font(.system(size: 19)).foregroundStyle(FS.text.opacity(0.65)).overlay(Image(systemName: "seal.fill").font(.system(size: 11)).foregroundStyle(FS.surface))
            Text(verbatim: "\(value)").font(FSFont.ui(10)).monospacedDigit().foregroundStyle(FS.text)
        }
    }

    private func abilityCircle(_ top: Int, lower: Int) -> some View {
        ZStack {
            Circle().fill(FS.surfaceRaised.opacity(0.7)).frame(width: 32, height: 32)
                .overlay(Circle().stroke(FS.accent.opacity(0.5), lineWidth: 1))
            VStack(spacing: -5) { Text(verbatim: "\(top)").font(FSFont.ui(10, weight: .bold)); Text(verbatim: "\(lower)").font(FSFont.ui(10)).foregroundStyle(FS.text) }
                .foregroundStyle(FS.textBright)
        }.frame(width: 34)
    }

    private func equipmentBadge(_ level: Int, seed: Int) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(seed % 2 == 0 ? FS.surfaceRaised : Color(hex: 0x43566f)).frame(width: 28, height: 28)
            .overlay(Text(verbatim: "\(level)").font(FSFont.ui(10, weight: .bold)).foregroundStyle(FS.textBright))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.4), lineWidth: 1))
    }

    private func roleSymbol(_ role: String) -> String {
        switch role { case "Fighter": return "flame.fill"; case "Protector": return "shield.fill"; default: return "sparkles" }
    }
    private func roleColor(_ role: String) -> Color {
        switch role { case "Fighter": return FS.win; case "Protector": return FS.accent; default: return Color(hex: 0x9d80c8) }
    }
}

struct MercenariesTeamsView: View {
    @EnvironmentObject private var backend: MercenariesBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FSFilterMenu(selection: $backend.teamRegion, options: backend.teamRegionOptions, width: 170)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 250), spacing: 14)], spacing: 14) {
                        ForEach(backend.filteredTeams) { team in teamCard(team) }
                    }
                    if backend.filteredTeams.isEmpty { Text("No PvP teams for this region.").foregroundStyle(FS.textDim).padding(.top, 40) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)

    }

    private func teamCard(_ team: MercenaryTeam) -> some View {
        VStack(spacing: 8) {
            Text(team.name).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
            VStack(spacing: 4) {
                HStack(spacing: 4) { ForEach(Array(team.members.prefix(3).enumerated()), id: \.offset) { i, name in memberCircle(name, i) } }
                HStack(spacing: 4) { ForEach(Array(team.members.dropFirst(3).enumerated()), id: \.offset) { i, name in memberCircle(name, i + 3) } }
            }
            Text(verbatim: "\(team.games) games").font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            Text(verbatim: "\(team.winRate)% win rate").font(FSFont.ui(14)).foregroundStyle(FS.accent)
            Text("Used: \(team.used)").font(FSFont.ui(14)).foregroundStyle(FS.text)
        }
        .padding(.vertical, 16).frame(maxWidth: .infinity, minHeight: 224)
        .background(FS.surface.opacity(0.4))
        .overlay(Rectangle().stroke(FS.line.opacity(0.7), lineWidth: 1))
    }

    private func memberCircle(_ name: String, _ index: Int) -> some View {
        Circle().fill(LinearGradient(colors: [index % 2 == 0 ? FS.accent : Color(hex: 0x8fc9ab), FS.surfaceRaised], startPoint: .top, endPoint: .bottom))
            .frame(width: 48, height: 48)
            .overlay(Text(String(name.prefix(1))).font(FSFont.ui(16, weight: .bold)).foregroundStyle(FS.background))
            .overlay(Circle().stroke(FS.accent.opacity(0.8), lineWidth: 2))
    }
}
