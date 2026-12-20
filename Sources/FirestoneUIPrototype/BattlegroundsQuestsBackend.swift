import Foundation
import SwiftUI

struct BGQuest: Identifiable, Hashable {
    let id: String
    let name: String
    let games: Int
    let avgTurns: Double
    let tier: String
}

struct BGReward: Identifiable, Hashable {
    let id: String
    let name: String
    let games: Int
    let avgPlacement: Double
    let tier: String
}

enum BGTierMode: String, CaseIterable {
    case quests = "Quests"
    case rewards = "Rewards"
}

@MainActor
final class BattlegroundsQuestsBackend: ObservableObject {
    @Published var mode: BGTierMode = .quests
    @Published var query = ""
    @Published var questRank = "All ranks"
    @Published var questTime = "Past 30 days"
    @Published var rewardRank = "Top 50% (6100+)"
    @Published var rewardTime = "Last patch"
    @Published var groupBy = "Tier"

    let questRankOptions = ["All ranks", "Top 50%", "Top 20%"]
    let questTimeOptions = ["Past 7 days", "Past 30 days", "All time"]
    let rewardRankOptions = ["Top 50% (6100+)", "Top 20%", "Top 1%"]
    let rewardTimeOptions = ["Last patch", "Past 30 days", "All patches"]

    let quests: [BGQuest] = MockBGQuestData.quests
    let rewards: [BGReward] = MockBGQuestData.rewards

    init() {
        if CommandLine.arguments.contains("--bg-rewards") { mode = .rewards }
    }

    var filteredQuests: [BGQuest] {
        quests.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    var filteredRewards: [BGReward] {
        rewards.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }

    var questTiers: [(name: String, quests: [BGQuest])] {
        ["Tier A", "Tier B"].compactMap { tier in
            let rows = filteredQuests.filter { $0.tier == tier }
            return rows.isEmpty ? nil : (tier, rows)
        }
    }
    var rewardTiers: [(name: String, rewards: [BGReward])] {
        ["Tier S", "Tier A", "Tier B"].compactMap { tier in
            let rows = filteredRewards.filter { $0.tier == tier }
            return rows.isEmpty ? nil : (tier, rows)
        }
    }
}

enum MockBGQuestData {
    static let quests: [BGQuest] = [
        .init(id: "q1", name: "Hire an Investigator - 3", games: 678, avgTurns: 4.22, tier: "Tier A"),
        .init(id: "q2", name: "Sort It All Out - 4", games: 733, avgTurns: 5.58, tier: "Tier B"),
        .init(id: "q3", name: "Exhume the Bones - 7", games: 2335, avgTurns: 6.34, tier: "Tier B"),
        .init(id: "q4", name: "Unlikely Duo - 5", games: 10972, avgTurns: 6.41, tier: "Tier B"),
        .init(id: "q5", name: "Find the Murder Weapon - 16", games: 2703, avgTurns: 6.42, tier: "Tier B"),
        .init(id: "q6", name: "Track the Footprints - 8", games: 2176, avgTurns: 7.03, tier: "Tier B"),
        .init(id: "q7", name: "Round Up the Suspects - 18", games: 4281, avgTurns: 7.06, tier: "Tier B"),
        .init(id: "q8", name: "Reenact the Murder - 19", games: 4419, avgTurns: 7.26, tier: "Tier B"),
        .init(id: "q9", name: "Crack the Case - 11", games: 4564, avgTurns: 7.41, tier: "Tier B"),
        .init(id: "q10", name: "Cry for Help - 4", games: 1022, avgTurns: 7.68, tier: "Tier B")
    ]
    static let rewards: [BGReward] = [
        .init(id: "r1", name: "Stable Amalgamation", games: 2905, avgPlacement: 3.49, tier: "Tier S"),
        .init(id: "r2", name: "Turbulent Tombs", games: 2165, avgPlacement: 3.96, tier: "Tier A"),
        .init(id: "r3", name: "Double-Headed Reward", games: 6363, avgPlacement: 4.09, tier: "Tier B"),
        .init(id: "r4", name: "Snicker Snacks", games: 2235, avgPlacement: 4.14, tier: "Tier B"),
        .init(id: "r5", name: "Menagerie Mayhem", games: 252, avgPlacement: 4.16, tier: "Tier B"),
        .init(id: "r6", name: "Gilnean War Horn", games: 2281, avgPlacement: 4.20, tier: "Tier B"),
        .init(id: "r7", name: "Evil Twin", games: 1019, avgPlacement: 4.20, tier: "Tier B"),
        .init(id: "r8", name: "Hidden Treasure Vault", games: 2223, avgPlacement: 4.20, tier: "Tier B")
    ]
}
