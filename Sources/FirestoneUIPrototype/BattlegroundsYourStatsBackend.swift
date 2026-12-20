import Foundation
import SwiftUI

struct BGPersonalHeroStat: Identifiable, Hashable {
    let id: String
    let name: String
    let avgPlacement: Double
    let games: Int
    let netMmr: Int
    let distribution: [Double]
}

@MainActor
final class BattlegroundsYourStatsBackend: ObservableObject {
    @Published var regionFilter = "All regions"
    @Published var heroFilter = "Heroes"
    @Published var modeFilter = "Battlegrounds"
    @Published var timeFilter = "All time"
    @Published var isLoading = false

    let highestMmr = 6006
    let matches = 1867
    let timePlayed = "457h 49m"
    let trend: [Double] = [12, 20, 15, 29, 26, 35, 25, 43, 36, 47, 39, 52, 45, 36, 54, 63, 54, 71, 60, 78, 67, 63, 73, 69, 82, 76, 80, 70, 60, 79, 73, 90, 86, 100, 84, 63, 71, 50, 41, 58, 45, 52, 47, 66, 53, 58, 62, 51]

    let regionOptions = ["All regions", "Americas", "Europe", "Asia", "China"]
    let heroOptions = ["Heroes", "Owned heroes", "All heroes"]
    let modeOptions = ["Battlegrounds", "Duos"]
    let timeOptions = ["All time", "Past 30 days", "Past 90 days", "This season"]

    let heroes: [BGPersonalHeroStat] = [
        .init(id: "p1", name: "Forest Warden Omu", avgPlacement: 4.09, games: 45, netMmr: 35, distribution: [20, 16, 14, 12, 11, 10, 9, 8]),
        .init(id: "p2", name: "Al'Akir", avgPlacement: 4.50, games: 44, netMmr: 38, distribution: [16, 14, 13, 12, 12, 11, 11, 11]),
        .init(id: "p3", name: "Sir Finley Mrrgglton", avgPlacement: 4.33, games: 39, netMmr: 51, distribution: [18, 15, 13, 12, 11, 11, 10, 10]),
        .init(id: "p4", name: "C'Thun", avgPlacement: 4.72, games: 36, netMmr: 20, distribution: [14, 13, 13, 12, 12, 12, 12, 12]),
        .init(id: "p5", name: "Master Nguyen", avgPlacement: 4.03, games: 36, netMmr: 58, distribution: [22, 16, 14, 12, 11, 9, 8, 8]),
        .init(id: "p6", name: "The Lich King", avgPlacement: 4.69, games: 35, netMmr: 46, distribution: [14, 13, 13, 12, 12, 12, 12, 12]),
        .init(id: "p7", name: "George the Fallen", avgPlacement: 5.26, games: 35, netMmr: 14, distribution: [9, 10, 11, 12, 13, 14, 15, 16]),
        .init(id: "p8", name: "Dinotamer Brann", avgPlacement: 4.79, games: 34, netMmr: 25, distribution: [13, 13, 13, 12, 12, 12, 12, 13]),
        .init(id: "p9", name: "Fungalmancer Flurgl", avgPlacement: 4.88, games: 33, netMmr: 14, distribution: [12, 13, 13, 12, 12, 12, 13, 13]),
        .init(id: "p10", name: "Reno Jackson", avgPlacement: 4.85, games: 33, netMmr: 23, distribution: [13, 13, 13, 12, 12, 12, 12, 13])
    ]

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 100_000_000)
        isLoading = false
    }
}
