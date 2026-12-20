import Foundation
import SwiftUI

struct TavernBrawlClassStat: Identifiable, Hashable {
    let id: String
    let heroClass: String
    let winrate: Double
    let games: Int
    let symbol: String

    var winrateLabel: String { String(format: "%.1f%% winrate", winrate) }
    var gamesLabel: String { "\(games) games" }
    var deckCode: String { "AAECAfHhBA-\(id)-mock-tavern-brawl-deck" }
}

@MainActor
final class TavernBrawlMetaBackend: ObservableObject {
    @Published var isLoading = false
    let startedLabel = "Tavern Brawl, started on November 8"
    let entries: [TavernBrawlClassStat] = MockTavernBrawlData.entries

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 80_000_000)
        isLoading = false
    }
}

enum MockTavernBrawlData {
    // Class order verified by matching the 11 circular icons in reference 079 against ClassIcons:
    // Priest, Paladin, Warrior, Shaman, Death Knight, Druid, Hunter, Warlock, Mage, Rogue, Demon Hunter.
    static let entries: [TavernBrawlClassStat] = [
        .init(id: "priest", heroClass: "Priest", winrate: 58.6, games: 8517, symbol: "cross.fill"),
        .init(id: "paladin", heroClass: "Paladin", winrate: 56.9, games: 1411, symbol: "shield.fill"),
        .init(id: "warrior", heroClass: "Warrior", winrate: 55.1, games: 1688, symbol: "shield.lefthalf.filled"),
        .init(id: "shaman", heroClass: "Shaman", winrate: 51.0, games: 959, symbol: "bolt.fill"),
        .init(id: "death-knight", heroClass: "Death Knight", winrate: 50.5, games: 3222, symbol: "snowflake"),
        .init(id: "druid", heroClass: "Druid", winrate: 49.4, games: 4070, symbol: "leaf.fill"),
        .init(id: "hunter", heroClass: "Hunter", winrate: 49.4, games: 1317, symbol: "scope"),
        .init(id: "warlock", heroClass: "Warlock", winrate: 48.1, games: 1835, symbol: "sparkles"),
        .init(id: "mage", heroClass: "Mage", winrate: 47.7, games: 4521, symbol: "wand.and.stars"),
        .init(id: "rogue", heroClass: "Rogue", winrate: 45.0, games: 2192, symbol: "chevron.left.forwardslash.chevron.right"),
        .init(id: "demon-hunter", heroClass: "Demon Hunter", winrate: 41.9, games: 1268, symbol: "flame.fill")
    ]
}
