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
    @Published var format = "标准"
    @Published var patch = "上个补丁"
    @Published var rank = "前 2000 名传说"
    @Published var heroClass = "全部职业"
    @Published var archetype = "全部流派"
    @Published var minGames = "至少 200 场"
    @Published var dust = "全部尘量"
    @Published var conservativeWinrate = false

    var filteredRows: [MetaDeckRow] {
        rows.filter { row in
            (heroClass == "全部职业" || row.heroClass == heroClass)
                && (archetype == "全部流派" || row.archetype == archetype)
                && row.games >= Self.minimumGames(for: minGames)
                && (dust == "全部尘量" || (dust == "0 尘" && row.cost == 0))
        }
        .sorted { conservativeWinrate ? $0.winrate < $1.winrate : $0.winrate > $1.winrate }
    }

    private static func minimumGames(for label: String) -> Int {
        Int(label.filter(\.isNumber)) ?? 200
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
    static let warrior = MetaDeckDetail(format: "标准", coreCards: warriorCore, removedCards: warriorRemoved, addedCards: warriorAdded)

    static let rows: [MetaDeckRow] = [
        .init(id: "m01", heroClass: "战士", archetype: "激怒战", cost: 0, winrate: 54.4, games: 3000, detail: warrior),
        .init(id: "m02", heroClass: "法师", archetype: "彩虹法师", cost: 0, winrate: 50.1, games: 3000, detail: .init(format: "标准", coreCards: [], removedCards: [], addedCards: [])),
        .init(id: "m03", heroClass: "潜行者", archetype: "机械贼", cost: 80, winrate: 50.2, games: 2000, detail: .init(format: "标准", coreCards: [], removedCards: [], addedCards: [])),
        .init(id: "m04", heroClass: "战士", archetype: "激怒战", cost: 0, winrate: 54.0, games: 2000, detail: warrior),
        .init(id: "m05", heroClass: "战士", archetype: "激怒战", cost: 0, winrate: 50.3, games: 1000, detail: warrior),
        .init(id: "m06", heroClass: "战士", archetype: "奥丁战", cost: 80, winrate: 50.2, games: 1000, detail: .init(format: "标准", coreCards: [], removedCards: [], addedCards: []))
    ]
}
