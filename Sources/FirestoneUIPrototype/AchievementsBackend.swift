import Foundation
import SwiftUI

struct AchievementCategory: Identifiable, Hashable {
    let id: String
    let title: String
    let completed: Int
    let total: Int
    let symbol: String

    var progress: Double { total > 0 ? Double(completed) / Double(total) : 0 }
}

struct AchievementItemRow: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let filledTiers: Int
    let totalTiers: Int
    let state: String
}

@MainActor
final class AchievementsBackend: ObservableObject {
    @Published var selectedCategoryID = "hearthstone"
    @Published var filter = "All achievements"
    @Published var pinnedIDs: Set<String> = []
    @Published var isLoading = false

    let filterOptions = ["All achievements", "In progress", "Completed"]
    let categories: [AchievementCategory] = MockAchievementsData.categories
    let achievements: [AchievementItemRow] = MockAchievementsData.achievements
    let listPath = "Hearthstone › Gameplay › General › Neutral Keywords"
    let listCompleted = 42
    let listTotal = 65

    var selectedCategory: AchievementCategory {
        categories.first { $0.id == selectedCategoryID } ?? categories[0]
    }

    var filteredAchievements: [AchievementItemRow] {
        switch filter {
        case "In progress": achievements.filter { $0.state == "In progress" }
        case "Completed": achievements.filter { $0.state == "Completed" }
        default: achievements
        }
    }

    func openCategory(_ category: AchievementCategory) { selectedCategoryID = category.id }
    func togglePin(_ id: String) {
        if pinnedIDs.contains(id) { pinnedIDs.remove(id) } else { pinnedIDs.insert(id) }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 80_000_000)
        isLoading = false
    }
}

enum MockAchievementsData {
    static let categories: [AchievementCategory] = [
        .init(id: "hearthstone", title: "Hearthstone", completed: 2300, total: 4140, symbol: "flame.fill"),
        .init(id: "global", title: "Global", completed: 34, total: 39, symbol: "globe"),
        .init(id: "ladder", title: "Ladder", completed: 19, total: 60, symbol: "star.fill"),
        .init(id: "amazing-plays", title: "Amazing Plays", completed: 24, total: 50, symbol: "film.fill"),
        .init(id: "deckbuilding", title: "Deckbuilding", completed: 10, total: 95, symbol: "rectangle.stack.fill"),
        .init(id: "thijs", title: "Thijs", completed: 11, total: 14, symbol: "cup.and.saucer.fill"),
        .init(id: "battlegrounds", title: "Battlegrounds", completed: 253, total: 278, symbol: "crown.fill"),
        .init(id: "galakrond", title: "Galakrond", completed: 15, total: 254, symbol: "drop.fill"),
        .init(id: "tombs-terror", title: "Tombs of Ter...", completed: 181, total: 298, symbol: "map.fill"),
        .init(id: "dalaran", title: "Dalaran Heist", completed: 103, total: 358, symbol: "lock.fill"),
        .init(id: "rumble", title: "Rumble Run", completed: 89, total: 306, symbol: "shield.fill"),
        .init(id: "monster-hunt", title: "Monster Hunt", completed: 118, total: 211, symbol: "bolt.fill"),
        .init(id: "dungeon-run", title: "Dungeon Run", completed: 103, total: 214, symbol: "door.left.hand.open")
    ]

    static let achievements: [AchievementItemRow] = [
        .init(id: "a1", title: "Bubble Buddies For Life", detail: "Play 1000 minions with Divine Shield. (631 already done)", filledTiers: 4, totalTiers: 5, state: "In progress"),
        .init(id: "a2", title: "D-A-M-A-G-E", detail: "Play 300 minions with Spell Damage. (255 already done)", filledTiers: 4, totalTiers: 5, state: "In progress"),
        .init(id: "a3", title: "Dance with Death", detail: "Play 3000 cards with Deathrattle. (2084 already done)", filledTiers: 4, totalTiers: 5, state: "In progress"),
        .init(id: "a4", title: "Dear Diary...", detail: "Play 500 Secrets. (417 already done)", filledTiers: 4, totalTiers: 5, state: "In progress"),
        .init(id: "a5", title: "FOR THE ACHIEVEMENT!!!", detail: "Play 15000 cards with Battlecry. (8406 already done)", filledTiers: 5, totalTiers: 5, state: "Completed"),
        .init(id: "a6", title: "Finley's Thesis", detail: "Discover 10000 cards. (3907 already done)", filledTiers: 4, totalTiers: 5, state: "In progress")
    ]
}
