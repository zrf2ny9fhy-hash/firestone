import SwiftUI

/// Mirrors Firestone's `filter-dropdown` CSS:
/// Open Sans 13, 30px height, rgba(255,255,255,0.08) background,
/// 1px #841063 border, 30px right caret in #dfb3d3.
@MainActor final class FSFilterMenuCoordinator: ObservableObject {
    static let shared = FSFilterMenuCoordinator()
    @Published var openMenuID: UUID?
}

struct FSFilterMenu: View {
    @Binding var selection: String
    let options: [String]
    var width: CGFloat = 155
    var iconProvider: ((String) -> NSImage?)? = nil
    @State private var menuID = UUID()
    @StateObject private var coordinator = FSFilterMenuCoordinator.shared
    private var isOpen: Bool { coordinator.openMenuID == menuID }

    private func modeLabel(_ raw:String) -> String {
        let names = [
            "All":"全部","Standard":"标准","Wild":"狂野","All upgrades":"全部练度","Missing upgrades":"未满练度","Fully upgraded":"满练度",
            "Owned and missing":"已拥有和缺失的","Owned only":"已拥有","Missing only":"缺失",
            "All Arena":"全部竞技模式","Underground Arena":"地下竞技场","Arena":"竞技场","Arena Legacy":"旧版竞技场",
            "Patch 37.2.2":"补丁 37.2.2","All regions":"所有地区","All time":"全部时间","Current season":"本赛季",
            "Past 3 days":"最近 3 天","Past 7 days":"最近 7 天","Past 30 days":"最近 30 天",
            "All classes":"所有职业","All card types":"所有卡牌类型","All card classes":"所有卡牌职业",
            "Only neutral":"仅中立","Exclude neutral":"排除中立","11+ wins":"11 胜以上","12+ wins":"12 胜以上",
            "Battlegrounds":"酒馆战棋","Battlegrounds Duos":"双打战棋","All ranks":"全部分段",
            "Minions":"随从","Spells":"法术","All turns":"所有回合","Group per day":"按天汇总","Show each match":"显示每局",
            "Death Knight":"死亡骑士","Demon Hunter":"恶魔猎手","Druid":"德鲁伊","Hunter":"猎人","Mage":"法师","Paladin":"圣骑士",
            "Priest":"牧师","Rogue":"潜行者","Shaman":"萨满祭司","Warlock":"术士","Warrior":"战士","Neutral":"中立",
            "Minion":"随从","Spell":"法术","Weapon":"武器","Legendary":"传说","Rare":"稀有","Epic":"史诗","Common":"普通"
        ]
        return names[raw] ?? raw
    }
    private let textColor = Color(hex: 0xdfb3d3)
    private let borderColor = Color(hex: 0x841063)
    private let menuBackground = Color(hex: 0x1e0116)

    var body: some View {
        Button {
            coordinator.openMenuID = isOpen ? nil : menuID
        } label: {
            HStack(spacing: 6) {
                if let icon = iconProvider?(selection) {
                    Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 20, height: 20)
                }
                Text(modeLabel(selection))
                    .font(FSFont.ui(13))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Image(systemName: "triangle.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(textColor)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .frame(width: 30, height: 30)
            }
            .padding(.leading, 10)
            .frame(width: width, height: 30)
            .background(Color.white.opacity(0.08))
            .overlay(Rectangle().stroke(borderColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if isOpen {
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(menuBackground)
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(options, id: \.self) { option in
                                Button {
                                    selection = option
                                    coordinator.openMenuID = nil
                                } label: {
                                    HStack {
                                        if let icon = iconProvider?(option) {
                                            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 18, height: 18)
                                        }
                                        Text(modeLabel(option))
                                            .font(FSFont.ui(13))
                                            .foregroundStyle(textColor)
                                            .lineLimit(1).minimumScaleFactor(0.72)
                                        Spacer(minLength: 0)
                                        if option == selection {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(Color(hex: 0xce73b4))
                                        }
                                    }
                                    .padding(.horizontal, 9)
                                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                                    .background(option == selection ? Color(hex: 0x5f0b47) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(width: width, height: min(CGFloat(max(1, options.count)) * 30, 360), alignment: .topLeading)
                .overlay(Rectangle().stroke(borderColor, lineWidth: 1))
                .clipShape(Rectangle())
                .offset(y: 29)
            }
        }
        .zIndex(isOpen ? 1000 : 0)
        .onDisappear { if isOpen { coordinator.openMenuID = nil } }
        .onExitCommand { if isOpen { coordinator.openMenuID = nil } }
    }
}

/// Firestone-style sortable column heading: title + stacked up/down carets.
struct FSSortHeader: View {
    let title: String
    let ascending: Bool
    var fontSize: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(FSFont.ui(fontSize)).foregroundStyle(FS.text)
                VStack(spacing: 1) {
                    Image(systemName: "triangle.fill").font(.system(size: 5))
                        .rotationEffect(.degrees(0))
                        .foregroundStyle(FS.textBright.opacity(0.85))
                    Image(systemName: "triangle.fill").font(.system(size: 5))
                        .rotationEffect(.degrees(180))
                        .foregroundStyle(FS.textBright.opacity(0.85))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) sort \(ascending ? "ascending" : "descending")")
    }
}
