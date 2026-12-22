import Foundation

struct PageTab: Identifiable, Hashable {
    let id: String
    let title: String
    let locked: Bool

    init(id: String, title: String, locked: Bool = false) {
        self.id = id
        self.title = title
        self.locked = locked
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case constructed
    case battlegrounds
    case arena
    case duels
    case tavernBrawl = "tavern-brawl"
    case mercenaries
    case replays
    case achievements
    case collection
    case profile
    case communities
    case streams
    case live
    case premium
    case login
    case general

    var id: String { rawValue }

    static let rail: [AppSection] = [
        .constructed, .battlegrounds, .duels, .arena, .tavernBrawl, .mercenaries,
        .replays, .achievements, .collection, .profile, .streams,
        .premium, .login
    ]

    var title: String {
        switch self {
        case .constructed: "Constructed"
        case .battlegrounds: "Battlegrounds"
        case .arena: "Arena"
        case .duels: "Duels"
        case .tavernBrawl: "Tavern Brawl"
        case .mercenaries: "Mercenaries"
        case .replays: "Replays"
        case .achievements: "Achievements"
        case .collection: "Collection"
        case .profile: "Profile"
        case .communities: "Communities"
        case .streams: "Streams"
        case .live: "Live"
        case .premium: "Premium"
        case .login: "Account"
        case .general: "Settings"
        }
    }

    var iconAsset: String? {
        switch self {
        case .constructed: "decktracker"
        case .battlegrounds: "battlegrounds"
        case .arena: "arena"
        case .duels: "duels"
        case .tavernBrawl: "tavern_brawl"
        case .mercenaries: "mercenaries"
        case .replays: "replays"
        case .achievements: "achievements"
        case .collection: "collection"
        case .profile: "profile"
        case .communities: "community"
        case .streams: "streams"
        case .premium: "go_premium"
        case .general: "general"
        case .live, .login: nil
        }
    }

    var symbol: String? {
        switch self {
        case .live: "dot.radiowaves.left.and.right"
        case .login: "person.crop.circle.fill"
        default: nil
        }
    }

    var tabs: [PageTab] {
        switch self {
        case .constructed:
            [PageTab(id: "decks", title: "我的套牌"), PageTab(id: "meta-decks", title: "环境套牌"),
             PageTab(id: "meta-archetypes", title: "环境套牌类型", locked: true), PageTab(id: "card-library", title: "卡牌"),
             PageTab(id: "stats", title: "统计数据"), PageTab(id: "ranking", title: "天梯排名"),
             PageTab(id: "deckbuilder", title: "构筑套牌"), PageTab(id: "tracker", title: "记牌器")]
        case .battlegrounds:
            [PageTab(id: "personal-heroes", title: "Heroes"), PageTab(id:"bg-live",title:"Live stats"), PageTab(id: "hero-library", title: "Hero Library"),
             PageTab(id: "your-stats", title: "Your stats"),
             PageTab(id: "meta-quests", title: "Quests"), PageTab(id: "meta-trinkets", title: "Trinkets"),
             PageTab(id: "meta-cards", title: "Cards"), PageTab(id: "minion-library", title: "Minions"),
             PageTab(id: "personal-rating", title: "Rating"), PageTab(id: "records-broken", title: "Records Broken"),
             PageTab(id: "perfect-games", title: "Perfect Games"), PageTab(id: "leaderboard", title: "Leaderboards"),
             PageTab(id: "simulator", title: "Simulator")]
        case .arena:
            [PageTab(id: "arena-runs", title: "My Runs"), PageTab(id: "arena-stats", title: "My Stats"),
             PageTab(id: "class-tier-list", title: "Class Tier List"), PageTab(id: "card-stats", title: "Card Stats"),
             PageTab(id: "card-library", title: "Card Library"), PageTab(id: "arena-high-wins-runs", title: "High-win runs")]
        case .duels:
            [PageTab(id: "runs", title: "My runs"), PageTab(id: "decks", title: "My decks"),
             PageTab(id: "heroes", title: "Heroes"), PageTab(id: "treasures", title: "Treasures"),
             PageTab(id: "high-wins", title: "High-wins decks"), PageTab(id: "leaderboard", title: "Leaderboard"),
             PageTab(id: "deckbuilder", title: "Deck builder"), PageTab(id: "buckets", title: "Buckets")]
        case .tavernBrawl:
            [PageTab(id: "meta", title: "Meta")]
        case .mercenaries:
            [PageTab(id: "personal-hero-stats", title: "Progression"), PageTab(id: "my-teams", title: "My PvP Teams")]
        case .replays:
            [PageTab(id: "list", title: "Replays"), PageTab(id: "match-details", title: "Match details")]
        case .achievements:
            [PageTab(id: "categories", title: "Categories"), PageTab(id: "list", title: "Achievements")]
        case .collection:
            [PageTab(id: "cards", title: "Cards"), PageTab(id: "card-backs", title: "Card Backs"),
             PageTab(id: "portraits", title: "Portraits"), PageTab(id: "coins", title: "Coins"), PageTab(id: "packs", title: "Packs")]
        case .profile:
            [PageTab(id: "match-stats", title: "Match stats"), PageTab(id: "xp-graph", title: "XP Graph")]
        case .communities:
            [PageTab(id: "my-communities", title: "My communities"), PageTab(id: "manage", title: "Manage")]
        case .streams:
            [PageTab(id: "live-streams", title: "Live streams")]
        case .live:
            [PageTab(id: "overview", title: "Live")]
        case .premium:
            [PageTab(id: "duels", title: "Duels Premium")]
        case .login:
            [PageTab(id: "account", title: "Account")]
        case .general:
            [PageTab(id: "general", title: "General")]
        }
    }

    var preferredTab: String { tabs[0].id }
}

// MARK: - Mock content (UI-only, not real game or log data)

struct MatchClassRow: Identifiable {
    let id: String
    let name: String
    let winrate: String
    let matches: String
    let wins: String
    let losses: String
    let good: Bool
}

enum MockData {
    static let classRows: [MatchClassRow] = [
        .init(id: "dk", name: "Death Knight", winrate: "58.9%", matches: "107", wins: "63", losses: "44", good: true),
        .init(id: "druid", name: "Druid", winrate: "57.8%", matches: "552", wins: "319", losses: "233", good: true),
        .init(id: "hunter", name: "Hunter", winrate: "60.5%", matches: "960", wins: "580", losses: "379", good: true),
        .init(id: "mage", name: "Mage", winrate: "45.9%", matches: "475", wins: "218", losses: "257", good: false),
        .init(id: "paladin", name: "Paladin", winrate: "53.5%", matches: "402", wins: "215", losses: "187", good: true),
        .init(id: "priest", name: "Priest", winrate: "52.9%", matches: "348", wins: "184", losses: "164", good: true),
        .init(id: "rogue", name: "Rogue", winrate: "43.0%", matches: "179", wins: "77", losses: "102", good: false),
        .init(id: "shaman", name: "Shaman", winrate: "45.0%", matches: "200", wins: "90", losses: "110", good: false),
        .init(id: "warlock", name: "Warlock", winrate: "60.6%", matches: "754", wins: "457", losses: "297", good: true),
        .init(id: "warrior", name: "Warrior", winrate: "45.5%", matches: "503", wins: "229", losses: "274", good: false),
        .init(id: "dh", name: "Demon Hunter", winrate: "45.5%", matches: "55", wins: "25", losses: "30", good: false)
    ]

    static let sampleDeckNames = ["Rainbow Mage", "Totem Shaman", "Plague DK", "Custom Paladin", "Reno Warrior"]
}
