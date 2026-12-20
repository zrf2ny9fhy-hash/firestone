import Foundation
import SwiftUI

struct DeckCard: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
    let rarity: String
    let isLegendary: Bool
}

struct DeckReplay: Identifiable, Hashable {
    let id: String
    let opponent: String
    let result: String
    let turn: Int
    let date: String
}

struct DeckSummary: Identifiable, Hashable {
    let id: String
    let deckName: String
    let archetype: String
    let heroClass: String
    let format: String
    let rank: String
    let totalGames: Int
    let totalWins: Int
    let daysAgo: Int
    let usedLabel: String
    let cards: [DeckCard]
    let replays: [DeckReplay]

    var winRate: Double { totalGames > 0 ? Double(totalWins) / Double(totalGames) * 100 : 0 }
    var winRateLabel: String { String(format: "%.2f%%", winRate) }

    static func == (lhs: DeckSummary, rhs: DeckSummary) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@MainActor
final class ConstructedBackend: ObservableObject {
    @Published var decks: [DeckSummary] = []
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var query = ""
    @Published var formatFilter = "全部格式"
    @Published var timeFilter = "全部时间"
    @Published var rankFilter = "全部段位"

    let formatOptions = ["全部格式", "标准", "狂野", "幻变"]
    let timeOptions = ["全部时间", "最近 30 天", "最近 7 天"]
    let rankOptions = ["全部段位", "钻石", "传说"]

    init() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--deck-query"), args.indices.contains(i + 1) { query = args[i + 1] }
        if args.contains("--empty-decks") { query = "__no_such_deck__" }
    }

    var filteredDecks: [DeckSummary] {
        decks.filter { deck in
            let formatOK = formatFilter == "全部格式" || deck.format == formatFilter
            let rankOK = rankFilter == "全部段位" || deck.rank == rankFilter
            let timeOK: Bool
            switch timeFilter {
            case "最近 7 天": timeOK = deck.daysAgo <= 7
            case "最近 30 天": timeOK = deck.daysAgo <= 30
            default: timeOK = true
            }
            let searchOK = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || deck.deckName.localizedCaseInsensitiveContains(query)
                || deck.archetype.localizedCaseInsensitiveContains(query)
                || deck.heroClass.localizedCaseInsensitiveContains(query)
            return formatOK && rankOK && timeOK && searchOK
        }
    }

    func clearFilters() {
        query = ""; formatFilter = "全部格式"; timeFilter = "全部时间"; rankFilter = "全部段位"
    }

    func loadIfNeeded() async {
        guard decks.isEmpty, !isLoading else { return }
        await reload()
    }

    func reload() async {
        isLoading = true
        loadError = nil
        do {
            try await Task.sleep(nanoseconds: 280_000_000)
            decks = MockDeckData.decks
        } catch {
            loadError = "模拟套牌服务加载失败。"
        }
        isLoading = false
    }
}

enum MockDeckData {
    static let rainbowCards: [DeckCard] = [
        .init(id: "c1", name: "Arcane Artificer", cost: 1, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c2", name: "Arcane Wyrm", cost: 1, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c3", name: "Discovery of Magic", cost: 1, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c4", name: "Flame Geyser", cost: 2, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c5", name: "Cosmic Keyboard", cost: 2, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c6", name: "Infinitize the Maxitude", cost: 2, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c7", name: "Prismatic Elemental", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c8", name: "Molten Rune", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c9", name: "Reverberations", cost: 3, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c10", name: "Cold Case", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c11", name: "Inquisitive Creation", cost: 4, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c12", name: "Volume Up", cost: 4, count: 2, rarity: "Common", isLegendary: false),
        .init(id: "c13", name: "Lady Naz'jar", cost: 5, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c14", name: "Star Power", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
        .init(id: "c15", name: "Wisdom of Norgannon", cost: 5, count: 2, rarity: "Epic", isLegendary: false),
        .init(id: "c16", name: "Norgannon", cost: 6, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c17", name: "Sif", cost: 6, count: 1, rarity: "Legendary", isLegendary: true),
        .init(id: "c18", name: "Elemental Inspiration", cost: 7, count: 2, rarity: "Common", isLegendary: false)
    ]

    static let replays: [DeckReplay] = [
        .init(id: "r1", opponent: "ironic", result: "胜", turn: 10, date: "2023年11月7日"),
        .init(id: "r2", opponent: "Marcellous", result: "胜", turn: 9, date: "2023年11月6日"),
        .init(id: "r3", opponent: "Dommer4", result: "负", turn: 8, date: "2023年11月5日"),
        .init(id: "r4", opponent: "NullSpace", result: "胜", turn: 13, date: "2023年11月4日"),
        .init(id: "r5", opponent: "ДикийВолк", result: "胜", turn: 7, date: "2023年11月3日"),
        .init(id: "r6", opponent: "Minimono", result: "胜", turn: 12, date: "2023年11月2日"),
        .init(id: "r7", opponent: "НужныйЗмей", result: "胜", turn: 9, date: "2023年11月1日"),
        .init(id: "r8", opponent: "God0Ex", result: "胜", turn: 8, date: "2023年10月31日")
    ]

    static let decks: [DeckSummary] = [
        .init(id: "d01", deckName: "Rainbow Mage", archetype: "Rainbow Mage", heroClass: "法师", format: "标准", rank: "传说", totalGames: 14, totalWins: 8, daysAgo: 0, usedLabel: "2023年11月7日", cards: rainbowCards, replays: replays),
        .init(id: "d02", deckName: "Totem Shaman", archetype: "Totem Shaman", heroClass: "萨满祭司", format: "标准", rank: "钻石", totalGames: 1, totalWins: 0, daysAgo: 1, usedLabel: "2023年11月6日", cards: [], replays: []),
        .init(id: "d03", deckName: "UUU Plague DK", archetype: "Plague Death Knight", heroClass: "死亡骑士", format: "标准", rank: "钻石", totalGames: 6, totalWins: 3, daysAgo: 8, usedLabel: "2023年10月30日", cards: [], replays: []),
        .init(id: "d04", deckName: "Custom Paladin2", archetype: "Custom Paladin", heroClass: "圣骑士", format: "标准", rank: "钻石", totalGames: 8, totalWins: 6, daysAgo: 11, usedLabel: "2023年10月27日", cards: [], replays: []),
        .init(id: "d05", deckName: "Unknown Druid", archetype: "Druid", heroClass: "德鲁伊", format: "狂野", rank: "钻石", totalGames: 2, totalWins: 0, daysAgo: 13, usedLabel: "2023年10月25日", cards: [], replays: []),
        .init(id: "d06", deckName: "Rainbow Mage", archetype: "Rainbow Mage", heroClass: "法师", format: "标准", rank: "传说", totalGames: 3, totalWins: 3, daysAgo: 19, usedLabel: "2023年10月19日", cards: rainbowCards, replays: replays),
        .init(id: "d07", deckName: "Custom Paladin", archetype: "Paladin", heroClass: "圣骑士", format: "标准", rank: "钻石", totalGames: 1, totalWins: 0, daysAgo: 49, usedLabel: "2023年10月2日", cards: [], replays: []),
        .init(id: "d08", deckName: "warlock", archetype: "Warlock", heroClass: "术士", format: "狂野", rank: "钻石", totalGames: 1, totalWins: 1, daysAgo: 53, usedLabel: "2023年9月28日", cards: [], replays: []),
        .init(id: "d09", deckName: "Broken Discolock", archetype: "Discolock", heroClass: "术士", format: "狂野", rank: "钻石", totalGames: 1, totalWins: 1, daysAgo: 58, usedLabel: "2023年9月23日", cards: [], replays: []),
        .init(id: "d10", deckName: "Discolock", archetype: "Discolock", heroClass: "术士", format: "狂野", rank: "钻石", totalGames: 8, totalWins: 4, daysAgo: 59, usedLabel: "2023年9月22日", cards: [], replays: []),
        .init(id: "d11", deckName: "Odin Warrior", archetype: "Odin Warrior", heroClass: "战士", format: "标准", rank: "钻石", totalGames: 1, totalWins: 1, daysAgo: 60, usedLabel: "2023年9月21日", cards: [], replays: []),
        .init(id: "d12", deckName: "Treant Druid", archetype: "Treant Druid", heroClass: "德鲁伊", format: "标准", rank: "钻石", totalGames: 1, totalWins: 0, daysAgo: 62, usedLabel: "2023年9月19日", cards: [], replays: []),
        .init(id: "d13", deckName: "Control Warlock", archetype: "Control Warlock", heroClass: "术士", format: "标准", rank: "钻石", totalGames: 2, totalWins: 1, daysAgo: 105, usedLabel: "2023年9月7日", cards: [], replays: []),
        .init(id: "d14", deckName: "Custom Hunter", archetype: "Custom Hunter", heroClass: "猎人", format: "标准", rank: "钻石", totalGames: 1, totalWins: 0, daysAgo: 106, usedLabel: "2023年9月6日", cards: [], replays: []),
        .init(id: "d15", deckName: "Dredge", archetype: "Dredge", heroClass: "战士", format: "狂野", rank: "钻石", totalGames: 1, totalWins: 0, daysAgo: 110, usedLabel: "2023年9月2日", cards: [], replays: []),
        .init(id: "d16", deckName: "Nature Shaman", archetype: "Nature Shaman", heroClass: "萨满祭司", format: "标准", rank: "钻石", totalGames: 1, totalWins: 1, daysAgo: 130, usedLabel: "2023年8月11日", cards: [], replays: [])
    ]
}
