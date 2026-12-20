import Foundation
import SwiftUI

struct CollectionCoinItem: Identifiable, Hashable {
    let id: Int
    let name: String
    let description: String
}

@MainActor
final class CollectionExtrasBackend: ObservableObject {
    @Published var cardBackFilter = "All"
    @Published var coinFilter = "All"
    @Published var portraitSource = "All"
    @Published var portraitMode = "Constructed"
    @Published var packOnlyMainPacks = false
    @Published var pityPack: CollectionPackItem? = nil
    @Published var isLoading = false

    let cardBackFilterOptions = ["All", "Owned", "Missing", "Seasonal"]
    let coinFilterOptions = ["All", "Owned", "Missing"]
    let portraitSourceOptions = ["All", "Standard", "Wild"]
    let portraitModeOptions = ["Constructed", "Battlegrounds"]
    let cardBackOwned = 138
    let cardBackTotal = 258
    let coinOwned = 14
    let coinTotal = 20
    let coins: [CollectionCoinItem] = (0..<20).map { index in
        .init(id: index, name: "The Coin", description: "Gain 1 Mana Crystal this turn only.")
    }

    var cardBackCount: Int {
        switch cardBackFilter {
        case "Owned": return cardBackOwned
        case "Missing": return cardBackTotal - cardBackOwned
        default: return cardBackTotal
        }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
        if CommandLine.arguments.contains("--collection-pity"), let pack = MockCollectionExtrasData.packs.first(where: { $0.id == "p10" }) {
            pityPack = pack
        }
    }
}

struct CollectionPortraitItem: Identifiable, Hashable {
    let id: String
    let name: String
    let heroClass: String
}
struct CollectionPortraitGroup: Identifiable, Hashable {
    let id: String
    let title: String
    let items: [CollectionPortraitItem]
}

struct CollectionPackItem: Identifiable, Hashable {
    let id: String
    let name: String
    let count: Int
    let group: String
    let symbol: String
    let tint: Double
}

extension CollectionExtrasBackend {
    static let portraitTotal = 379
    static let portraitOwned = 146
}

extension CollectionExtrasBackend {
    var portraitGroups: [CollectionPortraitGroup] { MockCollectionExtrasData.portraitGroups }
    var packGroups: [(title: String, subtitle: String, items: [CollectionPackItem])] {
        let main = MockCollectionExtrasData.packs.filter { $0.group == "Main" }
        let special = MockCollectionExtrasData.packs.filter { $0.group == "Special" }
        let other = MockCollectionExtrasData.packs.filter { $0.group == "Other" }
        var result: [(title: String, subtitle: String, items: [CollectionPackItem])] = []
        if !main.isEmpty { result.append(("Main sets (3855)", "Main sets", main)) }
        if !packOnlyMainPacks {
            if !special.isEmpty { result.append(("Special packs (136)", "Special packs", special)) }
            if !other.isEmpty { result.append(("Other (180)", "Other", other)) }
        }
        return result
    }
}

enum MockCollectionExtrasData {
    private static func group(_ id: String, _ title: String, _ heroClass: String, _ names: [String]) -> CollectionPortraitGroup {
        .init(id: id, title: title, items: names.enumerated().map { CollectionPortraitItem(id: "\(id)-\($0.offset)", name: $0.element, heroClass: heroClass) })
    }
    static let portraitGroups: [CollectionPortraitGroup] = [
        group("dk", "Death Knight", "death-knight", ["The Lich King", "Arfus", "Deathbringer Saurfang", "Sindragosa", "Kel'Thuzad", "Patchwerk", "Razuvious", "Anub'arak", "Blood Queen Lana'thel", "Professor Putricide", "Frostmourne", "The Scourge", "Darion Mograine", "Alexandros Mograine", "Ner'zhul", "Maldraxxus", "Soulstealer", "Army of the Dead"]),
        group("dh", "Demon Hunter", "demon-hunter", ["Illidan", "Demonic Illidan", "Felfire Illidan", "Prince Illidan", "Illidan Stormrage", "Gul'dan", "Xavius", "Lor'themar", "Valeera the Hollow", "Kayn Sunfury", "Aranna Starseeker", "Nethrandamus", "Skull of Gul'dan", "Twin Slice", "Chaos Nova", "Metamorphosis", "Felosophy", "Aldrachi Warblades", "Raging Felscreamer", "Blade Dance", "Chaos Strike", "Spectral Sight", "Coordinated Strike", "Flamereaper", "Demon Claws", "Warglaives", "Fel Barrage", "Demonic Studies", "Outcast", "Soul Cleave", "Immolation Aura", "Wrathscale", "Ace Hunter Kreen"]),
        group("druid", "Druid", "druid", ["Malfurion", "Lunara", "Malfurion the Pestilent", "Guff Runetotem", "Elise Starseeker", "Cenarius", "Hamuul Runetotem", "Broll Bearmantle", "Druid of the Claw", "Malfurion Stormrage", "Nature's Guidance", "Forest Lord", "Ysera", "Yogg-Saron", "Fandral Staghelm", "Kun the Forgotten King", "Ancient of Wonder", "Power of the Wild", "Mark of the Loa", "Jade Idol"])
    ]
    static let packs: [CollectionPackItem] = [
        .init(id: "p01", name: "Showdown in the Badlands", count: 20, group: "Main", symbol: "sun.horizon.fill", tint: 0.05),
        .init(id: "p02", name: "Titans", count: 83, group: "Main", symbol: "star.circle.fill", tint: 0.55),
        .init(id: "p03", name: "Caverns of Time", count: 40, group: "Main", symbol: "hourglass", tint: 0.78),
        .init(id: "p04", name: "Festival of Legends", count: 218, group: "Main", symbol: "music.note", tint: 0.60),
        .init(id: "p05", name: "March of the Lich King", count: 113, group: "Main", symbol: "snowflake", tint: 0.73),
        .init(id: "p06", name: "Murder at Castle Nathria", count: 227, group: "Main", symbol: "building.columns.fill", tint: 0.90),
        .init(id: "p07", name: "Voyage to the Sunken City", count: 236, group: "Main", symbol: "water.waves", tint: 0.52),
        .init(id: "p08", name: "Fractured in Alterac Valley", count: 135, group: "Main", symbol: "mountain.2.fill", tint: 0.82),
        .init(id: "p09", name: "United in Stormwind", count: 134, group: "Main", symbol: "flag.fill", tint: 0.05),
        .init(id: "p10", name: "Forged in the Barrens", count: 174, group: "Main", symbol: "flame.fill", tint: 0.0),
        .init(id: "p11", name: "Madness at the Darkmoon Faire", count: 172, group: "Main", symbol: "moon.stars.fill", tint: 0.05),
        .init(id: "p12", name: "Scholomance Academy", count: 166, group: "Main", symbol: "graduationcap.fill", tint: 0.12),
        .init(id: "p13", name: "Ashes of Outland", count: 89, group: "Main", symbol: "flame.fill", tint: 0.01),
        .init(id: "p14", name: "Descent of Dragons", count: 98, group: "Main", symbol: "bird.fill", tint: 0.50),
        .init(id: "p15", name: "Saviors of Uldum", count: 137, group: "Main", symbol: "sun.max.fill", tint: 0.10),
        .init(id: "p16", name: "Rise of Shadows", count: 81, group: "Main", symbol: "lock.fill", tint: 0.72),
        .init(id: "p17", name: "Rastakhan's Rumble", count: 144, group: "Main", symbol: "shield.fill", tint: 0.08),
        .init(id: "p18", name: "The Boomsday Project", count: 75, group: "Main", symbol: "gearshape.fill", tint: 0.56),
        .init(id: "p19", name: "The Witchwood", count: 112, group: "Main", symbol: "tree.fill", tint: 0.92),
        .init(id: "p20", name: "Kobolds & Catacombs", count: 135, group: "Main", symbol: "diamond.fill", tint: 0.01),
        .init(id: "p21", name: "Knights of the Frozen Throne", count: 128, group: "Main", symbol: "snowflake", tint: 0.55),
        .init(id: "p22", name: "Journey to Un'Goro", count: 161, group: "Main", symbol: "leaf.fill", tint: 0.90),
        .init(id: "p23", name: "Mean Streets of Gadgetzan", count: 103, group: "Main", symbol: "building.2.fill", tint: 0.10),
        .init(id: "p24", name: "Whispers of the Old Gods", count: 126, group: "Main", symbol: "eye.fill", tint: 0.70),
        .init(id: "p25", name: "The League of Explorers", count: 134, group: "Main", symbol: "map.fill", tint: 0.82),
        .init(id: "p26", name: "The Grand Tournament", count: 12, group: "Main", symbol: "trophy.fill", tint: 0.12),
        .init(id: "p27", name: "Blackrock Mountain", count: 5, group: "Main", symbol: "flame.circle.fill", tint: 0.03),
        .init(id: "p28", name: "Goblins vs Gnomes", count: 0, group: "Main", symbol: "gearshape.2.fill", tint: 0.56),
        .init(id: "p29", name: "Curse of Naxxramas", count: 157, group: "Main", symbol: "skull.fill", tint: 0.0),
        .init(id: "p30", name: "Classic", count: 440, group: "Main", symbol: "rectangle.stack.fill", tint: 0.0),
        .init(id: "s01", name: "Mercenaries Pack", count: 0, group: "Special", symbol: "sparkle", tint: 0.60),
        .init(id: "s02", name: "Golden Classic Pack", count: 2, group: "Special", symbol: "sparkle", tint: 0.12),
        .init(id: "s03", name: "Golden Gadgetzan Pack", count: 62, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s04", name: "Golden Un'Goro Pack", count: 7, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s05", name: "Golden Kobolds Pack", count: 5, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s06", name: "Golden Witchwood Pack", count: 10, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s07", name: "Golden Boomsday Pack", count: 5, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s08", name: "Golden Rastakhan Pack", count: 5, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s09", name: "Golden Rise of Shadows Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s10", name: "Golden Uldum Pack", count: 6, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s11", name: "Golden Descent Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s12", name: "Golden Outland Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s13", name: "Golden Scholomance Pack", count: 5, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s14", name: "Golden Darkmoon Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s15", name: "Golden Barrens Pack", count: 10, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s16", name: "Golden Stormwind Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s17", name: "Golden Alterac Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s18", name: "Golden Sunken Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s19", name: "Golden Nathria Pack", count: 0, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s20", name: "Golden Lich King Pack", count: 4, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "s21", name: "Golden Festival Pack", count: 3, group: "Special", symbol: "star.fill", tint: 0.12),
        .init(id: "o01", name: "Other packs", count: 180, group: "Other", symbol: "shippingbox.fill", tint: 0.08)
    ]
}
