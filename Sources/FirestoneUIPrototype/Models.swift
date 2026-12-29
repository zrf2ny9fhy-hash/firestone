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
    case mercenaries
    case tavernBrawl = "tavern-brawl"
    case replays
    case achievements
    case collection
    case profile
    case communities
    case streams
    case live
    case ai
    case premium
    case login
    case general

    var id: String { rawValue }

    static let rail: [AppSection] = [
        .constructed, .battlegrounds, .arena, .tavernBrawl, .mercenaries,
        .replays, .achievements, .collection, .profile, .streams, .live, .ai,
        .premium, .login
    ]

    var title: String {
        switch self {
        case .constructed: "构筑"
        case .battlegrounds: "酒馆战棋"
        case .arena: "竞技模式"
        case .mercenaries: "佣兵战纪"
        case .tavernBrawl: "乱斗模式"
        case .replays: "回放"
        case .achievements: "成就"
        case .collection: "我的收藏"
        case .profile: "个人资料"
        case .communities: "Communities"
        case .streams: "直播"
        case .live: "局面推演"
        case .ai: "AI 训练"
        case .premium: "高级会员"
        case .login: "账号"
        case .general: "Settings"
        }
    }

    var iconAsset: String? {
        switch self {
        case .constructed: "decktracker"
        case .battlegrounds: "battlegrounds"
        case .arena: "arena"
        case .mercenaries: "mercenaries"
        case .tavernBrawl: "tavern_brawl"
        case .replays: "replays"
        case .achievements: "achievements"
        case .collection: "collection"
        case .profile: "profile"
        case .communities: "community"
        case .streams: "streams"
        case .premium: "go_premium"
        case .general: "general"
        case .login: "firestone_logo_no_text"
        case .live, .ai: nil
        }
    }

    var symbol: String? {
        switch self {
        case .live: "figure.fencing"
        case .login: "person.crop.circle.fill"
        default: nil
        }
    }

    var tabs: [PageTab] {
        switch self {
        case .constructed:
            [PageTab(id: "decks", title: "我的套牌"), PageTab(id: "meta-decks", title: "环境套牌"),
             PageTab(id: "meta-archetypes", title: "环境套牌类型"), PageTab(id: "card-library", title: "卡牌"),
             PageTab(id: "stats", title: "统计数据"), PageTab(id: "ranking", title: "天梯排名"),
             PageTab(id: "deckbuilder", title: "构筑套牌")]
        case .battlegrounds:
            [PageTab(id: "your-stats", title: "你的统计概况"), PageTab(id: "personal-heroes", title: "英雄"),
             PageTab(id: "meta-comps", title: "流派"), PageTab(id: "meta-cards", title: "卡牌"),
             PageTab(id: "personal-rating", title: "等级"), PageTab(id: "perfect-games", title: "精彩对局"),
             PageTab(id: "leaderboard", title: "排行榜"), PageTab(id: "simulator", title: "模拟器")]
        case .arena:
            [PageTab(id: "arena-runs", title: "我的轮次"), PageTab(id: "arena-stats", title: "个人数据"),
             PageTab(id: "class-tier-list", title: "职业评级表"), PageTab(id: "card-stats", title: "卡牌"),
             PageTab(id: "arena-high-wins-runs", title: "高胜轮次")]
        case .mercenaries:
            [PageTab(id:"progression",title:"养成进度")]
        case .tavernBrawl:
            [PageTab(id:"overview",title:"概览"),PageTab(id:"meta",title:"环境"),PageTab(id:"personal",title:"个人套牌")]
        case .replays:
            [PageTab(id: "list", title: "回放")]
        case .achievements:
            [PageTab(id: "categories", title: "类别"), PageTab(id: "list", title: "成就")]
        case .collection:
            [PageTab(id: "cards", title: "卡牌"), PageTab(id: "card-backs", title: "卡背图案"),
             PageTab(id: "portraits", title: "英雄"), PageTab(id: "coins", title: "幸运币"), PageTab(id: "packs", title: "卡牌包")]
        case .profile:
            [PageTab(id: "match-stats", title: "对战数据")]
        case .communities:
            [PageTab(id: "my-communities", title: "My communities"), PageTab(id: "manage", title: "Manage")]
        case .streams:
            [PageTab(id: "live-streams", title: "直播")]
        case .ai:
            AIMode.allCases.map { PageTab(id: $0.rawValue, title: $0.title) }
        case .live:
            [PageTab(id: "overview", title: "局面推演")]
        case .premium:
            [PageTab(id: "duels", title: "高级会员")]
        case .login:
            [PageTab(id: "account", title: "账号")]
        case .general:
            [PageTab(id: "general", title: "General")]
        }
    }

    var preferredTab: String { self == .ai ? AIMode.bg.rawValue : tabs[0].id }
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
