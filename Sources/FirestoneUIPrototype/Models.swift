import Foundation

struct PageTab: Identifiable, Hashable {
    let id: String
    let title: String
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
        .constructed, .battlegrounds, .arena, .duels, .tavernBrawl, .mercenaries,
        .replays, .achievements, .collection, .profile, .streams,
        .premium, .login
    ]

    var title: String {
        switch self {
        case .constructed: "构筑模式"
        case .battlegrounds: "酒馆战棋"
        case .arena: "竞技场"
        case .duels: "对决模式"
        case .tavernBrawl: "乱斗模式"
        case .mercenaries: "佣兵战纪"
        case .replays: "对局回放"
        case .achievements: "成就"
        case .collection: "收藏"
        case .profile: "个人档案"
        case .communities: "社区"
        case .streams: "直播"
        case .live: "实时"
        case .premium: "会员"
        case .login: "账号"
        case .general: "设置"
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
             PageTab(id: "meta-archetypes", title: "环境流派"), PageTab(id: "stats", title: "统计"),
             PageTab(id: "ranking", title: "排行"), PageTab(id: "deckbuilder", title: "套牌构筑器")]
        case .battlegrounds:
            [PageTab(id: "your-stats", title: "我的统计"), PageTab(id: "personal-heroes", title: "英雄"),
             PageTab(id: "meta-quests", title: "任务"), PageTab(id: "meta-trinkets", title: "饰品"),
             PageTab(id: "personal-rating", title: "评分"), PageTab(id: "records-broken", title: "破纪录"),
             PageTab(id: "perfect-games", title: "完美对局"), PageTab(id: "leaderboard", title: "排行榜"),
             PageTab(id: "simulator", title: "模拟器")]
        case .arena:
            [PageTab(id: "arena-runs", title: "我的场次"), PageTab(id: "arena-stats", title: "我的统计"),
             PageTab(id: "class-tier-list", title: "职业梯队"), PageTab(id: "card-stats", title: "卡牌统计"),
             PageTab(id: "arena-high-wins-runs", title: "高胜场次")]
        case .duels:
            [PageTab(id: "runs", title: "我的场次"), PageTab(id: "decks", title: "我的套牌"),
             PageTab(id: "heroes", title: "英雄"), PageTab(id: "treasures", title: "宝藏"),
             PageTab(id: "high-wins", title: "高胜套牌"), PageTab(id: "leaderboard", title: "排行榜"),
             PageTab(id: "buckets", title: "卡池"), PageTab(id: "deckbuilder", title: "套牌构筑器")]
        case .tavernBrawl:
            [PageTab(id: "meta", title: "环境")]
        case .mercenaries:
            [PageTab(id: "personal-hero-stats", title: "进度"), PageTab(id: "my-teams", title: "我的 PVP 队伍")]
        case .replays:
            [PageTab(id: "list", title: "对局回放"), PageTab(id: "match-details", title: "对局详情")]
        case .achievements:
            [PageTab(id: "categories", title: "分类"), PageTab(id: "list", title: "成就")]
        case .collection:
            [PageTab(id: "cards", title: "卡牌"), PageTab(id: "card-backs", title: "卡背"),
             PageTab(id: "portraits", title: "英雄皮肤"), PageTab(id: "coins", title: "幸运币"), PageTab(id: "packs", title: "卡包")]
        case .profile:
            [PageTab(id: "match-stats", title: "对局统计"), PageTab(id: "xp-graph", title: "经验曲线")]
        case .communities:
            [PageTab(id: "my-communities", title: "我的社区"), PageTab(id: "manage", title: "管理")]
        case .streams:
            [PageTab(id: "live-streams", title: "直播中")]
        case .live:
            [PageTab(id: "overview", title: "实时")]
        case .premium:
            [PageTab(id: "duels", title: "对决会员")]
        case .login:
            [PageTab(id: "account", title: "账号")]
        case .general:
            [PageTab(id: "general", title: "通用")]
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
        .init(id: "dk", name: "死亡骑士", winrate: "58.9%", matches: "107", wins: "63", losses: "44", good: true),
        .init(id: "druid", name: "德鲁伊", winrate: "57.8%", matches: "552", wins: "319", losses: "233", good: true),
        .init(id: "hunter", name: "猎人", winrate: "60.5%", matches: "960", wins: "580", losses: "379", good: true),
        .init(id: "mage", name: "法师", winrate: "45.9%", matches: "475", wins: "218", losses: "257", good: false),
        .init(id: "paladin", name: "圣骑士", winrate: "53.5%", matches: "402", wins: "215", losses: "187", good: true),
        .init(id: "priest", name: "牧师", winrate: "52.9%", matches: "348", wins: "184", losses: "164", good: true),
        .init(id: "rogue", name: "潜行者", winrate: "43.0%", matches: "179", wins: "77", losses: "102", good: false),
        .init(id: "shaman", name: "萨满祭司", winrate: "45.0%", matches: "200", wins: "90", losses: "110", good: false),
        .init(id: "warlock", name: "术士", winrate: "60.6%", matches: "754", wins: "457", losses: "297", good: true),
        .init(id: "warrior", name: "战士", winrate: "45.5%", matches: "503", wins: "229", losses: "274", good: false),
        .init(id: "dh", name: "恶魔猎手", winrate: "45.5%", matches: "55", wins: "25", losses: "30", good: false)
    ]

    static let sampleDeckNames = ["彩虹法师", "图腾萨满", "瘟疫 DK", "自定义圣骑士", "雷诺战士"]
}
