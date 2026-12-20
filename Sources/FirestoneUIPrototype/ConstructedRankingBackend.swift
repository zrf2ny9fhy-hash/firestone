import Foundation
import SwiftUI

struct RankSnapshot: Identifiable, Hashable {
    let id: Int
    let label: String
    let value: Double
}

@MainActor
final class ConstructedRankingBackend: ObservableObject {
    @Published var format = "标准"
    @Published var category = "铜–钻石"
    @Published var grouping = "按天"
    @Published var timeRange = "全部时间"
    @Published var isLoading = false

    let formatOptions = ["标准", "狂野", "幻变"]
    let categoryOptions = ["铜–钻石", "传说"]
    let groupingOptions = ["按天", "每场"]
    let timeOptions = ["全部时间", "最近 30 天", "最近 7 天"]
    let xLabels = ["08/01", "08/08", "08/15", "08/22", "08/29", "09/05", "09/12", "09/19", "09/26", "10/03", "10/10", "10/17", "10/24", "10/31"]

    let leaguePoints: [RankSnapshot]
    let legendPoints: [RankSnapshot]

    init() {
        if CommandLine.arguments.contains("--ranking-legend") { category = "传说" }
        if CommandLine.arguments.contains("--ranking-30days") { timeRange = "最近 30 天" }
        leaguePoints = Self.makeLeaguePoints()
        legendPoints = Self.makeLegendPoints()
    }

    var axisLabels: [String] {
        category == "传说"
            ? ["前 10000", "前 7500", "前 5000", "前 3500", "前 2000", "前 1000", "前 750", "前 500", "前 250", "第 1 名"]
            : ["青铜10", "青铜5", "白银10", "白银5", "黄金10", "黄金5", "铂金10", "铂金5", "钻石10", "钻石5"]
    }

    var displayedPoints: [RankSnapshot] {
        let source = category == "传说" ? legendPoints : leaguePoints
        let base: [RankSnapshot]
        switch timeRange {
        case "最近 7 天": base = Array(source.suffix(7))
        case "最近 30 天": base = Array(source.suffix(30))
        default: base = source
        }
        if grouping == "每场" {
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
        return "\(first.label) → \(last.label) · 起始 \(axisLabels[Int(first.value.rounded())]) · 当前 \(axisLabels[Int(last.value.rounded())])"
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
