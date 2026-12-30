import Foundation
import SwiftUI
import Combine

struct ArenaRunMatch: Identifiable, Hashable {
    let id: String
    var opponent: String = ""
    let opponentClass: String
    let scoreBefore: String
    var outcome:ReplayOutcome? = nil
}

extension DraftRun {
    // One entry per recorded game, including repeat opponents. A manual
    // score correction never implies an additional opponent or a replay.
    var replayMatches:[ArenaRunMatch] {
        var w = 0, l = 0
        return games.map { g in
            if let score = confirmedScore, !score.precedesCheckpoint(g.key) {
                w = max(w,score.wins)
                l = max(l,score.losses)
            }
            let before = "\(w) - \(l)"
            if g.won == true { w += 1 } else if g.won == false { l += 1 }
            return ArenaRunMatch(id:g.key,opponentClass:g.opponentClass,scoreBefore:before,outcome:.result(g.won))
        }
    }
}

struct ArenaRunRow: Identifiable, Hashable {
    let id: String
    let dateGroup: String
    let heroClass: String
    let region: String
    let wins: Int
    let losses: Int
    let daysAgo: Int
    let matches: [ArenaRunMatch]
    let rewards: [String]
    var mode: String = "Arena"
    var patch: String? = nil
    var season: String = ""

    var scoreLabel: String { "\(wins) - \(losses)" }
    var isActive: Bool { wins < 3 && losses < 3 }
}

@MainActor
final class ArenaRunsBackend: ObservableObject {
    @Published var region = "All regions"
    @Published var arenaType = "Underground Arena"
    @Published var patchFilter = "All time"
    @Published var timeFilter = "All time"
    @Published var classFilter = "All classes"
    @Published var useClassIcons = true
    @Published var expandedIDs: Set<String> = []
    @Published var isLoading = false

    let regionOptions = ["All regions", "Americas", "Europe", "Asia", "China"]
    let timeOptions = ["All time", "Past 7 days", "Past 30 days"]
    let arenaOptions = ["All Arena", "Underground Arena", "Arena"]
    var patchOptions:[String] { ArenaCommunity.localPeriods }
    let classOptions = ["All classes","Death Knight","Demon Hunter","Druid","Hunter","Mage","Paladin","Priest","Rogue","Shaman","Warlock","Warrior"]
    @Published private(set) var runs = [ArenaRunRow]()
    private var subscription:AnyCancellable?
    init(fixtures:Bool = false) {
        if fixtures { runs = MockArenaRunData.runs; return }
        subscription = ArenaStore.shared.$book.sink { [weak self] book in
            self?.runs = book.runs.map { run in
                let age = Calendar.current.dateComponents([.day],from:run.created,to:Date()).day ?? 0
                return ArenaRunRow(id:run.id,dateGroup:run.created.formatted(date:.abbreviated,time:.omitted),
                    heroClass:run.replayHeroClass,region:"Local",wins:run.wins,losses:run.losses,daysAgo:age,matches:run.replayMatches,rewards:[],mode:run.mode,patch:run.patch,season:run.season)
            }
        }
    }

    var filteredRuns: [ArenaRunRow] {
        runs.filter { run in
            (region == "All regions" || run.region == region)
                && (arenaType == "All Arena" || (arenaType == "Underground Arena" ? run.mode == "Underground" : run.mode == arenaType))
                && (classFilter == "All classes" || run.heroClass == classFilter)
                && (timeFilter == "All time" || (timeFilter == "Past 7 days" ? run.daysAgo <= 7 : run.daysAgo <= 30))
                && (patchFilter == "All time"
                    || (patchFilter == "Current season" ? !run.season.isEmpty && run.season == ArenaStore.shared.book.season
                        : (patchFilter == "Past 7 days" ? run.daysAgo <= 7
                           : (patchFilter == "Past 3 days" ? run.daysAgo <= 3 : run.patch == patchFilter))))
        }
    }

    var dateGroups: [(date: String, runs: [ArenaRunRow])] {
        var result: [(String, [ArenaRunRow])] = []
        for run in filteredRuns {
            if let index = result.firstIndex(where: { $0.0 == run.dateGroup }) {
                result[index].1.append(run)
            } else {
                result.append((run.dateGroup, [run]))
            }
        }
        return result.map { (date: $0.0, runs: $0.1) }
    }

    func toggleExpanded(_ id: String) {
        if expandedIDs.contains(id) { expandedIDs.remove(id) } else { expandedIDs.insert(id) }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 90_000_000)
        isLoading = false
    }
}

enum MockArenaRunData {
    static let runs: [ArenaRunRow] = [
        .init(id: "a01", dateGroup: "Sep 21, 2023", heroClass: "Rogue", region: "Americas", wins: 0, losses: 1, daysAgo: 0, matches: [.init(id: "a01m1", opponent: "Chovolian", opponentClass: "Demon Hunter", scoreBefore: "0 - 0")], rewards: []),
        .init(id: "a02", dateGroup: "Sep 20, 2023", heroClass: "Shaman", region: "Europe", wins: 3, losses: 2, daysAgo: 1, matches: [.init(id: "a02m1", opponent: "RenoLover", opponentClass: "Mage", scoreBefore: "0 - 0"), .init(id: "a02m2", opponent: "YoggFan", opponentClass: "Rogue", scoreBefore: "1 - 0")], rewards: ["1 pack", "40 gold"]),
        .init(id: "a03", dateGroup: "Sep 15, 2023", heroClass: "Mage", region: "Americas", wins: 7, losses: 3, daysAgo: 6, matches: [], rewards: ["250 gold", "1 pack"]),
        .init(id: "a04", dateGroup: "Aug 04, 2023", heroClass: "Demon Hunter", region: "Europe", wins: 0, losses: 1, daysAgo: 48, matches: [], rewards: []),
        .init(id: "a05", dateGroup: "Aug 01, 2023", heroClass: "Druid", region: "Asia", wins: 5, losses: 3, daysAgo: 51, matches: [], rewards: ["150 gold", "2 packs"])
    ]
}
