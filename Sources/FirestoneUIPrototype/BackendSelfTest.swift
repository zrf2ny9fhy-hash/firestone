import Foundation

@MainActor
enum BackendSelfTest {
    static func run() async -> Bool {
        var failures: [String] = []
        let backend = ConstructedBackend()
        await backend.reload()
        if backend.decks.count != 16 { failures.append("expected 16 decks, got \(backend.decks.count)") }
        if backend.isLoading { failures.append("still loading after reload") }
        if backend.loadError != nil { failures.append("unexpected load error") }

        backend.query = "Rainbow"
        if backend.filteredDecks.count != 2 { failures.append("Rainbow search expected 2, got \(backend.filteredDecks.count)") }
        if !backend.filteredDecks.allSatisfy({ $0.deckName.contains("Rainbow") }) { failures.append("search leak") }

        backend.clearFilters()
        backend.timeFilter = "最近 30 天"
        backend.formatFilter = "标准"
        if backend.filteredDecks.isEmpty { failures.append("time+format filter unexpectedly empty") }
        if !backend.filteredDecks.allSatisfy({ $0.daysAgo <= 30 && $0.format == "标准" }) {
            failures.append("time+format filter returned a non-matching deck")
        }

        backend.clearFilters()
        backend.query = "__no_such_deck__"
        if !backend.filteredDecks.isEmpty { failures.append("empty query expected zero results") }
        backend.clearFilters()
        if backend.filteredDecks.count != 16 { failures.append("clearFilters did not restore 16") }

        let meta = ConstructedMetaBackend()
        await meta.loadIfNeeded()
        if meta.rows.count != 6 { failures.append("expected 6 meta decks, got \(meta.rows.count)") }
        meta.heroClass = "战士"
        if meta.filteredRows.count != 4 { failures.append("Warrior meta filter expected 4, got \(meta.filteredRows.count)") }
        meta.heroClass = "全部职业"
        meta.archetype = "彩虹法师"
        if meta.filteredRows.count != 1 { failures.append("Rainbow Mage archetype filter expected 1, got \(meta.filteredRows.count)") }
        meta.archetype = "全部流派"
        meta.minGames = "至少 3000 场"
        if meta.filteredRows.count != 2 { failures.append("3000 games filter expected 2, got \(meta.filteredRows.count)") }
        meta.minGames = "至少 200 场"
        meta.conservativeWinrate = true
        if let first = meta.filteredRows.first, let last = meta.filteredRows.last, first.winrate > last.winrate {
            failures.append("conservative winrate toggle did not sort ascending")
        }

        let stats = ConstructedStatsBackend()
        if stats.classes.count != 11 { failures.append("expected 11 matchup classes") }
        for row in stats.classes.indices {
            if !(0..<stats.classes.count).contains(where: { (stats.record(row: row, column: $0)?.games ?? 0) > 0 }) {
                failures.append("matchup row \(row) is empty")
            }
        }
        let firstRecord = stats.record(row: 0, column: 0)
        stats.showAsPercent = true
        if !stats.cellLabel(firstRecord).hasSuffix("%") { failures.append("Show as % did not switch matchup label") }
        stats.showAsPercent = false
        if !stats.cellLabel(firstRecord).contains(" - ") { failures.append("matchup record label format changed") }
        if stats.grandTotal.games == 0 { failures.append("grand total has no games") }

        let ranking = ConstructedRankingBackend()
        if ranking.leaguePoints.count != 92 { failures.append("expected 92 league ranking points") }
        if ranking.axisLabels.count != 10 { failures.append("expected 10 ranking axis labels") }
        ranking.timeRange = "最近 30 天"
        if ranking.displayedPoints.count != 30 { failures.append("30-day ranking filter expected 30") }
        ranking.timeRange = "全部时间"
        ranking.category = "传说"
        if ranking.displayedPoints.count != 92 { failures.append("legend points should cover 92 days") }
        ranking.category = "铜–钻石"
        ranking.grouping = "每场"
        if ranking.displayedPoints.count != 183 { failures.append("per-match grouping expected 183 points") }
        ranking.grouping = "按天"

        if !failures.isEmpty {
            for failure in failures { print("FAIL: \(failure)") }
            return false
        }
        print("reload=16 decks; search(Rainbow)=2; time+format filter applied; empty query=0; clearFilters restored 16")
        print("meta reload=6; Warrior=4; Rainbow Mage=1; 3000 games=2; conservative winrate sort ascending")
        print("stats classes=11; every row populated; percentage toggle ok; grand total populated")
        print("ranking points=92; 30-day filter=30; legend category points=92")
        return true
    }
}
