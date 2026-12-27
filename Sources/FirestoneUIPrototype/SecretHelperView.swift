import SwiftUI

enum SecretMode: String {
    case standard, wild, arena

    init?(format: String) {
        switch format.lowercased() {
        case "standard", "标准", "标准模式": self = .standard
        case "wild", "狂野", "狂野模式": self = .wild
        case "arena", "竞技场": self = .arena
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .standard: return "标准"
        case .wild: return "狂野"
        case .arena: return "竞技场"
        }
    }
}

extension LiveMatch {
    // Arena logs can report FT_WILD or FT_STANDARD. Use the match type first.
    var secretMode: SecretMode? { isArena ? .arena : SecretMode(format:format) }
}

struct FirestoneSecretConfig: Codable {
    let mode: String
    let secrets: [FirestoneSecretEntry]
}

struct FirestoneSecretEntry: Codable {
    let cardId: String
    let isTavish: Bool
    let mode: String
    let playerClass: String
}

struct SecretCandidate: Identifiable {
    let id: String
    let name: String
    let cost: Int
    let rarity: String?
    let invalidReasons: [String]
    let playerClass: String
    let school: String?
    let schoolCount: Int
    let affinity: Int

    var hint: String {
        var lines = [isPossible ? "可能的奥秘" : "已排除"]
        lines.append([arenaClassZh(playerClass),school].compactMap { $0 }.joined(separator:" · "))
        if let school, schoolCount > 0 { lines.append("对手已使用 \(schoolCount) 张\(school)法术，仅供排序参考") }
        lines += invalidReasons.map(SecretHelperEngine.observationLabel)
        return lines.joined(separator:"\n")
    }

    var isPossible: Bool { invalidReasons.isEmpty }
}

@MainActor
enum SecretHelperEngine {
    static let config: [FirestoneSecretConfig] = {
        for root in FSResources.roots {
            if let data = try? Data(contentsOf: root.appendingPathComponent("SecretConfig.json")),
               let parsed = try? JSONDecoder().decode([FirestoneSecretConfig].self, from: data) {
                return parsed
            }
        }
        return []
    }()

    static func candidates(mode: SecretMode, opponentClass: String, observations: [String],
                           library: ReferenceLibraryBackend) -> [SecretCandidate] {
        let context = SecretContext(mode:mode, hero:opponentClass, observations:observations)
        return candidates(context,library:library)
    }

    static func entries(for context:SecretContext) -> [FirestoneSecretEntry] {
        let entries = config.first { $0.mode == context.mode.rawValue }?.secrets ?? []
        return entries.filter { entry in context.slots.contains { $0.accepts(entry) } }
    }

    static func candidates(_ context:SecretContext, library:ReferenceLibraryBackend) -> [SecretCandidate] {
        let entries = entries(for:context)
        let localized = ZhCardIndex.shared.cards
        var result: [SecretCandidate] = []
        var seen = Set<String>()
        for entry in entries where seen.insert(entry.cardId).inserted {
            let slots = context.slots.filter { $0.accepts(entry) }
            guard !slots.isEmpty else { continue }
            let id = entry.cardId
            let base = library.secretCards[id]
            guard let card = localized[id]?.reference(base) ?? base else { continue }
            // Keep a candidate if even one compatible secret has not been tested.
            let tests = slots.map { slot in slot.tests.filter { SecretRules.excluded[$0]?.contains(id) == true } }
            let reasons = tests.contains(where: { $0.isEmpty }) ? [] : Set(tests.flatMap { $0 }).sorted()
            let school = card.spellSchool?.uppercased() ?? ""
            let cls = entry.playerClass
            result.append(SecretCandidate(id:id, name:card.name, cost:card.cost ?? 0, rarity:card.rarity,
                invalidReasons:reasons, playerClass:cls, school:SecretContext.schoolNames[school],
                schoolCount:context.schools[school] ?? 0,
                affinity:cls == context.hero ? 2 : (context.offClasses.contains(cls) ? 1 : 0)))
        }
        return result.sorted { a, b in
            if a.isPossible != b.isPossible { return a.isPossible }
            if a.affinity != b.affinity { return a.affinity > b.affinity }
            if a.schoolCount != b.schoolCount { return a.schoolCount > b.schoolCount }
            if a.cost != b.cost { return a.cost < b.cost }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    nonisolated static func observationLabel(_ observation: String) -> String {
        let action: String
        let requiresRoom = observation.hasSuffix("_no_trigger_room")
        let test = requiresRoom ? String(observation.dropLast(5)) : observation
        switch test {
        case "spell_with_minion": action = "我方施放法术后有随从在场"
        case "spell_hand_space": action = "我方施放法术，对方手牌有空位"
        case "minion_hand_space": action = "我方打出随从，对方手牌有空位"
        case "four_minions": action = "我方打出随从后有至少四个随从"
        case "healthy_minion": action = "我方打出随从后生命值高于 1"
        case "new_card_played": action = "我方打出本回合入手的牌"
        case "second_draw": action = "我方本回合第二次抽牌"
        case "adjacent_attack": action = "我方随从攻击对方英雄且有相邻随从"
        case "unshielded_attack": action = "对方无圣盾的随从受到攻击"
        case "spell_enemy_board": action = "我方施放法术时对方有随从在场"
        case "mana_spent": action = "我方耗尽法力值"
        case "end_empty_mana": action = "我方结束回合时没有剩余法力值，对方有空位"
        case "attack_with_alternate": action = "对方英雄受到攻击且有其他目标"
        case "large_hit": action = "我方随从攻击时造成至少 3 点伤害"
        case "death_with_space": action = "对方随从死亡且场上有空位"
        case "death_hand_space": action = "对方随从死亡且手牌有空位"
        case "death_with_survivor": action = "对方随从死亡后还有其他随从"
        case "death_next_turn": action = "对方随从在打出后的下一回合死亡"
        case "played_before_end": action = "我方使用卡牌后结束回合"
        case "start_with_room": action = "对方回合开始时有随从和空位"
        case "start_with_two": action = "对方回合开始时有至少两个随从和空位"
        case "targeted_spell": action = "我方以随从为目标施放法术"
        case "minion_face_no_trigger": action = "我方随从攻击对方英雄"
        case "spell_cast_no_trigger": action = "我方施放法术"
        case "minion_played_no_trigger": action = "我方打出随从"
        case "hero_attacked_no_trigger": action = "对方英雄受到攻击"
        case "minion_attacked_no_trigger": action = "对方随从受到攻击"
        case "any_attack_no_trigger": action = "我方随从发起攻击"
        case "hero_damaged_no_trigger": action = "对方英雄受到伤害"
        case "friendly_minion_died_no_trigger": action = "对方随从死亡"
        case "turn_end_no_trigger": action = "我方回合结束"
        case "turn_start_no_trigger": action = "对方回合开始"
        case "hero_power_used_no_trigger": action = "我方使用英雄技能"
        case "three_cards_no_trigger": action = "我方在一回合内使用三张牌"
        case "weapon_played_no_trigger": action = "我方装备武器"
        default: return "未触发奥秘"
        }
        return action + (requiresRoom ? "，对方有空位" : "") + "，未触发奥秘"
    }

}

private struct SecretDetailHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct SecretActiveRowMidYKey: PreferenceKey {
    static let defaultValue: CGFloat = -1
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

struct SecretHelperOverlay: View {
    @Environment(\.trackerTheme) private var theme
    static func height(count:Int,folded:Bool) -> CGFloat {
        let style = TrackerTheme.constructed
        return folded ? 36 : min(620,61+(style.rowHeight+style.rowGap)*CGFloat(max(1,count)))
    }
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    let context: SecretContext
    let secretCount: Int
    var onFold: ((Bool) -> Void)? = nil
    @Binding var hoveredId: String?
    @Binding var pinnedId: String?
    var externalDetail: ((String?,CGFloat) -> Void)? = nil

    @State private var collapsed = false
    @State private var activeRowMidY: CGFloat?
    @State private var detailHeight: CGFloat = 408

    private var candidates: [SecretCandidate] {
        SecretHelperEngine.candidates(context,library:refLib)
    }

    private var activeId: String? { pinnedId ?? hoveredId }

    var body: some View {
        let items = candidates
        let active = items.first(where: { $0.id == activeId })
        VStack(alignment: .leading, spacing: theme.rowGap) {
            header
            if !collapsed {
                if items.isEmpty {
                    Text("\(context.mode.label)暂无匹配的奥秘")
                        .font(FSFont.ui(10)).foregroundStyle(theme.text).padding(6)
                } else {
                    ForEach(items) { candidate in
                        candidateRow(candidate)
                    }
                    footer(items)
                }
            }
        }
        .padding(.horizontal, theme.inset).padding(.top, 4).padding(.bottom, 5)
        .frame(width: 247, alignment: .leading)
        .animation(.easeOut(duration: 0.15), value: collapsed)
        .background(theme.surface,in:RoundedRectangle(cornerRadius:theme.inset))
        .coordinateSpace(name: "secretHelper")
        .onPreferenceChange(SecretActiveRowMidYKey.self) { y in
            if y > 0 { activeRowMidY = y }
            externalDetail?(activeId,y)
        }
        .onChange(of:items.map(\.id)) { ids in
            if let activeId, !ids.contains(activeId) { pinnedId = nil; hoveredId = nil }
        }
        .onChange(of:activeId) { id in externalDetail?(id,activeRowMidY ?? -1) }
        .overlay(alignment: .topLeading) {
            if externalDetail == nil, let active {
                TrackerCardDetailOverlay(name: active.name, cardID: active.id, tokenIDs: [])
                    .background(GeometryReader { g in
                        Color.clear.preference(key: SecretDetailHeightKey.self, value: g.size.height)
                    })
                    .onPreferenceChange(SecretDetailHeightKey.self) { h in if h > 0 { detailHeight = h } }
                    .offset(x: 150, y: (activeRowMidY ?? 90) - detailHeight / 2)
                    .allowsHitTesting(false)
                    .zIndex(30)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("奥秘助手").font(FSFont.ui(13, weight: .medium)).foregroundStyle(.white)
            Spacer(minLength: 0)
            Text(context.mode.label).font(FSFont.ui(10)).foregroundStyle(theme.text).padding(.horizontal,6)
            Text("\(secretCount) 个奥秘").font(FSFont.ui(10)).foregroundStyle(theme.text.opacity(0.8))
            Button { toggleMinimized() } label: {
                Image(systemName: collapsed ? "plus" : "minus").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.text)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .help(collapsed ? "展开奥秘助手" : "收起奥秘助手")
        }
        .padding(.horizontal, 4).frame(height: 26)
    }

    /// Minimize to just the header line. Also clear hover/pin state so the
    /// detail overlay cannot stay open after collapsing.
    private func toggleMinimized() {
        withAnimation(.easeOut(duration: 0.15)) { collapsed.toggle() }
        onFold?(collapsed)
        if collapsed {
            hoveredId = nil
            pinnedId = nil
            activeRowMidY = nil
        }
    }

    private func rowHint(_ candidate:SecretCandidate) -> String? {
        if candidate.affinity < 2 { return arenaClassZh(candidate.playerClass) }
        return candidate.schoolCount > 0 ? candidate.school : nil
    }

    private func candidateRow(_ candidate: SecretCandidate) -> some View {
        let focused = activeId == candidate.id
        return FirestoneDeckCardRow(artID: candidate.id, cost: candidate.cost, name: candidate.name, count: 1,
                                    isLegendary: (candidate.rarity ?? "").lowercased() == "legendary",
                                    rarity: candidate.rarity, height: theme.rowHeight, secretHint: rowHint(candidate), highlighted: focused,
                                    onHoverChange: { inside in
            guard pinnedId == nil else { return }
            if inside { hoveredId = candidate.id }
            else if hoveredId == candidate.id { hoveredId = nil }
        }, forceHover: focused)
            .opacity(candidate.isPossible ? 1 : 0.30)
            .zIndex(focused ? 2 : 0)
            .onTapGesture {
                if pinnedId == candidate.id { pinnedId = nil; hoveredId = nil }
                else { pinnedId = candidate.id; hoveredId = candidate.id }
            }
            .help(candidate.hint)
            .background {
                if focused {
                    GeometryReader { geo in
                        Color.clear.preference(key: SecretActiveRowMidYKey.self,
                                               value: geo.frame(in: .named(externalDetail == nil ? "secretHelper" : "liveSecrets")).midY)
                    }
                }
            }
    }

    private func footer(_ items: [SecretCandidate]) -> some View {
        let invalid = items.filter { !$0.isPossible }
        return HStack(spacing: 4) {
            Text("可能 \(items.count - invalid.count) 个").font(FSFont.ui(9, weight: .semibold)).foregroundStyle(TrackerColors.win)
            if invalid.isEmpty {
                Text("· 暂无排除").font(FSFont.ui(9)).foregroundStyle(theme.text.opacity(0.75))
            } else {
                Text("· 已排除 \(invalid.count) 个").font(FSFont.ui(9)).foregroundStyle(TrackerColors.loss)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5).padding(.top, 2)
        .help("同职业优先，同派系仅影响排序。未满足触发条件时保留候选。")
    }
}
