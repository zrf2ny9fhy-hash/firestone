import Foundation
import SwiftUI

struct MetaCardEntry: Identifiable, Hashable {
    let id: String
    let name: String
    let cost: Int
    let count: Int
    let isLegendary: Bool
}

struct MetaDeckRow: Identifiable, Hashable {
    let id: String
    let heroClass: String
    let archetype: String
    let cost: Int
    let winrate: Double
    let games: Int
    let detail: MetaDeckDetail

    var winrateLabel: String { String(format: "%.1f%%", winrate) }
}

struct MetaDeckDetail: Hashable {
    let format: String
    let coreCards: [MetaCardEntry]
    let removedCards: [MetaCardEntry]
    let addedCards: [MetaCardEntry]
}

@MainActor
final class ConstructedMetaBackend: ObservableObject {
    @Published var rows: [MetaDeckRow] = []
    @Published var isLoading = false
    @Published var format = "Standard"
    @Published var patch = "Last patch"
    @Published var rank = "Top 2000 legend"
    @Published var heroClass = "All classes"
    @Published var archetype = "All archetypes"
    @Published var minGames = "200 games"
    @Published var dust = "All dusts"
    @Published var conservativeWinrate = false

    var filteredRows: [MetaDeckRow] {
        rows.filter { row in
            (heroClass == "All classes" || row.heroClass == heroClass)
                && (archetype == "All archetypes" || row.archetype == archetype)
                && row.games >= Self.minimumGames(for: minGames)
                && (dust == "All dusts" || (dust == "0 dust" && row.cost == 0))
        }
        .sorted { conservativeWinrate ? $0.winrate < $1.winrate : $0.winrate > $1.winrate }
    }

    private static func minimumGames(for label: String) -> Int {
        Int(label.split(separator: " ").first ?? "200") ?? 200
    }

    func loadIfNeeded() async {
        guard rows.isEmpty, !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 180_000_000)
        rows = MockMetaData.rows
        isLoading = false
    }
}

enum MockMetaData {
    static let warriorCore: [MetaCardEntry] = [
        .init(id: "w1", name: "Foul Egg", cost: 1, count: 2, isLegendary: false),
        .init(id: "w2", name: "Sanguine Depths", cost: 1, count: 2, isLegendary: false),
        .init(id: "w3", name: "Sunfury Champion", cost: 1, count: 2, isLegendary: false),
        .init(id: "w4", name: "Anima Extractor", cost: 2, count: 2, isLegendary: false),
        .init(id: "w5", name: "Battleworn Faceless", cost: 2, count: 2, isLegendary: false),
        .init(id: "w6", name: "Crazed Wretch", cost: 2, count: 2, isLegendary: false),
        .init(id: "w7", name: "Embers of Strength", cost: 2, count: 2, isLegendary: false),
        .init(id: "w8", name: "Jam Session", cost: 2, count: 2, isLegendary: false),
        .init(id: "w9", name: "Roaring Applause", cost: 2, count: 2, isLegendary: false),
        .init(id: "w10", name: "Acolyte of Pain", cost: 3, count: 2, isLegendary: false),
        .init(id: "w11", name: "Imbued Axe", cost: 3, count: 2, isLegendary: false),
        .init(id: "w12", name: "Steam Guardian", cost: 3, count: 2, isLegendary: false),
        .init(id: "w13", name: "Light of the Phoenix", cost: 4, count: 2, isLegendary: false),
        .init(id: "w14", name: "Thor'ibore", cost: 4, count: 1, isLegendary: true),
        .init(id: "w15", name: "Trial by Fire", cost: 6, count: 2, isLegendary: false)
    ]
    static let warriorRemoved: [MetaCardEntry] = [.init(id: "wr1", name: "Roaring Applause", cost: 2, count: 1, isLegendary: false)]
    static let warriorAdded: [MetaCardEntry] = [
        .init(id: "wa1", name: "Acolyte of Pain", cost: 3, count: 1, isLegendary: false),
        .init(id: "wa2", name: "Decimator Olgra", cost: 6, count: 1, isLegendary: true),
        .init(id: "wa3", name: "Remornia, Living Blade", cost: 7, count: 1, isLegendary: true),
        .init(id: "wa4", name: "Grommash Hellscream", cost: 8, count: 1, isLegendary: true)
    ]
    static let warrior = MetaDeckDetail(format: "Standard", coreCards: warriorCore, removedCards: warriorRemoved, addedCards: warriorAdded)

    static let rows: [MetaDeckRow] = [
        .init(id: "m01", heroClass: "Warrior", archetype: "Enrage Warrior", cost: 0, winrate: 54.4, games: 3000, detail: warrior),
        .init(id: "m02", heroClass: "Mage", archetype: "Rainbow Mage", cost: 0, winrate: 50.1, games: 3000, detail: .init(format: "Standard", coreCards: [], removedCards: [], addedCards: [])),
        .init(id: "m03", heroClass: "Rogue", archetype: "Mech Rogue", cost: 80, winrate: 50.2, games: 2000, detail: .init(format: "Standard", coreCards: [], removedCards: [], addedCards: [])),
        .init(id: "m04", heroClass: "Warrior", archetype: "Enrage Warrior", cost: 0, winrate: 54.0, games: 2000, detail: warrior),
        .init(id: "m05", heroClass: "Warrior", archetype: "Enrage Warrior", cost: 0, winrate: 50.3, games: 1000, detail: warrior),
        .init(id: "m06", heroClass: "Warrior", archetype: "Odyn Warrior", cost: 80, winrate: 50.2, games: 1000, detail: .init(format: "Standard", coreCards: [], removedCards: [], addedCards: []))
    ]
}
