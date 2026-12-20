import Foundation
import SwiftUI

struct LiveStreamRow: Identifiable, Hashable {
    let id: String
    let streamer: String
    let flag: String
    let rating: String
    let viewers: Int
    let leftClass: String
    let rightClass: String?
    let title: String
}

@MainActor
final class StreamsBackend: ObservableObject {
    @Published var isLoading = false
    let streams: [LiveStreamRow] = MockStreamsData.streams

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 80_000_000)
        isLoading = false
    }
}

enum MockStreamsData {
    static let streams: [LiveStreamRow] = [
        .init(id: "s1", streamer: "RduLIVE", flag: "🇺🇸", rating: "12764", viewers: 3208, leftClass: "Mage", rightClass: nil, title: "W or KEKW? | 🔥!Firestone !Nord"),
        .init(id: "s2", streamer: "bunnyhoppor", flag: "🇺🇸", rating: "49", viewers: 499, leftClass: "Rogue", rightClass: "Shaman", title: "!NERFS Today!"),
        .init(id: "s3", streamer: "Virtuozz777", flag: "🇷🇺", rating: "92", viewers: 265, leftClass: "Rogue", rightClass: "Shaman", title: "Болею , арены ey"),
        .init(id: "s4", streamer: "quakerlegend", flag: "🇷🇺", rating: "2960", viewers: 47, leftClass: "Rogue", rightClass: "Paladin", title: "Прямое включение из Ленинграда,..."),
        .init(id: "s5", streamer: "LateKnightsGam...", flag: "🇩🇪", rating: "5", viewers: 3, leftClass: "Rogue", rightClass: "Mage", title: "Hearthstone Quicki am Dienstag")
    ]
}
