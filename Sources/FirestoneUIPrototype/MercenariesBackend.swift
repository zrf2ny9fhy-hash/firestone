import Foundation
import SwiftUI

struct MercenaryProgressionRow: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let level: Int
    let role: String
    let xp: String
    let maxLevel: Bool
    let coinsLeft: Int
    let coinsNeeded: Int
    let coinsToFarm: Int
    let tasksDone: Int
    let tasksTotal: Int
    let maxedTasks: Bool
    let abilityProgress: [Int]
    let abilityLevels: [Int]
    let equipmentLevels: [Int]
    let owned: Bool

    var taskLabel: String { maxedTasks ? "Maxed!" : "\(tasksDone)/\(tasksTotal)" }
}

struct MercenaryTeam: Identifiable, Hashable {
    let id: String
    let name: String
    let region: String
    let members: [String]
    let games: Int
    let winRate: Int
    let used: String
}

@MainActor
final class MercenariesBackend: ObservableObject {
    @Published var upgradeFilter = "All upgrades"
    @Published var ownershipFilter = "Owned and missing"
    @Published var searchText = ""
    @Published var nameAscending = true
    @Published var teamRegion = "All regions"
    @Published var isLoading = false

    let upgradeOptions = ["All upgrades", "Missing upgrades", "Fully upgraded"]
    let ownershipOptions = ["Owned and missing", "Owned only", "Missing only"]
    let teamRegionOptions = ["All regions", "Americas", "Europe", "Asia", "China"]
    @Published private(set) var rows = [MercenaryProgressionRow]()
    @Published private(set) var issue = ""
    let teams:[MercenaryTeam]
    init(fixtures:Bool = false) {
        teams = fixtures ? MockMercenariesData.teams : []
        if fixtures { rows = MockMercenariesData.rows }
        else { update() }
    }
    func update(_ url:URL? = nil) {
        do {
            rows = try ProgressFile.load("mercenaries",from:url,as:MercenaryProgressionRow.self) {
                !$0.name.isEmpty && $0.abilityProgress.count == $0.abilityLevels.count &&
                $0.abilityProgress.count <= 3 && $0.equipmentLevels.count <= 3 &&
                $0.tasksDone >= 0 && $0.tasksTotal >= $0.tasksDone && $0.level >= 0
            }
            issue = ""
        } catch { issue = "无法读取佣兵进度，请核对 JSON 文件。原记录已保留。" }
    }

    var filteredRows: [MercenaryProgressionRow] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = rows.filter { row in
            (needle.isEmpty || row.name.localizedCaseInsensitiveContains(needle))
                && (ownershipFilter == "Owned and missing" || (ownershipFilter == "Owned only" ? row.owned : !row.owned))
                && (upgradeFilter == "All upgrades" || (upgradeFilter == "Fully upgraded" ? row.maxedTasks : !row.maxedTasks))
        }
        return filtered.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == (nameAscending ? .orderedAscending : .orderedDescending)
        }
    }

    var filteredTeams: [MercenaryTeam] {
        teams.filter { teamRegion == "All regions" || $0.region == teamRegion }
    }

    func toggleNameSort() {
        nameAscending.toggle()
    }


}

enum MockMercenariesData {
    static let rows: [MercenaryProgressionRow] = [
        .init(id: "m1", name: "Alexstrasza", level: 30, role: "Fighter", xp: "Max level!", maxLevel: true, coinsLeft: 82, coinsNeeded: 568, coinsToFarm: 413, tasksDone: 16, tasksTotal: 18, maxedTasks: false, abilityProgress: [5,5,5], abilityLevels: [6,5,5], equipmentLevels: [2,4,2], owned: true),
        .init(id: "m2", name: "Anduin Wrynn", level: 30, role: "Protector", xp: "Max level!", maxLevel: true, coinsLeft: 75, coinsNeeded: 1775, coinsToFarm: 1040, tasksDone: 7, tasksTotal: 18, maxedTasks: false, abilityProgress: [4,2,2], abilityLevels: [4,5,3], equipmentLevels: [1,4,1], owned: true),
        .init(id: "m3", name: "Antonidas", level: 30, role: "Caster", xp: "Max level!", maxLevel: true, coinsLeft: 27, coinsNeeded: 1073, coinsToFarm: 398, tasksDone: 8, tasksTotal: 18, maxedTasks: false, abilityProgress: [4,5,3], abilityLevels: [4,7,7], equipmentLevels: [2,2,4], owned: true),
        .init(id: "m4", name: "Aranna Starseeker", level: 30, role: "Fighter", xp: "Max level!", maxLevel: true, coinsLeft: 69, coinsNeeded: 2056, coinsToFarm: 1016, tasksDone: 0, tasksTotal: 18, maxedTasks: false, abilityProgress: [4,1,1], abilityLevels: [6,9,2], equipmentLevels: [3,1,1], owned: true),
        .init(id: "m5", name: "Archimonde", level: 30, role: "Fighter", xp: "Max level!", maxLevel: true, coinsLeft: 88, coinsNeeded: 2087, coinsToFarm: 1047, tasksDone: 0, tasksTotal: 18, maxedTasks: false, abilityProgress: [2,2,1], abilityLevels: [4,6,3], equipmentLevels: [1,4,1], owned: true),
        .init(id: "m6", name: "Arfus", level: 1, role: "Protector", xp: "0/25", maxLevel: false, coinsLeft: 57, coinsNeeded: 2643, coinsToFarm: 1603, tasksDone: 0, tasksTotal: 18, maxedTasks: false, abilityProgress: [1,1,1], abilityLevels: [5,5,7], equipmentLevels: [1,1,1], owned: true),
        .init(id: "m7", name: "Baine Bloodhoof", level: 30, role: "Fighter", xp: "Max level!", maxLevel: true, coinsLeft: 152, coinsNeeded: 2148, coinsToFarm: 1108, tasksDone: 0, tasksTotal: 18, maxedTasks: false, abilityProgress: [2,2,2], abilityLevels: [7,3,10], equipmentLevels: [1,3,1], owned: true),
        .init(id: "m8", name: "Balinda Stonehearth", level: 1, role: "Caster", xp: "0/25", maxLevel: false, coinsLeft: 244, coinsNeeded: 2456, coinsToFarm: 1416, tasksDone: 0, tasksTotal: 18, maxedTasks: false, abilityProgress: [1,1,1], abilityLevels: [3,4,7], equipmentLevels: [1,1,1], owned: false),
        .init(id: "m9", name: "Baron Geddon", level: 30, role: "Fighter", xp: "Max level!", maxLevel: true, coinsLeft: 49, coinsNeeded: 126, coinsToFarm: 126, tasksDone: 18, tasksTotal: 18, maxedTasks: true, abilityProgress: [5,5,5], abilityLevels: [7,6,5], equipmentLevels: [3,4,4], owned: true)
    ]

    static let teams: [MercenaryTeam] = [
        .init(id: "t1", name: "Nature", region: "Europe", members: ["Malfurion Stormrage", "Guff Runetotem", "Bru'kan", "Brightwing", "Ysera"], games: 1, winRate: 0, used: "Oct 26, 2023")
    ]
}
