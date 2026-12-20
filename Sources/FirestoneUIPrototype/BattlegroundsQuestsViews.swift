import SwiftUI

struct BattlegroundsQuestsView: View {
    @EnvironmentObject private var backend: BattlegroundsQuestsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                menu(bindingForMode, BGTierMode.allCases.map(\.rawValue), 100)
                if backend.mode == .quests {
                    menu($backend.questRank, backend.questRankOptions, 120)
                    menu($backend.questTime, backend.questTimeOptions, 125)
                } else {
                    menu($backend.rewardRank, backend.rewardRankOptions, 145)
                    menu($backend.rewardTime, backend.rewardTimeOptions, 120)
                }
                Spacer()
                if backend.mode == .quests {
                    menu($backend.groupBy, ["Tier", "None"], 90)
                } else {
                    Text("Last updated Less than an hour ago - Total games 77,995")
                        .font(.system(size: 12)).foregroundStyle(FS.accent.opacity(0.75))
                }
                TextField(backend.mode == .quests ? "Search quest..." : "Search reward...", text: $backend.query)
                    .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(FS.textBright)
                    .padding(.horizontal, 9).frame(width: 175, height: 28)
                    .background(FS.background.opacity(0.35), in: RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.5), lineWidth: 1))
            }
            if backend.mode == .quests { questTable } else { rewardTable }
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }

    private var bindingForMode: Binding<String> {
        Binding(get: { backend.mode.rawValue }, set: { backend.mode = BGTierMode(rawValue: $0) ?? .quests })
    }

    private var questTable: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Quest").frame(width: 430, alignment: .leading)
                    Text("Avg. Turns to Complete").frame(maxWidth: .infinity, alignment: .leading)
                }.font(.system(size: 14)).foregroundStyle(FS.text).padding(.horizontal, 16).frame(height: 34)
                ForEach(backend.questTiers, id: \.name) { group in
                    Text(group.name).font(.system(size: 20, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 1)
                    ForEach(group.quests) { quest in
                        HStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x36556f)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 45, height: 45)
                                    .overlay(Text(String(quest.name.prefix(1))).font(.system(size: 18, weight: .bold)).foregroundStyle(FS.background))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(quest.name).font(.system(size: 17, weight: .medium)).foregroundStyle(FS.accent)
                                    Text("\(quest.games.formatted()) games").font(.system(size: 12)).foregroundStyle(FS.textDim)
                                }
                            }.frame(width: 430, alignment: .leading)
                            Text(String(format: "%.2f", quest.avgTurns)).font(.system(size: 18)).monospacedDigit().foregroundStyle(FS.textBright)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 16).frame(height: 72)
                        .background(FS.surface.opacity(0.32), in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
                    }
                }
                if backend.filteredQuests.isEmpty { Text("No quests match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private var rewardTable: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Quest reward").frame(width: 430, alignment: .leading)
                    Text("Avg. Placement").frame(maxWidth: .infinity, alignment: .leading)
                }.font(.system(size: 14)).foregroundStyle(FS.text).padding(.horizontal, 16).frame(height: 34)
                ForEach(backend.rewardTiers, id: \.name) { group in
                    Text(group.name).font(.system(size: 20, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8).padding(.bottom, 1)
                    ForEach(group.rewards) { reward in
                        HStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Circle().fill(LinearGradient(colors: [FS.accent, Color(hex: 0x4d3c65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 45, height: 45)
                                    .overlay(Text(String(reward.name.prefix(1))).font(.system(size: 18, weight: .bold)).foregroundStyle(FS.background))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(reward.name).font(.system(size: 17, weight: .medium)).foregroundStyle(FS.accent)
                                    Text("\(reward.games.formatted()) games").font(.system(size: 12)).foregroundStyle(FS.textDim)
                                }
                            }.frame(width: 430, alignment: .leading)
                            Text(String(format: "%.2f", reward.avgPlacement)).font(.system(size: 18)).monospacedDigit().foregroundStyle(FS.textBright)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 16).frame(height: 72)
                        .background(FS.surface.opacity(0.32), in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.4), lineWidth: 1))
                    }
                }
                if backend.filteredRewards.isEmpty { Text("No rewards match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private func menu(_ selection: Binding<String>, _ options: [String], _ width: CGFloat) -> some View {
        Menu {
            ForEach(options, id: \.self) { option in Button(option) { selection.wrappedValue = option } }
        } label: {
            HStack(spacing: 10) {
                Text(selection.wrappedValue).font(.system(size: 13)).foregroundStyle(FS.textBright).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "triangle.fill").font(.system(size: 6)).rotationEffect(.degrees(180)).foregroundStyle(FS.accent)
            }
            .padding(.horizontal, 10).frame(width: width, height: 30)
            .background(FS.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.lineStrong, lineWidth: 1))
        }.menuStyle(.borderlessButton).fixedSize()
    }
}
