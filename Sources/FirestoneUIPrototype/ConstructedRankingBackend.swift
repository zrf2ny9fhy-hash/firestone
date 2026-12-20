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
    @Published private var games = [LocalGame]()
    @Published private var sample: LobbySample?

    init() {
        LocalHistory.shared.$games.assign(to:&$games)
        LocalHistory.shared.$selection.assign(to:&$sample)
        if CommandLine.arguments.contains("--ranking-legend") { category = "Legend" }
        if CommandLine.arguments.contains("--ranking-30days") { timeRange = "Past 30 days" }
    }

    var axisLabels: [String] {
        category == "Legend"
            ? ["Top 10000", "Top 7500", "Top 5000", "Top 3500", "Top 2000", "Top 1000", "Top 750", "Top 500", "Top 250", "Rank #1"]
            : ["Bronze 10", "Bronze 5", "Silver 10", "Silver 5", "Gold 10", "Gold 5", "Platinum 10", "Platinum 5", "Diamond 10", "Diamond 5", "Diamond 1 ★★★"]
    }

    func value(_ rank:String) -> Double? {
        if category == "Legend" {
            guard rank.hasPrefix("Legend #"), let n = Int(rank.dropFirst(8)) else { return nil }
            let levels = [10000,7500,5000,3500,2000,1000,750,500,250,1]
            guard let i = levels.firstIndex(where:{ n >= $0 }) else { return nil }
            if i == 0 { return 0 }
            return Double(i)-Double(n-levels[i])/Double(levels[i-1]-levels[i])
        }
        let parts = rank.split(separator:" ")
        guard parts.count == 2, let index = ["Bronze","Silver","Gold","Platinum","Diamond"].firstIndex(of:String(parts[0])),
              let n = Int(parts[1]), (1...10).contains(n) else { return nil }
        return index == 4 && n <= 5 ? 9+Double(5-n)/4.75 : Double(index*10+10-n)/5
    }

    private var series: [(Date,String,Double)] {
        var rows = [(Date,String,Double)]()
        for game in games.reversed() where game.type == "GT_RANKED" && game.matches(format:format,time:timeRange,rank:"All ranks") {
            if let v = value(game.rank) {
                let step = v >= 9 ? 1.0/4.75 : 0.2
                let offset = category == "Legend" ? 0 : Double(game.currentStars ?? 0)*step/4
                rows.append((game.ended,game.currentLabel,v+offset))
            }
        }
        if grouping == "Per match" { return rows }
        var daily = [(Date,String,Double)]()
        for row in rows {
            if let prior = daily.last, Calendar.current.isDate(prior.0,inSameDayAs:row.0) { daily.removeLast() }
            daily.append(row)
        }
        return daily
    }
    var displayedPoints:[RankSnapshot] {
        let formatter = DateFormatter()
        formatter.dateFormat = grouping == "Per match" ? "MM/dd HH:mm" : "MM/dd"
        return series.enumerated().map { RankSnapshot(id:$0.offset,label:formatter.string(from:$0.element.0),value:$0.element.2) }
    }
    var summaryText:String {
        var items = [String]()
        if let sample, sample.reading.format == format { items.append("最近识别  " + sample.reading.localized) }
        let rows = series
        if let first = rows.first, let last = rows.last {
            items.append(first.1 + " → " + last.1)
        } else { items.append("暂无可用的赛果段位") }
        return items.joined(separator:"    ·    ")
    }
    func loadIfNeeded() async {}
}
