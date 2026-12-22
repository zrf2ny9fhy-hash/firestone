import Foundation
import SwiftUI

struct DeckCard: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
    let rarity: String
    let isLegendary: Bool
}

struct DeckReplay: Identifiable, Hashable, Codable {
    let id: String
    let opponent: String
    let result: String
    let turn: Int
    let date: String
}

struct DeckSummary: Identifiable, Hashable, Codable {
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
    var stars: Int? = nil
    var rankLabel:String { LadderReading.label(rank,stars:stars) }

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
    @Published var formatFilter = "所有模式"
    @Published var timeFilter = "所有时段的数据"
    @Published var rankFilter = "所有分段"

    let formatOptions = ["所有模式", "标准模式", "狂野模式", "幻变模式"]
    let timeOptions = ["所有时段的数据", "过去30天", "过去7天"]
    let rankOptions = ["所有分段", "青铜", "白银", "黄金", "白金", "钻石", "传说", "无排名", "未知"]
    private let formatValue = ["标准模式": "Standard", "狂野模式": "Wild", "幻变模式": "Twist"]
    private let rankValue = ["所有分段": "All ranks", "青铜": "Bronze", "白银": "Silver", "黄金": "Gold", "白金": "Platinum", "钻石": "Diamond", "传说": "Legend", "无排名": "Unranked", "未知": "Unknown"]

    private var storeObserver: NSObjectProtocol?

    init() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--deck-query"), args.indices.contains(i + 1) { query = args[i + 1] }
        
        storeObserver = NotificationCenter.default.addObserver(forName: .myDecksDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.reload() }
        }
    }

    var filteredDecks: [DeckSummary] {
        if CommandLine.arguments.contains("--empty-decks") { return [] }
        let needsStats = timeFilter != "所有时段的数据" || rankFilter != "所有分段"
        return decks.filter { deck in
            let formatOK = formatFilter == "所有模式" || deck.format == (formatValue[formatFilter] ?? formatFilter) || statTotals(for:deck) != nil
            let searchOK = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || deck.deckName.localizedCaseInsensitiveContains(query)
                || deck.archetype.localizedCaseInsensitiveContains(query)
                || deck.heroClass.localizedCaseInsensitiveContains(query)
            // Format is an intrinsic deck property: Standard/Wild/Twist classification
            // does not require the deck to have recorded games. Time/rank are stats-based.
            let statsOK = !needsStats || statTotals(for: deck) != nil
            return formatOK && searchOK && statsOK
        }
    }

    /// Sum of the currently filtered decks' DB stats (for the summary line).
    var filteredTotals: TrackerStatTotals? {
        let rows = filteredDecks.compactMap { statTotals(for: $0) }
        guard !rows.isEmpty else { return nil }
        return TrackerStatTotals(wins: rows.reduce(0) { $0 + $1.wins }, losses: rows.reduce(0) { $0 + $1.losses })
    }

    /// Stats for the current Format/Time/Rank selection from actual recorded match history.
    func statTotals(for deck: DeckSummary) -> TrackerStatTotals? {
        let days: Int? = timeFilter == "过去7天" ? 7 : (timeFilter == "过去30天" ? 30 : nil)
        return TrackerStatDatabase.shared.filteredTotals(
            deckID: deck.id,
            mode: formatFilter == "所有模式" ? nil : (formatValue[formatFilter] ?? formatFilter),
            days: days,
            rank: rankFilter == "所有分段" ? nil : (rankValue[rankFilter] ?? rankFilter))
    }

    func clearFilters() {
        query = ""; formatFilter = "所有模式"; timeFilter = "所有时段的数据"; rankFilter = "所有分段"
    }

    func loadIfNeeded() async {
        guard decks.isEmpty, !isLoading else { return }
        await reload()
    }

    func reload() async {
        let history = LocalHistory.shared
        let groups = Dictionary(grouping:history.games,by:{ $0.deck.id })
        var stored = MyDecksStore.shared.loadOrSeed().filter { !MockDeckData.decks.contains($0) }
        let ids = Set(stored.map(\.id))
        stored += groups.compactMap { id, games in ids.contains(id) ? nil : games.first?.deck }
        decks = stored.map { d in
            let games = groups[d.id] ?? []
            let recent = games.first
            let selected = history.selection.flatMap { sample in
                sample.deckCode.map { "live-"+$0 == d.id } == true && sample.observed > (recent?.ended ?? .distantPast) ? sample.reading : nil
            }
            return DeckSummary(id:d.id,deckName:d.deckName,archetype:d.archetype,heroClass:recent?.deck.heroClass ?? d.heroClass,
                format:selected?.format ?? recent?.deck.format ?? d.format,rank:selected?.rank ?? recent?.rank ?? d.rank,
                totalGames:games.count,totalWins:games.totals.wins,
                daysAgo:recent.map { Int(-$0.ended.timeIntervalSinceNow/86400) } ?? d.daysAgo,
                usedLabel:recent?.ended.formatted(date:.numeric,time:.shortened) ?? d.usedLabel,cards:d.cards,replays:games.map(\.replay),
                stars:selected != nil ? selected?.stars : recent?.currentStars)
        }.sorted { (groups[$0.id]?.first?.started ?? .distantPast) > (groups[$1.id]?.first?.started ?? .distantPast) }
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
        .init(id: "r1", opponent: "ironic", result: "Win", turn: 10, date: "Nov 07, 2023"),
        .init(id: "r2", opponent: "Marcellous", result: "Win", turn: 9, date: "Nov 06, 2023"),
        .init(id: "r3", opponent: "Dommer4", result: "Loss", turn: 8, date: "Nov 05, 2023"),
        .init(id: "r4", opponent: "NullSpace", result: "Win", turn: 13, date: "Nov 04, 2023"),
        .init(id: "r5", opponent: "ДикийВолк", result: "Win", turn: 7, date: "Nov 03, 2023"),
        .init(id: "r6", opponent: "Minimono", result: "Win", turn: 12, date: "Nov 02, 2023"),
        .init(id: "r7", opponent: "НужныйЗмей", result: "Win", turn: 9, date: "Nov 01, 2023"),
        .init(id: "r8", opponent: "God0Ex", result: "Win", turn: 8, date: "Oct 31, 2023")
    ]

    static let lookupCards: [String: [DeckCard]] = [
        "d02": [
            .init(id: "d02_TIME_218", name: "Static Shock", cost: 0, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_CORE_GIL_531", name: "Witch's Apprentice", cost: 0, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_CORE_CS2_188", name: "Abusive Sergeant", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_CORE_ULD_191", name: "Beaming Sidekick", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_CORE_GIL_836", name: "Blazing Invocation", cost: 1, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d02_BE_193", name: "Bloatray", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_CATA_556", name: "Carrier Whelp", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_JAIL_460", name: "Concealing Confection", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_EDR_971", name: "Critter Caretaker", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_JAIL_452", name: "Disguised Detective", cost: 1, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d02_EDR_849", name: "Dreambound Raptor", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_CORE_CS2_189", name: "Elven Archer", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_DINO_412", name: "Tortotem", cost: 1, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d02_CORE_AT_052", name: "Totem Golem", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d02_END_029", name: "Voodoo Totem", cost: 2, count: 2, rarity: "Common", isLegendary: false),
        ],
        "d03": [
            .init(id: "d03_CORE_CS2_188", name: "Abusive Sergeant", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_CORE_ULD_191", name: "Beaming Sidekick", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_BE_193", name: "Bloatray", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_CATA_556", name: "Carrier Whelp", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_JAIL_460", name: "Concealing Confection", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_EDR_971", name: "Critter Caretaker", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_EDR_849", name: "Dreambound Raptor", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_CORE_CS2_189", name: "Elven Archer", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_CORE_UNG_809", name: "Fire Fly", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_CORE_UNG_205", name: "Glacial Shard", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_EDR_999", name: "Gnawing Greenfin", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_JAIL_703", name: "Gullible Guard", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_CORE_EX1_509", name: "Murloc Tidecaller", cost: 1, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d03_CORE_ULD_723", name: "Murmy", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d03_TIME_058", name: "Paltry Flutterwing", cost: 1, count: 2, rarity: "Rare", isLegendary: false),
        ],
        "d04": [
            .init(id: "d04_CORE_ICC_038", name: "Righteous Protector", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_TLC_245", name: "Ancient Raptor", cost: 2, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d04_CORE_GVG_085", name: "Annoy-o-Tron", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_CORE_EX1_362", name: "Argent Protector", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_FIR_961", name: "Ashleaf Pixie", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d04_TIME_015", name: "Hardlight Protector", cost: 2, count: 1, rarity: "Common", isLegendary: false),
            .init(id: "d04_TLC_428", name: "Hot Spring Glider", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_TLC_256", name: "Marshland Thresher", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_EDR_942", name: "Curious Cumulus", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_EDR_800", name: "Flutterwing Guardian", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_TLC_241", name: "Ido of the Threshfleet", cost: 4, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d04_EDR_257", name: "Lightmender", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_CS3_024", name: "Taelan Fordring", cost: 5, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d04_EDR_258", name: "Toreth the Unbreaking", cost: 5, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d04_CORE_DRG_079", name: "Evasive Wyrm", cost: 6, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_FIR_941", name: "Searing Reflection", cost: 7, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d04_CORE_ULD_178", name: "Siamat", cost: 7, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d04_CORE_EX1_383", name: "Tirion Fordring", cost: 8, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d05": [
            .init(id: "d05_EX1_169", name: "Innervate", cost: 0, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d05_EX1_055", name: "Mana Addict", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d05_EX1_616", name: "Mana Wraith", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d05_NEW1_029", name: "Millhouse Manastorm", cost: 2, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d05_EX1_160", name: "Power of the Wild", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d05_CS2_013", name: "Wild Growth", cost: 2, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d05_EX1_154", name: "Wrath", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d05_EX1_089", name: "Arcane Golem", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d05_EX1_155", name: "Mark of Nature", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d05_EX1_166", name: "Keeper of the Grove", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d05_EX1_164", name: "Nourish", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d05_NEW1_007", name: "Starfall", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d05_EX1_165", name: "Druid of the Claw", cost: 6, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d05_NEW1_008", name: "Ancient of Lore", cost: 7, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d05_EX1_178", name: "Ancient of War", cost: 7, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d05_EX1_573", name: "Cenarius", cost: 8, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d07": [
            .init(id: "d07_CORE_ICC_038", name: "Righteous Protector", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_TLC_245", name: "Ancient Raptor", cost: 2, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d07_CORE_GVG_085", name: "Annoy-o-Tron", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_CORE_EX1_362", name: "Argent Protector", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_FIR_961", name: "Ashleaf Pixie", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d07_TIME_015", name: "Hardlight Protector", cost: 2, count: 1, rarity: "Common", isLegendary: false),
            .init(id: "d07_TLC_428", name: "Hot Spring Glider", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_TLC_256", name: "Marshland Thresher", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_EDR_942", name: "Curious Cumulus", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_EDR_800", name: "Flutterwing Guardian", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_TLC_241", name: "Ido of the Threshfleet", cost: 4, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d07_EDR_257", name: "Lightmender", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_CS3_024", name: "Taelan Fordring", cost: 5, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d07_EDR_258", name: "Toreth the Unbreaking", cost: 5, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d07_CORE_DRG_079", name: "Evasive Wyrm", cost: 6, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_FIR_941", name: "Searing Reflection", cost: 7, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d07_CORE_ULD_178", name: "Siamat", cost: 7, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d07_CORE_EX1_383", name: "Tirion Fordring", cost: 8, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d08": [
            .init(id: "d08_NEW1_003", name: "Sacrificial Pact", cost: 0, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d08_CS2_189", name: "Elven Archer", cost: 1, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d08_EX1_029", name: "Leper Gnome", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d08_CS2_142", name: "Kobold Geomancer", cost: 2, count: 1, rarity: "Free", isLegendary: false),
            .init(id: "d08_EX1_582", name: "Dalaran Mage", cost: 3, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d08_CS2_141", name: "Ironforge Rifleman", cost: 3, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d08_EX1_390", name: "Tauren Warrior", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d08_EX1_303", name: "Shadowflame", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d08_EX1_097", name: "Abomination", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d08_EX1_320", name: "Bane of Doom", cost: 5, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d08_EX1_593", name: "Nightblade", cost: 5, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d08_CS2_221", name: "Spiteful Smith", cost: 5, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d08_CS2_150", name: "Stormpike Commando", cost: 5, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d08_CS2_155", name: "Archmage", cost: 6, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d08_EX1_249", name: "Baron Geddon", cost: 7, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d08_EX1_298", name: "Ragnaros the Firelord", cost: 8, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d08_EX1_563", name: "Malygos", cost: 9, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d09": [
            .init(id: "d09_UNG_829", name: "Lakkari Sacrifice", cost: 1, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d09_EX1_308", name: "Soulfire", cost: 1, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d09_UNG_836", name: "Clutchmother Zavas", cost: 2, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d09_OG_109", name: "Darkshire Librarian", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d09_EX1_306", name: "Felstalker", cost: 2, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d09_KAR_089", name: "Malchezaar's Imp", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d09_AT_021", name: "Tiny Knight of Evil", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d09_ICC_218", name: "Howlfiend", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d09_KAR_205", name: "Silverware Golem", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d09_AT_025", name: "Dark Bargain", cost: 4, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d09_AT_022", name: "Fist of Jaraxxus", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d09_UNG_833", name: "Lakkari Felhound", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d09_UNG_830", name: "Cruel Dinomancer", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d09_EX1_310", name: "Doomguard", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d09_ICC_096", name: "Furnacefire Colossus", cost: 6, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d09_OG_121", name: "Cho'gall", cost: 8, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d09_NEW1_030", name: "Deathwing", cost: 10, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d10": [
            .init(id: "d10_UNG_829", name: "Lakkari Sacrifice", cost: 1, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d10_EX1_308", name: "Soulfire", cost: 1, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d10_UNG_836", name: "Clutchmother Zavas", cost: 2, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d10_OG_109", name: "Darkshire Librarian", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d10_EX1_306", name: "Felstalker", cost: 2, count: 2, rarity: "Free", isLegendary: false),
            .init(id: "d10_KAR_089", name: "Malchezaar's Imp", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d10_AT_021", name: "Tiny Knight of Evil", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d10_ICC_218", name: "Howlfiend", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d10_KAR_205", name: "Silverware Golem", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d10_AT_025", name: "Dark Bargain", cost: 4, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d10_AT_022", name: "Fist of Jaraxxus", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d10_UNG_833", name: "Lakkari Felhound", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d10_UNG_830", name: "Cruel Dinomancer", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d10_EX1_310", name: "Doomguard", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d10_ICC_096", name: "Furnacefire Colossus", cost: 6, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d10_OG_121", name: "Cho'gall", cost: 8, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d10_NEW1_030", name: "Deathwing", cost: 10, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d11": [
            .init(id: "d11_EDR_531", name: "Siphoning Growth", cost: 1, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d11_CORE_AT_064", name: "Bash", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_CORE_LOOT_413", name: "Plated Beetle", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_FIR_939", name: "Shadowflame Suffusion", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_CORE_EX1_606", name: "Shield Block", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_TIME_873", name: "Unleash the Crocolisks", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_DINO_400", name: "Barricade Basher", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d11_TLC_620", name: "Fortify", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_CORE_NX2_028", name: "Hookfist-3000", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_TLC_606", name: "Latorvian Armorer", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d11_FIR_956", name: "Dragon Turtle", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d11_TLC_601", name: "Shellnado", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d11_EDR_979", name: "Ancient of Yore", cost: 5, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d11_CORE_SW_068", name: "Mo'arg Forgefiend", cost: 8, count: 1, rarity: "Common", isLegendary: false),
            .init(id: "d11_TLC_600", name: "Windpeak Wyrm", cost: 8, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d11_EDR_471", name: "Tortolla", cost: 10, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d12": [
            .init(id: "d12_CORE_AT_037", name: "Living Roots", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_CORE_EX1_509", name: "Murloc Tidecaller", cost: 1, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d12_CORE_CFM_790", name: "Dirty Rat", cost: 2, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d12_CORE_EX1_506", name: "Murloc Tidehunter", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_CORE_EX1_160", name: "Power of the Wild", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_EDR_861", name: "Tranquil Treant", cost: 2, count: 1, rarity: "Common", isLegendary: false),
            .init(id: "d12_EDR_495", name: "Twisted Treant", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_EDR_780", name: "Bloodthistle Illusionist", cost: 3, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d12_EDR_260", name: "Illusory Greenwing", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d12_EDR_492", name: "Mother Duck", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_CORE_LOOT_309", name: "Oaken Summons", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_FIR_907", name: "Amirdrassil", cost: 5, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d12_EDR_271", name: "Grove Shaper", cost: 5, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d12_EDR_060", name: "Ward of Earth", cost: 5, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_CORE_SW_429", name: "Best in Shell", cost: 6, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d12_CORE_EX1_110", name: "Cairne Bloodhoof", cost: 6, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d12_EDR_209", name: "Forest Lord Cenarius", cost: 10, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d13": [
            .init(id: "d13_CORE_NEW1_021", name: "Doomsayer", cost: 2, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d13_EDR_483", name: "Fractured Power", cost: 2, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d13_CORE_REV_023", name: "Demolition Renovator", cost: 3, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d13_FIR_955", name: "Emberroot Destroyer", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d13_TLC_109", name: "Relic Miner", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d13_CORE_SW_072", name: "Rustrot Viper", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d13_CORE_EX1_005", name: "Big Game Hunter", cost: 4, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d13_TLC_447", name: "Caustic Fumes", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d13_CORE_SW_088", name: "Demonic Assault", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d13_FIR_924", name: "Shadowflame Stalker", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d13_CORE_EX1_309", name: "Siphon Soul", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d13_CORE_EX1_002", name: "The Black Knight", cost: 4, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d13_TLC_621", name: "Willful Watcher", cost: 4, count: 1, rarity: "Common", isLegendary: false),
            .init(id: "d13_EDR_490", name: "Sleep Paralysis", cost: 5, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d13_TLC_829", name: "Ravenous Devilsaur", cost: 7, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d13_CORE_EX1_312", name: "Twisting Nether", cost: 8, count: 2, rarity: "Epic", isLegendary: false),
        ],
        "d14": [
            .init(id: "d14_CORE_UNG_912", name: "Jeweled Macaw", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_TLC_824", name: "Odd Map", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_TLC_830", name: "The Food Chain", cost: 1, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d14_TLC_823", name: "Cower in Fear", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_TLC_822", name: "Dinositter", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_EDR_226", name: "Exotic Houndmaster", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_CORE_TRL_111", name: "Headhunter's Hatchet", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_CORE_EX1_506", name: "Murloc Tidehunter", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_CORE_NEW1_031", name: "Animal Companion", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_CORE_AT_062", name: "Ball of Spiders", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d14_DINO_419", name: "Herbivore Assistant", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_DINO_410", name: "The Egg of Khelos", cost: 3, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d14_CORE_EX1_005", name: "Big Game Hunter", cost: 4, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d14_TLC_828", name: "Supreme Dinomancy", cost: 5, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d14_FIR_960", name: "Tending Dragonkin", cost: 5, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d14_DINO_422", name: "Ankylodon", cost: 6, count: 1, rarity: "Rare", isLegendary: false),
            .init(id: "d14_EDR_480", name: "Goldrinn", cost: 9, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d15": [
            .init(id: "d15_CFM_940", name: "I Know a Guy", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d15_CFM_637", name: "Patches the Pirate", cost: 1, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d15_LOE_076", name: "Sir Finley Mrrgglton", cost: 1, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d15_NEW1_016", name: "Captain's Parrot", cost: 2, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d15_CFM_321", name: "Grimestreet Informant", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d15_LOE_029", name: "Jeweled Scarab", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d15_KAR_062", name: "Netherspite Historian", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d15_GVG_075", name: "Ship's Cannon", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d15_OG_315", name: "Bloodsail Cultist", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d15_LOE_039", name: "Gorillabot A-3", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d15_NEW1_027", name: "Southsea Captain", cost: 3, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d15_UNG_072", name: "Stonehill Defender", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d15_OG_322", name: "Blackwater Pirate", cost: 4, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d15_LOE_047", name: "Tomb Spider", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d15_AT_070", name: "Skycap'n Kragg", cost: 7, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d15_UNG_088", name: "Tortollan Primalist", cost: 8, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d15_LOE_092", name: "Arch-Thief Rafaam", cost: 9, count: 1, rarity: "Legendary", isLegendary: true),
        ],
        "d16": [
            .init(id: "d16_CORE_UNG_809", name: "Fire Fly", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_CS3_007", name: "Novice Zapper", cost: 1, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_CORE_EX1_012", name: "Bloodmage Thalnos", cost: 2, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d16_CORE_SCH_713", name: "Cult Neophyte", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d16_EDR_530", name: "Daydreaming Pixie", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_FIR_929", name: "Living Flame", cost: 2, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_CORE_NEW1_020", name: "Wild Pyromancer", cost: 2, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d16_EDR_254", name: "Animated Moonwell", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_TLC_228", name: "Bralma Searstone", cost: 3, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d16_EDR_571", name: "Fae Trickster", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_TLC_256", name: "Marshland Thresher", cost: 3, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_TLC_223", name: "Volcanic Thrasher", cost: 3, count: 2, rarity: "Rare", isLegendary: false),
            .init(id: "d16_TLC_224", name: "Mechanized Magma", cost: 4, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_CORE_EX1_250", name: "Earth Elemental", cost: 5, count: 2, rarity: "Epic", isLegendary: false),
            .init(id: "d16_CORE_CS2_042", name: "Fire Elemental", cost: 6, count: 2, rarity: "Common", isLegendary: false),
            .init(id: "d16_CORE_TRL_345", name: "Krag'wa, the Frog", cost: 6, count: 1, rarity: "Legendary", isLegendary: true),
            .init(id: "d16_FIR_959", name: "Fyrakk the Blazing", cost: 10, count: 1, rarity: "Legendary", isLegendary: true),
        ],
    ]

    static let decks: [DeckSummary] = [
        .init(id: "d01", deckName: "Rainbow Mage", archetype: "Rainbow Mage", heroClass: "Mage", format: "Standard", rank: "Legend", totalGames: 14, totalWins: 8, daysAgo: 0, usedLabel: "Nov 07, 2023", cards: rainbowCards, replays: replays),
        .init(id: "d02", deckName: "Totem Shaman", archetype: "Totem Shaman", heroClass: "Shaman", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 1, usedLabel: "Nov 06, 2023", cards: [], replays: []),
        .init(id: "d03", deckName: "UUU Plague DK", archetype: "Plague Death Knight", heroClass: "Death Knight", format: "Standard", rank: "Diamond", totalGames: 6, totalWins: 3, daysAgo: 8, usedLabel: "Oct 30, 2023", cards: [], replays: []),
        .init(id: "d04", deckName: "Custom Paladin2", archetype: "Custom Paladin", heroClass: "Paladin", format: "Standard", rank: "Diamond", totalGames: 8, totalWins: 6, daysAgo: 11, usedLabel: "Oct 27, 2023", cards: [], replays: []),
        .init(id: "d05", deckName: "Unknown Druid", archetype: "Druid", heroClass: "Druid", format: "Wild", rank: "Diamond", totalGames: 2, totalWins: 0, daysAgo: 13, usedLabel: "Oct 25, 2023", cards: [], replays: []),
        .init(id: "d06", deckName: "Rainbow Mage", archetype: "Rainbow Mage", heroClass: "Mage", format: "Standard", rank: "Legend", totalGames: 3, totalWins: 3, daysAgo: 19, usedLabel: "Oct 19, 2023", cards: rainbowCards, replays: replays),
        .init(id: "d07", deckName: "Custom Paladin", archetype: "Paladin", heroClass: "Paladin", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 49, usedLabel: "Oct 02, 2023", cards: [], replays: []),
        .init(id: "d08", deckName: "warlock", archetype: "Warlock", heroClass: "Warlock", format: "Wild", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 53, usedLabel: "Sep 28, 2023", cards: [], replays: []),
        .init(id: "d09", deckName: "Broken Discolock", archetype: "Discolock", heroClass: "Warlock", format: "Wild", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 58, usedLabel: "Sep 23, 2023", cards: [], replays: []),
        .init(id: "d10", deckName: "Discolock", archetype: "Discolock", heroClass: "Warlock", format: "Wild", rank: "Diamond", totalGames: 8, totalWins: 4, daysAgo: 59, usedLabel: "Sep 22, 2023", cards: [], replays: []),
        .init(id: "d11", deckName: "Odin Warrior", archetype: "Odin Warrior", heroClass: "Warrior", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 60, usedLabel: "Sep 21, 2023", cards: [], replays: []),
        .init(id: "d12", deckName: "Treant Druid", archetype: "Treant Druid", heroClass: "Druid", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 62, usedLabel: "Sep 19, 2023", cards: [], replays: []),
        .init(id: "d13", deckName: "Control Warlock", archetype: "Control Warlock", heroClass: "Warlock", format: "Standard", rank: "Diamond", totalGames: 2, totalWins: 1, daysAgo: 105, usedLabel: "Sep 07, 2023", cards: [], replays: []),
        .init(id: "d14", deckName: "Custom Hunter", archetype: "Custom Hunter", heroClass: "Hunter", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 106, usedLabel: "Sep 06, 2023", cards: [], replays: []),
        .init(id: "d15", deckName: "Dredge", archetype: "Dredge", heroClass: "Warrior", format: "Wild", rank: "Diamond", totalGames: 1, totalWins: 0, daysAgo: 110, usedLabel: "Sep 02, 2023", cards: [], replays: []),
        .init(id: "d16", deckName: "Nature Shaman", archetype: "Nature Shaman", heroClass: "Shaman", format: "Standard", rank: "Diamond", totalGames: 1, totalWins: 1, daysAgo: 130, usedLabel: "Aug 11, 2023", cards: [], replays: [])
    ]
}


/// Shared My Decks view-level filtering (used by ConstructedDecksView and the UX check).
func applyMyDeckFilters(_ decks: [DeckSummary], heroClass: String, sortBy: String, replayFilter: String) -> [DeckSummary] {
    var list = decks
    let classMap = ["死亡骑士": "Death Knight", "恶魔猎手": "Demon Hunter", "德鲁伊": "Druid", "猎人": "Hunter", "法师": "Mage", "圣骑士": "Paladin", "牧师": "Priest", "潜行者": "Rogue", "萨满祭司": "Shaman", "术士": "Warlock", "战士": "Warrior"]
    if heroClass != "所有职业", let en = classMap[heroClass] { list = list.filter { $0.heroClass == en } }
    if replayFilter == "有回放" { list = list.filter { !$0.replays.isEmpty } }
    else if replayFilter == "无回放" { list = list.filter { $0.replays.isEmpty } }
    switch sortBy {
    case "按胜率排序": list.sort { $0.winRate > $1.winRate }
    case "按对局数排序": list.sort { $0.totalGames > $1.totalGames }
    default: list.sort { $0.daysAgo < $1.daysAgo }
    }
    return list
}
