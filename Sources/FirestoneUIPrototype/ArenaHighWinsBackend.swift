import Combine
import Foundation
import SwiftUI

struct ArenaHighWinDeckCard: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
}

struct ArenaHighWinRun: Identifiable, Hashable {
    let id: String
    let dateGroup: String
    let wins: Int
    let losses: Int
    let heroClass: String

    var code: String? = nil
    var score: Double? = nil
    var notable: [String] = []
    var scoreLabel: String { "\(wins) - \(losses)" }
    var color: Color { wins >= 12 ? Color(hex: 0xffd24a) : Color(hex: 0xd97a3a) }
}

@MainActor
final class ArenaHighWinsBackend: ObservableObject {
    @Published var classFilter = "All classes"
    @Published var winsFilter = "10+ wins"
    @Published var useClassIcons = false
    @Published var cardsFilter = Set<String>()
    @Published private(set) var availableCards = [String]()
    private var cardsByRun = [String:Set<String>]()
    private func indexDecks(local:[DraftRun] = []) {
        var index = [String:Set<String>]()
        if community {
            for row in rows {
                if let code = row.code, let deck = LiveDeck.decode(code,name:"竞技场") {
                    index[row.id] = Set(deck.cards.keys)
                }
            }
        } else {
            for run in local where run.wins >= 10 { index[run.id] = Set(run.cards) }
        }
        cardsByRun = index
        availableCards = Set(index.values.flatMap { $0 }).sorted()
        cardsFilter.formIntersection(availableCards)
    }
    @Published var selectedRunID: String? = nil
    @Published var isLoading = false
    @Published private(set) var rows: [ArenaHighWinRun] = []

    let classOptions = ["All classes", "Death Knight", "Demon Hunter", "Druid", "Hunter", "Mage", "Paladin", "Priest", "Rogue", "Shaman", "Warlock", "Warrior"]
    let winsOptions = ["10+ wins", "11+ wins", "12+ wins"]
    var dateGroup: String { rows.first?.dateGroup ?? "" }
    private(set) var deck: [ArenaHighWinDeckCard] = []
    private var subscriptions = Set<AnyCancellable>()

    init(fixtures: Bool = false) {
        if fixtures { deck = MockArenaHighWinData.deck; rows = MockArenaHighWinData.runs; return }
        community = FirestoneAccess.highWins.enabled
        ArenaStore.shared.$book.sink { [weak self] book in self?.rebuild(book) }.store(in: &subscriptions)
    }

    private func rebuild(_ snapshot:DraftBook? = nil) {
        guard !community else { return }
        let local = (snapshot ?? ArenaStore.shared.book).runs
        rows = local.filter { $0.wins >= 10 }
            .sorted { $0.created > $1.created }
            .map { ArenaHighWinRun(id: $0.id,
                                   dateGroup: $0.created.formatted(.dateTime.month(.abbreviated).day().year()),
                                   wins: $0.wins, losses: $0.losses, heroClass: $0.heroClass) }
        indexDecks(local:local)
        if let id = selectedRunID, !rows.contains(where: { $0.id == id }) { selectedRunID = nil }
    }

    var selectedDraftRun: DraftRun? {
        guard let id = selectedRunID else { return nil }
        return ArenaStore.shared.book.runs.first { $0.id == id }
    }

    var filteredRows: [ArenaHighWinRun] {
        let threshold = Int(winsFilter.prefix(2)) ?? 11
        return rows.filter { run in
            (classFilter == "All classes" || run.heroClass == classFilter)
                && run.wins >= threshold
                && (cardsFilter.isEmpty || cardsFilter.isSubset(of:cardsByRun[run.id] ?? []))
        }
    }

    var selectedRun: ArenaHighWinRun? {
        guard let selectedRunID else { return nil }
        return rows.first { $0.id == selectedRunID }
    }

    func open(_ run: ArenaHighWinRun) { selectedRunID = run.id }
    func closeDeck() { selectedRunID = nil }

    @Published var community = false {
        didSet {
            selectedRunID = nil
            cardsFilter = []
            availableCards = []
            rows = []
            updated = ""
            status = ""
            if !community { rebuild() }
        }
    }
    @Published var status = ""
    @Published var updated = ""
    private var request = UUID()
    var key: String { community ? "last-patch" : "local" }
    func loadIfNeeded(refresh:Bool = false) async {
        let ticket = UUID()
        request = ticket
        guard community else { isLoading = false; return }
        guard FirestoneAccess.highWins.enabled else { status = FirestoneAccess.pending; return }
        let filter = key
        isLoading = true
        status = ""
        updated = ""
        rows = []

        defer { if request == ticket { isLoading = false } }
        do {
            let (batch,stale) = try await ArenaCommunity.fetch(ArenaCommunity.Decks.self,path:"decks/"+filter,refresh:refresh)
            guard request == ticket, key == filter, !Task.isCancelled else { return }
            rows = batch.list()
            indexDecks()
            applyLaunchArguments()
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions.insert(.withFractionalSeconds)
            updated = fmt.date(from:batch.lastUpdated)?.formatted(date:.abbreviated,time:.shortened) ?? String(batch.lastUpdated.prefix(10))
            if stale { status = "更新失败，显示缓存" }
        } catch {
            guard request == ticket, key == filter, !Task.isCancelled else { return }
            status = "公开数据暂时不可用，请刷新或切换本机"
        }
    }

    func applyLaunchArguments() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--arena-high-win"), args.indices.contains(i + 1) else { return }
        let requested = args[i + 1]
        if rows.contains(where: { $0.id == requested }) { selectedRunID = requested }
    }
}

enum MockArenaHighWinData {
    static let runs: [ArenaHighWinRun] = [
        .init(id: "1", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Demon Hunter"),
        .init(id: "2", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Mage"),
        .init(id: "3", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Death Knight"),
        .init(id: "4", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Shaman"),
        .init(id: "5", dateGroup: "Mar 17, 2024", wins: 12, losses: 1, heroClass: "Warrior"),
        .init(id: "6", dateGroup: "Mar 17, 2024", wins: 12, losses: 1, heroClass: "Rogue"),
        .init(id: "7", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Druid"),
        .init(id: "8", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Paladin"),
        .init(id: "9", dateGroup: "Mar 17, 2024", wins: 12, losses: 2, heroClass: "Warlock"),
        .init(id: "10", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Priest"),
        .init(id: "11", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Hunter"),
        .init(id: "12", dateGroup: "Mar 17, 2024", wins: 11, losses: 3, heroClass: "Death Knight")
    ]

    static let deck: [ArenaHighWinDeckCard] = [
        .init(id: "d1", name: "Daring Fire-Eater", cost: 1), .init(id: "d2", name: "Scarab Keychain", cost: 1),
        .init(id: "d3", name: "Shivering Sorceress", cost: 1), .init(id: "d4", name: "Shooting Star", cost: 1),
        .init(id: "d5", name: "Synthesize", cost: 1), .init(id: "d6", name: "Wildfire", cost: 1),
        .init(id: "d7", name: "Arcanologist", cost: 2), .init(id: "d8", name: "Celestial Projectionist", cost: 2),
        .init(id: "d9", name: "Shimmering Tempest", cost: 2), .init(id: "d10", name: "Wild Pyromancer", cost: 2),
        .init(id: "d11", name: "Arcspitter", cost: 3), .init(id: "d12", name: "Fiddlfire Imp", cost: 3),
        .init(id: "d13", name: "Flame Ward", cost: 3), .init(id: "d14", name: "Flamewaker", cost: 3),
        .init(id: "d15", name: "Caricature Artist", cost: 4), .init(id: "d16", name: "Cold Case", cost: 4),
        .init(id: "d17", name: "Excavation Specialist", cost: 4), .init(id: "d18", name: "Reckless Apprentice", cost: 4),
        .init(id: "d19", name: "Triplewick Trickster", cost: 4), .init(id: "d20", name: "Burrow Buster", cost: 5),
        .init(id: "d21", name: "Spammy Arcanist", cost: 5), .init(id: "d22", name: "Star Power", cost: 5),
        .init(id: "d23", name: "Blastmage Miner", cost: 6), .init(id: "d24", name: "Arcane Defenders", cost: 8),
        .init(id: "d25", name: "Grand Finale", cost: 8), .init(id: "d26", name: "Sunset Volley", cost: 10),
        .init(id: "d27", name: "The Galactic Projection", cost: 10), .init(id: "d28", name: "Shimmering Tempest", cost: 2),
        .init(id: "d29", name: "Wildfire", cost: 1), .init(id: "d30", name: "Shooting Star", cost: 1)
    ]
}

struct ArenaDraftPickChoice: Hashable {
    let cost: Int
    let name: String
}

struct ArenaDraftPickRow: Identifiable, Hashable {
    let id: Int
    let picks: [ArenaDraftPickChoice]
    let chosen: Int
}

enum ArenaDraftPickData {
    private static func c(_ cost: Int, _ name: String) -> ArenaDraftPickChoice { .init(cost: cost, name: name) }
    static let rows: [ArenaDraftPickRow] = [
        .init(id: 1, picks: [c(10, "The Galactic Projection Orb"), c(4, "Orion, Mansion Manager"), c(2, "Astromancer Solarian")], chosen: 0),
        .init(id: 2, picks: [c(5, "Burrow Buster"), c(1, "Babbling Book"), c(4, "Silvermoon Armorer")], chosen: 0),
        .init(id: 3, picks: [c(4, "Cold Case"), c(4, "Reckless Apprentice"), c(3, "Vulpera Scoundrel")], chosen: 1),
        .init(id: 4, picks: [c(2, "Shimmering Tempest"), c(10, "Sunset Volley"), c(6, "Blastmage Miner")], chosen: 2),
        .init(id: 5, picks: [c(8, "Twin Tyrant"), c(7, "Animated Avalanche"), c(1, "Synthesize")], chosen: 0),
        .init(id: 6, picks: [c(5, "Warsong Grunt"), c(6, "Chaos Creation"), c(10, "Sunset Volley")], chosen: 2),
        .init(id: 7, picks: [c(2, "Arcanologist"), c(1, "Armor Vendor"), c(3, "Direwolf Commander")], chosen: 0),
        .init(id: 8, picks: [c(3, "Flame Ward"), c(4, "Triplewick Trickster"), c(3, "Messmaker")], chosen: 0),
        .init(id: 9, picks: [c(3, "Pyromaniac"), c(1, "Scarab Keychain"), c(1, "Tour Guide")], chosen: 1),
        .init(id: 10, picks: [c(4, "Triplewick Trickster"), c(6, "Chaos Creation"), c(1, "Beaming Sidekick")], chosen: 0),
        .init(id: 11, picks: [c(1, "Babbling Book"), c(1, "Guardian Augmerchant"), c(1, "Shivering Sorceress")], chosen: 2),
        .init(id: 12, picks: [c(1, "Tour Guide"), c(4, "Caricature Artist"), c(3, "Arcane Intellect")], chosen: 1),
        .init(id: 13, picks: [c(10, "Sunset Volley"), c(5, "Star Power"), c(3, "Flame Ward")], chosen: 1),
        .init(id: 14, picks: [c(2, "Aqua Archivist"), c(1, "Babbling Book"), c(8, "Arcane Defenders")], chosen: 2),
        .init(id: 15, picks: [c(5, "Rotten Applebaum"), c(3, "Flamewaker"), c(3, "Arcane Intellect")], chosen: 1),
        .init(id: 16, picks: [c(5, "Cobalt Spellkin"), c(1, "Shooting Star"), c(5, "Night Elf Huntress")], chosen: 1),
        .init(id: 17, picks: [c(3, "Ice Barrier"), c(5, "Spammy Arcanist"), c(3, "Ogre-Gang Outlaw")], chosen: 1),
        .init(id: 18, picks: [c(2, "Haunted Creeper"), c(7, "Containment Unit"), c(1, "Synthesize")], chosen: 2),
        .init(id: 19, picks: [c(3, "Arcane Amplifier"), c(2, "Wild Pyromancer"), c(3, "Arcane Intellect")], chosen: 1),
        .init(id: 20, picks: [c(1, "Giftwrapped Whelp"), c(3, "Fiddlefire Imp"), c(3, "Ice Barrier")], chosen: 1),
        .init(id: 21, picks: [c(7, "Animated Avalanche"), c(1, "Jaina's Gift"), c(1, "Wildfire")], chosen: 2),
        .init(id: 22, picks: [c(2, "Celestial Projectionist"), c(2, "Bloodsail Raider"), c(4, "Unchained Gladiator")], chosen: 0),
        .init(id: 23, picks: [c(3, "Arcspitter"), c(1, "Peasant"), c(4, "Burrowing Scorpid")], chosen: 0)
    ]
}