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

struct AchievementSubcategory: Identifiable, Hashable {
    let id: String
    let title: String
}

struct AchievementListSection {
    let path: String
    let completed: Int
    let total: Int
    let items: [AchievementItemRow]
}

@MainActor
final class AchievementsBackend: ObservableObject {
    @Published var selectedCategoryID = "hearthstone"
    @Published var selectedSubcategoryID = ""
    @Published var filter = "All achievements"
    @Published var pinnedIDs: Set<String> = []
    @Published var isLoading = false

    let filterOptions = ["All achievements", "In progress", "Completed"]
    let categories: [AchievementCategory] = MockAchievementsData.categories
    let achievements: [AchievementItemRow] = MockAchievementsData.achievements

    var selectedCategory: AchievementCategory {
        categories.first { $0.id == selectedCategoryID } ?? categories[0]
    }

    var subcategoryOptions: [AchievementSubcategory] {
        MockAchievementsData.subcategories(for: selectedCategoryID)
    }

    var selectedSubcategoryTitle: String {
        subcategoryOptions.first { $0.id == selectedSubcategoryID }?.title
            ?? subcategoryOptions.first?.title
            ?? "Achievements"
    }

    var activeSection: AchievementListSection {
        MockAchievementsData.section(for: selectedCategoryID, subcategoryID: selectedSubcategoryID)
    }

    var listPath: String { activeSection.path }
    var listCompleted: Int { activeSection.completed }
    var listTotal: Int { activeSection.total }

    var filteredAchievements: [AchievementItemRow] {
        let base = activeSection.items
        switch filter {
        case "In progress": return base.filter { $0.state == "In progress" }
        case "Completed": return base.filter { $0.state == "Completed" }
        default: return base
        }
    }

    func openCategory(_ category: AchievementCategory) {
        selectedCategoryID = category.id
        selectedSubcategoryID = MockAchievementsData.subcategories(for: category.id).first?.id ?? ""
    }

    func selectSubcategory(_ id: String) {
        guard subcategoryOptions.contains(where: { $0.id == id }) else { return }
        selectedSubcategoryID = id
    }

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

    static let tombsAmazingPlays: [AchievementItemRow] = [
        .init(id: "tt-amazing-kzrath", title: "Unstoppable - K'zrath, Plague Lord of Madness", detail: "You defeated K'zrath, Plague Lord of Madness in a single encounter", filledTiers: 0, totalTiers: 2, state: "In progress"),
        .init(id: "tt-amazing-tekahn", title: "Unstoppable - Tekahn, Plague Lord of Flame", detail: "You defeated Tekahn, Plague Lord of Flame in a single encounter", filledTiers: 0, totalTiers: 2, state: "In progress"),
        .init(id: "tt-amazing-vesh", title: "Unstoppable - Vesh, Plague Lord of Murlocs", detail: "You defeated Vesh, Plague Lord of Murlocs in a single encounter", filledTiers: 0, totalTiers: 2, state: "In progress"),
        .init(id: "tt-amazing-xatma", title: "Unstoppable - Xatma, Plague Lord of Death", detail: "You defeated Xatma, Plague Lord of Death in a single encounter (Heroic)", filledTiers: 1, totalTiers: 2, state: "Completed"),
        .init(id: "tt-amazing-tinyfins", title: "Tinyfins Invasion", detail: "Get a board full of Murloc Tinyfins in a Tombs of Terrors game", filledTiers: 1, totalTiers: 1, state: "Completed")
    ]

    static let tombsBosses: [AchievementItemRow] = [
        .init(id: "tt-boss-ammunae", title: "Ammunae", detail: "You met Ammunae", filledTiers: 0, totalTiers: 2, state: "In progress"),
        .init(id: "tt-boss-battrund", title: "Battrund", detail: "You defeated Battrund", filledTiers: 1, totalTiers: 2, state: "Completed"),
        .init(id: "tt-boss-craz", title: "Craz", detail: "You met Craz", filledTiers: 0, totalTiers: 2, state: "In progress")
    ]

    static func subcategories(for categoryID: String) -> [AchievementSubcategory] {
        guard categoryID == "tombs-terror" else { return [] }
        return [.init(id: "amazing-plays", title: "Amazing Plays"), .init(id: "bosses", title: "Bosses")]
    }

    static func section(for categoryID: String, subcategoryID: String = "") -> AchievementListSection {
        if categoryID == "tombs-terror" {
            if subcategoryID == "bosses" {
                return AchievementListSection(path: "Tombs of Terror › Bosses", completed: 99, total: 146, items: tombsBosses)
            }
            return AchievementListSection(path: "Tombs of Terror › Amazing Plays", completed: 2, total: 20, items: tombsAmazingPlays)
        }
        if categoryID == "hearthstone" {
            return AchievementListSection(path: "Hearthstone › Gameplay › General › Neutral Keywords", completed: 42, total: 65, items: achievements)
        }
        let category = categories.first { $0.id == categoryID } ?? categories[0]
        return AchievementListSection(path: "\(category.title) › Achievements", completed: category.completed, total: category.total, items: genericItems(for: category))
    }

    private static func genericItems(for category: AchievementCategory) -> [AchievementItemRow] {
        let title = category.title
        return [
            .init(id: "\(category.id)-first", title: "First \(title) Victory", detail: "Win your first \(title) match.", filledTiers: 1, totalTiers: 3, state: "In progress"),
            .init(id: "\(category.id)-veteran", title: "\(title) Veteran", detail: "Win 25 \(title) matches.", filledTiers: 2, totalTiers: 3, state: "In progress"),
            .init(id: "\(category.id)-master", title: "\(title) Master", detail: "Win 100 \(title) matches.", filledTiers: 0, totalTiers: 3, state: "In progress"),
            .init(id: "\(category.id)-completionist", title: "\(title) Completionist", detail: "Complete every \(title) achievement.", filledTiers: 3, totalTiers: 3, state: "Completed")
        ]
    }
}
