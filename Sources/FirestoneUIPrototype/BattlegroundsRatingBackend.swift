import Foundation
import SwiftUI

@MainActor
final class BattlegroundsRatingBackend: ObservableObject {
    @Published var grouping = "Show each match"
    @Published var timeRange = "Past 30 days"
    @Published var isLoading = false

    let groupingOptions = ["Show each match", "Show daily"]
    let timeOptions = ["Past 7 days", "Past 30 days", "All time"]
    let allPoints: [Int]
    let maxRating = 5000

    init() {
        allPoints = Self.makePoints()
    }

    var displayedPoints: [Int] {
        switch timeRange {
        case "Past 7 days": return Array(allPoints.suffix(28))
        case "Past 30 days": return allPoints
        default: return allPoints
        }
    }

    var peakLabel: String { "Peak \((allPoints.max() ?? 0).formatted())" }
    var currentLabel: String { "Current \((allPoints.last ?? 0).formatted())" }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 100_000_000)
        isLoading = false
    }

    private static func makePoints() -> [Int] {
        let anchors: [(Int, Int)] = [
            (0, 4500), (2, 4500), (4, 4580), (5, 4500), (7, 4560), (9, 4500), (11, 4600), (13, 4700), (14, 4750),
            (15, 250), (16, 500), (20, 900), (24, 900), (27, 1200), (29, 1900), (32, 1900), (36, 2100), (40, 2050),
            (43, 2150), (46, 2000), (50, 2100), (53, 2050), (57, 2000), (60, 2100), (64, 2300), (65, 2000),
            (70, 2000), (74, 2000), (75, 300), (78, 2250), (80, 2550), (82, 2650), (84, 2600), (86, 2500),
            (89, 2580), (91, 2650)
        ]
        return (0..<92).map { i in
            for k in 0..<(anchors.count - 1) {
                let a = anchors[k], b = anchors[k + 1]
                if i >= a.0 && i <= b.0 {
                    let t = Double(i - a.0) / Double(b.0 - a.0)
                    return Int(Double(a.1) + Double(b.1 - a.1) * t)
                }
            }
            return anchors.last!.1
        }
    }
}
