import Foundation
import SwiftUI

struct DuelsBucketCardRow: Identifiable, Hashable {
    let id: String
    let cost: Int
    let name: String
    let percent: String
    let star: Bool
}

struct DuelsBucket: Identifiable, Hashable {
    let id: String
    let title: String
    let heroClass: String
    let cards: [DuelsBucketCardRow]
}

@MainActor
final class DuelsBucketsBackend: ObservableObject {
    @Published var query = ""
    @Published var selectedClass = "Mage"
    @Published var isLoading = false

    let classIcons = ["Mage", "Hunter", "Paladin", "Warrior", "Warlock", "Druid", "Priest", "Rogue", "Shaman", "Demon Hunter", "Death Knight"]
    let buckets: [DuelsBucket] = MockDuelsBucketData.buckets

    var filteredBuckets: [DuelsBucket] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return buckets.filter { bucket in
            (selectedClass == "Mage" || bucket.heroClass == selectedClass)
                && (needle.isEmpty || bucket.cards.contains { $0.name.localizedCaseInsensitiveContains(needle) } || bucket.title.localizedCaseInsensitiveContains(needle))
        }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
    }
}

enum MockDuelsBucketData {
    private static func card(_ id: String, _ cost: Int, _ name: String, _ percent: String, star: Bool = false) -> DuelsBucketCardRow {
        .init(id: id, cost: cost, name: name, percent: percent, star: star)
    }
    static let buckets: [DuelsBucket] = [
        .init(id: "b1", title: "Festival of Legends", heroClass: "Mage", cards: [
            card("b1c1",1,"Costumed Singer","4.8%"), card("b1c2",5,"Star Power","2.8%"), card("b1c3",1,"Synthesize","2.9%"), card("b1c4",2,"Audio Splitter","2.8%"),
            card("b1c5",2,"Cosmic Keyboard","2.2%"), card("b1c6",2,"Infinitize the Maxitu","5.3%",star:true), card("b1c7",2,"Rewind","3.9%"), card("b1c8",3,"Fiddlefire Imp","3.8%")]),
        .init(id: "b2", title: "Core Rager", heroClass: "Mage", cards: [
            card("b2c1",1,"Arcane Artificer","3.6%"), card("b2c2",1,"Babbling Book","2.3%"), card("b2c3",1,"Flame Geyser","1.2%"), card("b2c4",1,"Shooting Star","1.3%"),
            card("b2c5",1,"Snap Freeze","1.1%"), card("b2c6",2,"Arcanologist","1.1%"), card("b2c7",3,"Arcane Intellect","1.1%"), card("b2c8",3,"Cone of Cold","0.0%")]),
        .init(id: "b3", title: "Murderous Bucket", heroClass: "Mage", cards: [
            card("b3c1",1,"Suspicious Alchemist","3.5%"), card("b3c2",2,"Frozen Touch","4.1%"), card("b3c3",3,"Nightcloak Sanctum","3.3%"), card("b3c4",3,"Objection!","3.8%"),
            card("b3c5",3,"Solid Alibi","0.0%"), card("b3c6",3,"Vengeful Visage","6.9%"), card("b3c7",4,"Chatty Bartender","3.9%"), card("b3c8",4,"Cold Case","6.2%")]),
        .init(id: "b4", title: "Forged in the Barrens", heroClass: "Mage", cards: [
            card("b4c1",0,"Flurry (Rank 1)","3.1%"), card("b4c2",1,"Wildfire","4.1%"), card("b4c3",2,"Runed Orb","8.9%"), card("b4c4",3,"Arcane Luminary","3.6%"),
            card("b4c5",3,"Frostweave Dungeoneer","2.3%"), card("b4c6",3,"Oasis Ally","3.8%"), card("b4c7",3,"Rimetongue","2.5%"), card("b4c8",3,"Shattering Blast","2.6%")]),
        .init(id: "b5", title: "United in Stormwind", heroClass: "Mage", cards: [
            card("b5c1",0,"Hot Streak","1.7%"), card("b5c2",1,"First Flame","2.5%"), card("b5c3",2,"Celestial Ink Set","1.3%"), card("b5c4",2,"Ignite","1.7%"),
            card("b5c5",2,"Prestor's Pyromancer","2.0%"), card("b5c6",4,"Deepwater Evoker","1.1%"), card("b5c7",4,"Fire Sale","2.0%"), card("b5c8",5,"Arcane Overflow","1.0%")]),
        .init(id: "b6", title: "Titans", heroClass: "Mage", cards: [
            card("b6c1",1,"Discovery of Magic","3.2%"), card("b6c2",2,"Aqua Archivist","2.7%"), card("b6c3",2,"Chill-o-matic","2.5%"), card("b6c4",2,"Void Scripture","2.9%"),
            card("b6c5",3,"Meddlesome Servant","1.7%"), card("b6c6",3,"Molten Rune","4.0%"), card("b6c7",4,"Inquisitive Creation","2.7%"), card("b6c8",4,"Unchained Gladiator","1.8%")]),
        .init(id: "b7", title: "March of the Lich King", heroClass: "Mage", cards: [
            card("b7c1",1,"Arcane Bolt","3.3%"), card("b7c2",1,"Arcane Wyrm","3.9%"), card("b7c3",2,"Magister's Apprentice","3.3%"), card("b7c4",2,"Prismatic Elemental","6.6%"),
            card("b7c5",2,"Vast Wisdom","2.8%"), card("b7c6",3,"Arcspitter","2.3%"), card("b7c7",3,"Energy Shaper","3.4%"), card("b7c8",3,"Spectral Trainee","2.2%")]),
        .init(id: "b8", title: "Scholomance Academy", heroClass: "Mage", cards: [
            card("b8c1",1,"Brain Freeze","4.4%"), card("b8c2",1,"Devolving Missiles","10.5%"), card("b8c3",1,"Lab Partner","3.0%"), card("b8c4",1,"Primordial Studies","11.9%"),
            card("b8c5",1,"Wand Thief","6.7%"), card("b8c6",2,"Cram Session","4.1%"), card("b8c7",2,"Trick Totem","7.9%"), card("b8c8",3,"Combustion","2.9%")])
    ]
}
