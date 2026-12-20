import Foundation
import SwiftUI

struct RankSnapshot: Identifiable, Hashable {
    let id: Int
    let label: String
    let value: Double
}

@MainActor
final class ConstructedRankingBackend: ObservableObject {
    @Published var format = "Standard"
    @Published var category = "Bronze-Diamond"
    @Published var grouping = "Group by day"
    @Published var timeRange = "All time"
    @Published var isLoading = false

    let formatOptions = ["Standard", "Wild", "Twist"]
    let categoryOptions = ["Bronze-Diamond", "Legend"]
    let groupingOptions = ["Group by day", "Per match"]
    let timeOptions = ["All time", "Past 30 days", "Past 7 days"]
    let xLabels = ["08/01", "08/08", "08/15", "08/22", "08/29", "09/05", "09/12", "09/19", "09/26", "10/03", "10/10", "10/17", "10/24", "10/31"]

    let leaguePoints: [RankSnapshot]
    let legendPoints: [RankSnapshot]

    init() {
        if CommandLine.arguments.contains("--ranking-legend") { category = "Legend" }
        if CommandLine.arguments.contains("--ranking-30days") { timeRange = "Past 30 days" }
        leaguePoints = Self.makeLeaguePoints()
        legendPoints = Self.makeLegendPoints()
    }

    var axisLabels: [String] {
        category == "Legend"
            ? ["Top 10000", "Top 7500", "Top 5000", "Top 3500", "Top 2000", "Top 1000", "Top 750", "Top 500", "Top 250", "Rank #1"]
            : ["Bronze 10", "Bronze 5", "Silver 10", "Silver 5", "Gold 10", "Gold 5", "Platinum 10", "Platinum 5", "Diamond 10", "Diamond 5"]
    }

    var displayedPoints: [RankSnapshot] {
        let source = category == "Legend" ? legendPoints : leaguePoints
        let base: [RankSnapshot]
        switch timeRange {
        case "Past 7 days": base = Array(source.suffix(7))
        case "Past 30 days": base = Array(source.suffix(30))
        default: base = source
        }
        if grouping == "Per match" {
            var expanded: [RankSnapshot] = []
            for i in base.indices {
                expanded.append(RankSnapshot(id: i * 2, label: base[i].label, value: base[i].value))
                if i + 1 < base.count {
                    let mid = (base[i].value + base[i + 1].value) / 2
                    let wobble: Double = i % 2 == 0 ? 0.25 : -0.25
                    expanded.append(RankSnapshot(id: i * 2 + 1, label: "", value: min(9, max(0, mid + wobble))))
                }
            }
            return expanded
        }
        return base
    }

    var summaryText: String {
        let points = displayedPoints
        guard let first = points.first, let last = points.last else { return "" }
        return "\(first.label) → \(last.label) · Start \(axisLabels[Int(first.value.rounded())]) · Current \(axisLabels[Int(last.value.rounded())])"
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 130_000_000)
        isLoading = false
    }

    private static func dayLabel(_ offset: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let base = calendar.date(from: DateComponents(year: 2023, month: 8, day: 1))!
        let date = calendar.date(byAdding: .day, value: offset, to: base)!
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "MM/dd"
        return f.string(from: date)
    }

    private static func interpolate(_ anchors: [(Int, Double)]) -> [RankSnapshot] {
        (0..<92).map { day in
            var value = anchors.last?.1 ?? 0
            for i in 0..<(anchors.count - 1) {
                let (d0, v0) = anchors[i]
                let (d1, v1) = anchors[i + 1]
                if day >= d0 && day <= d1 {
                    let t = d1 == d0 ? 0 : Double(day - d0) / Double(d1 - d0)
                    value = v0 + (v1 - v0) * t
                    break
                }
            }
            return RankSnapshot(id: day, label: dayLabel(day), value: value)
        }
    }

    private static func makeLeaguePoints() -> [RankSnapshot] {
        interpolate([
            (0, 0), (13, 0), (16, 1), (22, 3), (25, 7), (31, 9), (36, 9), (39, 0), (44, 0),
            (47, 1), (50, 4), (55, 4), (60, 3), (70, 4), (75, 0), (82, 0), (86, 1), (91, 8), (100, 8)
        ])
    }

    private static func makeLegendPoints() -> [RankSnapshot] {
        interpolate([
            (0, 1), (10, 1), (16, 3), (22, 3), (28, 6), (35, 6), (40, 2), (48, 2), (55, 5),
            (66, 5), (71, 2), (78, 2), (84, 3), (91, 6)
        ])
    }
}
