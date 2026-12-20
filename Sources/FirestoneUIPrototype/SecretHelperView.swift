import SwiftUI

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
    let text: String
    let invalidReasons: [String]

    var isPossible: Bool { invalidReasons.isEmpty }
}

@MainActor
enum SecretHelperEngine {
    static let config: [FirestoneSecretConfig] = {
        let fm = FileManager.default
        for root in FSResources.roots {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where url.lastPathComponent == "SecretConfig.json" {
                if let data = try? Data(contentsOf: url),
                   let parsed = try? JSONDecoder().decode([FirestoneSecretConfig].self, from: data) {
                    return parsed
                }
            }
        }
        return []
    }()

    static func candidates(mode: String, opponentClass: String, observations: [String],
                           library: ReferenceLibraryBackend) -> [SecretCandidate] {
        let normalizedMode = mode.lowercased() == "wild" ? "wild" : "standard"
        let normalizedClass = opponentClass.lowercased()
        let ids = config.first(where: { $0.mode == normalizedMode })?.secrets
            .filter { $0.playerClass == normalizedClass }
            .map(\.cardId) ?? []

        var result: [SecretCandidate] = []
        var seen = Set<String>()
        for id in ids where seen.insert(id).inserted {
            guard let card = library.cards.first(where: { $0.id == id }) else { continue }
            let text = card.text ?? ""
            let reasons = observations.filter { invalidates(text: text, observation: $0) }
            result.append(SecretCandidate(id: id, name: card.name, cost: card.cost ?? 0,
                                          rarity: card.rarity, text: text, invalidReasons: reasons))
        }
        return result.sorted { a, b in
            if a.isPossible != b.isPossible { return a.isPossible }
            if a.cost != b.cost { return a.cost < b.cost }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// A failure-to-trigger observation rules out any secret whose trigger text matches the
    /// observed action. This is the same elimination model as Firestone's secret parsers,
    /// ported to small text classifiers so it works for every class in secrets_config.json.
    static func invalidates(text: String, observation: String) -> Bool {
        let t = normalized(text)
        switch observation {
        case "spell_cast_no_trigger":
            return t.contains("casts a spell") || t.contains("spell on a minion") || t.contains("施放一个法术") || t.contains("施放法术") || t.contains("随从为目标") || t.contains("法术为一个随从")
        case "minion_played_no_trigger":
            return t.contains("plays a minion") || t.contains("plays another") || t.contains("使用一张随从牌") || t.contains("使用一张随从")
        case "hero_attacked_no_trigger":
            return t.contains("hero is attacked") || t.contains("attacks your hero") || t.contains("英雄受到攻击") || t.contains("攻击你的英雄")
        case "minion_attacked_no_trigger":
            return t.contains("minion is attacked") || t.contains("minions is attacked") || t.contains("随从受到攻击")
        case "any_attack_no_trigger":
            return t.contains("enemy minion attacks") || t.contains("an enemy minion attacks") || t.contains("an enemy attacks") || t.contains("敌方随从攻击") || t.contains("敌人攻击")
        case "hero_damaged_no_trigger":
            return t.contains("hero takes damage") || t.contains("hero takes fatal damage") || t.contains("英雄受到伤害") || t.contains("英雄将要承受致命伤害")
        case "friendly_minion_died_no_trigger":
            return t.contains("friendly minion dies") || t.contains("one of your minions dies") || t.contains("minion dies") || t.contains("友方随从死亡") || t.contains("随从死亡")
        case "turn_end_no_trigger":
            return t.contains("turn ends") || t.contains("turn end") || t.contains("ends their turn") || t.contains("end of your opponent's turn") || t.contains("回合结束")
        case "turn_start_no_trigger":
            return t.contains("your turn starts") || t.contains("你的回合开始")
        case "hero_power_used_no_trigger":
            return t.contains("hero power") || t.contains("英雄技能")
        case "three_cards_no_trigger":
            return t.contains("three cards") || t.contains("三张牌")
        case "weapon_played_no_trigger":
            return t.contains("weapon") || t.contains("武器")
        default:
            return false
        }
    }

    static func observationLabel(_ observation: String) -> String {
        switch observation {
        case "spell_cast_no_trigger": return "You cast a spell — no secret triggered"
        case "minion_played_no_trigger": return "You played a minion — no secret triggered"
        case "hero_attacked_no_trigger": return "Hero attacked — no secret triggered"
        case "minion_attacked_no_trigger": return "A friendly minion was attacked — no secret triggered"
        case "any_attack_no_trigger": return "An enemy minion attacked — no secret triggered"
        case "hero_damaged_no_trigger": return "Hero took damage — no secret triggered"
        case "friendly_minion_died_no_trigger": return "Friendly minion died — no secret triggered"
        case "turn_end_no_trigger": return "Turn ended — no secret triggered"
        case "turn_start_no_trigger": return "Turn started — no secret triggered"
        case "hero_power_used_no_trigger": return "Hero Power used — no secret triggered"
        case "three_cards_no_trigger": return "Three cards played in a turn — no secret triggered"
        case "weapon_played_no_trigger": return "Weapon played — no secret triggered"
        default: return observation
        }
    }

    private static func normalized(_ text: String) -> String {
        var t = text.lowercased().replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\n", with: " ")
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        return t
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
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    let mode: String
    let opponentClass: String
    let state: TrackerSecretHelperSeed
    @Binding var hoveredId: String?
    @Binding var pinnedId: String?
    var externalDetail: ((String?,CGFloat) -> Void)? = nil

    @State private var collapsed = false
    @State private var activeRowMidY: CGFloat?
    @State private var detailHeight: CGFloat = 408

    private var candidates: [SecretCandidate] {
        SecretHelperEngine.candidates(mode: mode, opponentClass: opponentClass,
                                      observations: state.observations, library: refLib)
    }

    private var activeId: String? { pinnedId ?? hoveredId }

    var body: some View {
        let items = candidates
        let active = items.first(where: { $0.id == activeId })
        VStack(alignment: .leading, spacing: 1) {
            header
            if !collapsed {
                if items.isEmpty {
                    Text("No secrets for \(opponentClass) in \(mode)")
                        .font(FSFont.ui(10)).foregroundStyle(TrackerColors.blue).padding(6)
                } else {
                    ForEach(items) { candidate in
                        candidateRow(candidate)
                    }
                    footer(items)
                }
            }
        }
        .padding(.horizontal, 4).padding(.top, 4).padding(.bottom, 5)
        .frame(width: 227, alignment: .leading)
        .animation(.easeOut(duration: 0.15), value: collapsed)
        .background(Color(hex: 0x07081F).opacity(0.90))
        .coordinateSpace(name: "secretHelper")
        .onPreferenceChange(SecretActiveRowMidYKey.self) { y in
            if y > 0 { activeRowMidY = y }
            externalDetail?(activeId,y)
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
            Text("Secret helper").font(FSFont.ui(13, weight: .medium)).foregroundStyle(.white)
            Spacer(minLength: 0)
            Text("1 secret").font(FSFont.ui(10)).foregroundStyle(TrackerColors.blue.opacity(0.8))
            Button { toggleMinimized() } label: {
                Image(systemName: collapsed ? "plus" : "minus").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(TrackerColors.blue)
                    .frame(width: 26, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .help(collapsed ? "Expand Secret helper" : "Minimize Secret helper")
        }
        .padding(.horizontal, 4).frame(height: 26)
    }

    /// Minimize to just the header line. Also clear hover/pin state so the
    /// detail overlay cannot stay open after collapsing.
    private func toggleMinimized() {
        withAnimation(.easeOut(duration: 0.15)) { collapsed.toggle() }
        if collapsed {
            hoveredId = nil
            pinnedId = nil
            activeRowMidY = nil
        }
    }

    private func candidateRow(_ candidate: SecretCandidate) -> some View {
        let focused = activeId == candidate.id
        return FirestoneDeckCardRow(artID: candidate.id, cost: candidate.cost, name: candidate.name, count: 1,
                                    isLegendary: (candidate.rarity ?? "").lowercased() == "legendary",
                                    rarity: candidate.rarity, height: 25, highlighted: focused,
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
            .help(candidate.isPossible
                  ? "Possible secret"
                  : "Ruled out: " + candidate.invalidReasons.map(SecretHelperEngine.observationLabel).joined(separator: "; "))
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
            Text("\(items.count - invalid.count) possible").font(FSFont.ui(9, weight: .semibold)).foregroundStyle(TrackerColors.win)
            if invalid.isEmpty {
                Text("· no secrets ruled out yet").font(FSFont.ui(9)).foregroundStyle(TrackerColors.blue.opacity(0.75))
            } else {
                Text("· \(invalid.count) ruled out").font(FSFont.ui(9)).foregroundStyle(TrackerColors.loss)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5).padding(.top, 2)
        .help(state.observations.map(SecretHelperEngine.observationLabel).joined(separator: "\n"))
    }
}
