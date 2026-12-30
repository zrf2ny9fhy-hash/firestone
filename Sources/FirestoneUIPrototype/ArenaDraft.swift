import AppKit
import Foundation
import SwiftUI

extension LiveMatch {
    var isArena: Bool { ["GT_ARENA","GT_UNDERGROUND_ARENA","GT_DRAFT"].contains(type) }
    // The controller number is not tied to a screen side. Never borrow the
    // local draft class to fill in an opponent whose hero has not loaded.
    func arenaTrackerClass(for player:Int, run:DraftRun?) -> String? {
        guard isArena, let me, player == me || player == 3-me else { return nil }
        if let raw = classes[player], let name = ArenaVision.className(raw) { return name }
        if let hero = entities.values.first(where:{ $0.owner == player && $0.zone == "PLAY" && $0.type == "HERO" }),
           let name = DraftRun.classForHero(hero.card) { return name }
        guard player == me, let run, !run.finished else { return nil }
        return ArenaVision.className(run.heroClass)
    }

    var arenaFinished: Bool { isArena && phase == .ended && me != nil && (outcome != nil || tied) }
}

struct ArenaMetrics: Codable, Equatable {
    var impact, drawnImpact, deckImpact, pickRate, pr6, deckWinRate: Double?
    // Keep P(6+ wins | picked) distinct from P(picked | 6+ wins).
    var highWinPickRate:Double?
    var offeredCount, sixCount:Int?
    var sourceInfo,evidence:String?
    var games, wins: Int?
    var drawn, drawnThenWin, decksWithCard, decksWithCardThenWin: Int?
    var drawnWinRate: Double?
    var heroGrade:String?
    var keptPct, mulliganWR:Double?

    static func percent(_ value: Double?) -> Double? {
        value.flatMap { (0...100).contains($0) ? $0 : nil }
    }

    static func rate(_ wins:Int?, _ games:Int?) -> Double? {
        guard let games, let wins, games > 0, (0...games).contains(wins) else { return nil }
        return 100 * Double(wins) / Double(games)
    }

    var winRate: Double? {
        Self.rate(decksWithCardThenWin,decksWithCard) ?? Self.rate(wins,games) ?? Self.percent(deckWinRate)
    }
    var drawRate: Double? {
        Self.rate(drawnThenWin,drawn) ?? Self.percent(drawnWinRate)
    }
    // Single-column offers can have their own package-level impact.
    var displayedImpact:Double? { deckImpact ?? impact }

}

struct ArenaHeroRates: Codable {
    var pickRate, pr6:Double?
    var metrics:ArenaMetrics {
        ArenaMetrics(pickRate:ArenaMetrics.percent(pickRate),pr6:ArenaMetrics.percent(pr6))
    }
}

protocol ArenaStatsProviding {
    func heroMetrics(_ heroClass:String) -> ArenaMetrics
    func metrics(_ id:String, run:DraftRun) -> ArenaMetrics
    func score(_ run:DraftRun) -> Double?
}

// Percent units for rates, percentage points for differences. Canonical IDs
// allow golden, reprinted and signature variants to share a single sample.
struct ArenaStatsFile: Codable, ArenaStatsProviding {
    enum CodingKeys:String,CodingKey { case season,aliases,heroes,cards,classes,scopes }
    var local = ArenaLocalStats()
    var independent:StatSlice?
    var feedLabel:String?
    var independentHeroes = [String:ArenaMetrics]()
    var season: String?
    var aliases: [String:String]?
    var heroes: [String:ArenaHeroRates]?
    var cards: [String:ArenaMetrics]?
    var classes: [String:Double]?
    var scopes: [String:[String:ArenaMetrics]]?
    func heroMetrics(_ heroClass:String) -> ArenaMetrics {
        if independent != nil || feedLabel != nil { return independentHeroes[StatFrame.slug(heroClass)] ?? ArenaMetrics(sourceInfo:feedLabel) }
        var m = heroes?[heroClass]?.metrics ?? ArenaMetrics()
        m.fillRates(from:local.heroes[heroClass])
        return m
    }
    private func baseline(_ run:DraftRun) -> Double? {
        ArenaMetrics.percent(classes?[run.mode+"/"+run.heroClass] ?? classes?[run.heroClass])
    }
    func metrics(_ id:String,run:DraftRun) -> ArenaMetrics {
        if let independent { return independent.arena(id) }
        let key = aliases?[id] ?? id
        let scope = run.mode+"/"+run.heroClass
        var metric = scopes?[scope]?[key] ?? cards?[key] ?? ArenaMetrics(sourceInfo:feedLabel)
        metric.pickRate = ArenaMetrics.percent(metric.pickRate)
        metric.pr6 = ArenaMetrics.percent(metric.pr6)
        metric.highWinPickRate = ArenaMetrics.percent(metric.highWinPickRate)
        metric.keptPct = ArenaMetrics.percent(metric.keptPct)
        metric.mulliganWR = ArenaMetrics.percent(metric.mulliganWR)
        // Use the same class baseline for both differences, in percentage points.
        if let base = baseline(run) {
            if let rate = metric.winRate { metric.deckImpact = rate-base }
            if let rate = metric.drawRate { metric.drawnImpact = rate-base }
        }
        let byClass = local.cards[run.heroClass]?[key]
        metric.fillRates(from:byClass)
        let sample = local.cards[scope]?[key]
        if metric.winRate == nil && metric.deckImpact == nil {
            metric.deckWinRate = sample?.winRate
            metric.deckImpact = sample?.deckImpact
        }
        if metric.drawRate == nil && metric.drawnImpact == nil {
            metric.drawnWinRate = sample?.drawRate
            metric.drawnImpact = sample?.drawnImpact
        }
        return metric
    }
    func score(_ run:DraftRun) -> Double? {
        guard !run.cards.isEmpty, !run.awaitingDeckConfirmation else { return nil }
        let base = baseline(run)
        var sum = 0.0
        for id in run.cards {
            let m = metrics(id,run:run)
            if let w = m.winRate { sum += w }
            else if let base, let delta = m.deckImpact, (0...100).contains(base+delta) { sum += base+delta }
            else { return nil }
        }
        return sum / Double(run.cards.count)
    }
}

struct ArenaOutcome: Codable, Equatable {
    var key:String
    var won:Bool?
    var opponent:String
    var deck:[String]?
    var draws:[String]?
    var wentFirst:Bool?
    var durationSeconds:Int?
    var seat:Int?
    var events:[MatchEvent]?

    var opponentClass:String {
        ArenaVision.className(opponent) ?? DraftRun.classForHero(opponent) ?? "Unknown"
    }
}

struct DraftRun: Identifiable, Codable, Equatable {
    var id:String
    var season:String
    var created = Date()
    var mode = "Arena"
    var patch: String? = nil
    var hero = ""
    var heroClass = "Unknown"
    var first:String?
    var heroOffer:[String]?
    var picks:[ArenaPick]?
    var cards = [String]()
    var score:Double?
    var games = [ArenaOutcome]()
    // A score seen before a game is evidence for the run total only.
    // Keep it out of game events, opponent breakdowns and training samples.
    struct ConfirmedScore:Codable,Equatable {
        let beforeGame:String
        let wins:Int
        let losses:Int
        func precedesCheckpoint(_ key:String) -> Bool {
            // Session directories sort by date and time. Within a session
            // the clock rolls over at midnight, just like LiveFeed ordering.
            guard let split = beforeGame.lastIndex(of:"-") else { return key < beforeGame }
            let session = beforeGame[..<split]
            guard key.hasPrefix(session + "-") else { return key < beforeGame }
            let start = session.suffix(8).replacingOccurrences(of:"_",with:":")
            let time = String(key.dropFirst(session.count+1))
            let boundary = String(beforeGame[beforeGame.index(after:split)...])
            return (time < start ? 1 : 0,time) < (boundary < start ? 1 : 0,boundary)
        }
    }
    var confirmedScore:ConfirmedScore?
    private func total(won:Bool) -> Int {
        var observed = 0, earlier = 0
        for game in games where game.won == won {
            observed += 1
            if confirmedScore?.precedesCheckpoint(game.key) == true { earlier += 1 }
        }
        guard let score = confirmedScore else { return observed }
        return observed + max(0,(won ? score.wins : score.losses) - earlier)
    }
    var wins:Int { total(won:true) }
    var losses:Int { total(won:false) }
    var hasScore:Bool { !games.isEmpty || confirmedScore != nil }
    var includesCorrection:Bool { wins + losses > games.filter { $0.won != nil }.count }
    var finished:Bool { mode == "Underground" ? wins >= 12 || losses >= 3 : wins >= 5 || losses >= 2 }
    // Keep the raw snapshot for recovery. Never trim an invalid list to 30.
    var awaitingDeckConfirmation:Bool { mode == "Arena" && cards.count > 30 }
    var counts:[String:Int] {
        awaitingDeckConfirmation ? [:] : Dictionary(grouping:cards,by:{$0}).mapValues(\.count)
    }
    var totals:TrackerStatTotals { .init(wins:wins,losses:losses) }
    var replayHeroClass:String {
        ArenaVision.className(heroClass) ?? Self.classForHero(hero) ?? "Unknown"
    }
    mutating func setHero(_ id:String) {
        guard id.hasPrefix("HERO_") else { return }
        hero = id
        if let name = Self.classForHero(id) { heroClass = name }
    }

    static func classForHero(_ id:String) -> String? {
        guard id.hasPrefix("HERO_") else { return nil }
        let names = ["Unknown","Warrior","Shaman","Rogue","Paladin","Hunter","Druid","Warlock","Mage","Priest","Demon Hunter","Death Knight"]
        guard let i = Int(id.dropFirst(5).prefix(2)), i > 0, names.indices.contains(i) else { return nil }
        return names[i]
    }
}

enum ArenaEvent {
    case draft(String)
    case game(LiveMatch,String)
}
struct ArenaMessage {
    var time:String
    var event:ArenaEvent
}

struct DraftBook: Codable {
    var runs = [DraftRun]()
    var active:String?
    var season = "local-1"
    var session = ""
    var cursor = 0
    var redrafting = false
    var replacements = [String]()
    var redraftID:String?
    var redraftStarted:Date?
    var completedRedraftGame:String?
    var choices = [String]()
    var observedOffer:[String]?
    var observedDeck:[String]?
    var opening:ArenaOpening?
    // Persist across log chunks and restarts until SetDraftMode closes the list.
    var beforeSnapshot:[String]?
    var activeDeck:Bool?
    var current:DraftRun? { runs.first { $0.id == active } }
    var editing:Bool { redrafting && ((current?.cards.count ?? 0) >= 35 || ((current?.cards.count ?? 0) > 30 && replacements.count >= 5)) }
    var awaitingRedraft:Bool {
        guard let r = current else { return false }
        return r.mode == "Underground" && !r.finished && (completedRedraftGame == nil || completedRedraftGame != r.games.last?.key) && (1...2).contains(r.losses) && r.games.last?.won == false
    }

    // An Arena.log list can be distinct-only after re-entry. Require the
    // independent n/30 count from the same frame as all three candidates.
    func checkedPickDeck(_ scan:ArenaScan, index i:Int) -> [String]? {
        let run = runs[i]
        guard scan.stage == .pick, scan.ids.count == 3, !scan.ids.contains(nil),
              opening == nil, activeDeck != true, !redrafting, !run.hasScore,
              (4..<30).contains(run.cards.count), scan.deckCount == run.cards.count,
              !run.cards.contains("") else { return nil }
        if !scan.deckRows.isEmpty {
            var remaining = run.cards
            for id in scan.deckRows {
                guard let slot = remaining.firstIndex(of:id) else { return nil }
                remaining.remove(at:slot)
            }
        }
        return run.cards
    }

    // Only label a live draft when the installed build can be associated with
    // its start. Replaying historical logs must not attach today's build.
    static func clientBuild(at date:Date) -> String? {
        guard abs(date.timeIntervalSinceNow) < 3600,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"unity.Blizzard Entertainment.Hearthstone"),
              let build = Bundle(url:url)?.object(forInfoDictionaryKey:"CFBundleVersion") as? String,
              !build.isEmpty, build.first?.isNumber == true else { return nil }
        return "客户端 " + build
    }

    mutating func start(_ id:String, date:Date) {
        guard !id.isEmpty, active != id else { return }
        active = id
        beforeSnapshot = nil
        activeDeck = nil
        opening = nil
        redraftStarted = nil
        completedRedraftGame = nil
        observedOffer = nil
        observedDeck = nil
        redrafting = false
        replacements = []
        redraftID = nil
        choices = []
        if !runs.contains(where:{$0.id == id}) {
            runs.insert(DraftRun(id:id,season:season,created:date,patch:Self.clientBuild(at:date)),at:0)
        }
    }

    mutating func apply(_ event:ArenaEvent, date:Date, catalog:[String:RefCard], battleDeck:[String]? = nil) {
        switch event {
        case .draft(let line):
            func after(_ token:String) -> String? {
                guard let r = line.range(of:token) else { return nil }
                return String(line[r.upperBound...]).trimmingCharacters(in:.whitespacesAndNewlines)
            }
            func identifier(_ value:String) -> String {
                let text = value.lastIndex(of:"(").map { String(value[value.index(after:$0)...]) } ?? value
                return String(text.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" })
            }
            if line.contains("SetDraftMode - NO_ACTIVE_DRAFT") {
                observedDeck = nil
                active = nil
                beforeSnapshot = nil
                activeDeck = nil
                opening = nil
                observedOffer = nil
                choices = []
                redrafting = false
                redraftID = nil
                replacements = []
                return
            }
            if let raw = after("Got new draft deck with ID:") {
                start(identifier(raw),date:date)
                return
            }
            if let raw = after("Got new redraft deck with ID:") {
                observedDeck = nil
                if active == nil { start(identifier(raw),date:date) }
                redrafting = true
                opening = nil
                observedOffer = nil
                beforeSnapshot = nil
                activeDeck = nil
                redraftID = identifier(raw)
                redraftStarted = date
                replacements = []
                choices = []
                if let i = runs.firstIndex(where:{$0.id == active}) { runs[i].mode = "Underground" }
                return
            }
            let snapshot = after("OnChoicesAndContents - Draft Deck ID:")
            if let snapshot {
                let id = identifier(snapshot)
                if id != redraftID { start(id,date:date) }
                if awaitingRedraft && redraftID == nil && !redrafting {
                    redrafting = true
                    redraftStarted = date
                    replacements = []
                }
            }
            guard let i = runs.firstIndex(where:{$0.id == active}) else { return }
            if line.contains("SetDraftMode - ") {
                activeDeck = line.contains("SetDraftMode - ACTIVE_DRAFT_DECK")
                if let prior = beforeSnapshot, !redrafting,
                   activeDeck == true || line.contains("SetDraftMode - DRAFTING") {
                    runs[i].cards = ArenaResume.preservingCopies(prior,in:runs[i].cards)
                }
                beforeSnapshot = nil
            }
            if line.contains("SetDraftMode - DRAFTING"), runs[i].cards.isEmpty,
               !redrafting, runs[i].games.isEmpty, opening == nil {
                opening = ArenaOpening()
            }
            if snapshot != nil {
                observedDeck = nil
                let hero = after("Hero Card = ").map(identifier) ?? ""
                beforeSnapshot = !redrafting && runs[i].mode == "Arena" && runs[i].hero == hero &&
                    !hero.isEmpty && runs[i].counts.values.contains(where: { $0 > 1 }) ? runs[i].cards : nil
                activeDeck = nil
                runs[i].setHero(hero)
                runs[i].cards = []
                choices = []
            } else if let raw = after("Draft deck contains card ") {
                let id = identifier(raw)
                if !id.isEmpty { runs[i].cards.append(id) }
            } else if let raw = after("OnChosen(): hero=") {
                observedDeck = nil
                runs[i].setHero(identifier(raw))
            } else if let raw = after("Client chooses: ") {
                let prior = observedDeck
                observedDeck = nil
                let id = identifier(raw)
                guard !id.isEmpty else { return }
                if id.hasPrefix("HERO_") { runs[i].setHero(id); choices = []; return }
                beforeSnapshot = nil
                let offered = choices.count == 3 ? choices : observedOffer ?? []
                // Bind once, before any click, preview or opening resolution
                // mutates the deck. Unknown or conflicting evidence stays nil.
                let phase = redrafting || runs[i].hasScore ? "redraft" : "draft"
                let deck = phase == "draft" && opening == nil && activeDeck != true &&
                    observedOffer == offered && (choices.isEmpty || choices == offered) &&
                    prior == runs[i].cards ? prior : nil
                let legendary = catalog[id]?.rarity?.uppercased() == "LEGENDARY"
                if !redrafting, runs[i].games.isEmpty, runs[i].cards.isEmpty,
                   opening?.hasEnteredPicks != true,
                   opening?.leaders.contains(id) == true || legendary || (opening != nil && opening?.leaders.count != 3 && catalog[id] == nil) {
                    if opening == nil { opening = ArenaOpening(leaders:offered) }
                    if offered.count == 3 && offered.contains(id) { opening?.leaders = offered }
                    opening?.preview = id
                    return
                }
                let waitingForTeam = opening != nil && !redrafting && runs[i].cards.count < 4
                let previewOffer = waitingForTeam && offered == opening?.leaders
                if waitingForTeam, let pending = opening {
                    // Reopening a team is never an ordinary pick.
                    if pending.leaders.contains(id) && pending.followups == nil {
                        opening?.preview = id
                        return
                    }
                    opening?.hasEnteredPicks = true
                    if opening?.followups == nil { opening?.followups = [] }
                    if (opening?.followups?.count ?? 0) < 26 { opening?.followups?.append(id) }
                    resolveTeam(index:i)
                } else if opening != nil { finishOpening(index:i) }
                if !previewOffer, offered.count == 3, offered.contains(id) {
                    if runs[i].picks == nil { runs[i].picks = [] }
                    runs[i].picks?.append(.init(offered:offered,selected:id,deckBefore:deck,phase:phase))
                }
                observedOffer = nil
                choices = []
                if waitingForTeam { return } // already buffered or resolved with the four opening cards
                if redrafting {
                    if replacements.count < 5 { replacements.append(id) }
                } else if runs[i].first == nil && (runs[i].cards.isEmpty || catalog[id]?.rarity?.uppercased() == "LEGENDARY") {
                    runs[i].first = id
                }
                if runs[i].cards.count < (redrafting ? 35 : 30) { runs[i].cards.append(id) }
            } else if let raw = after("Draft choice: ") ?? after("Draft choice contains card ") ?? after("DraftManager.OnChoicesAndContents - Choice: ") {
                let id = identifier(raw)
                if !id.isEmpty && choices.count < 3 { choices.append(id) }
            }
        case .game(let m, let key):
            guard m.isArena, let me = m.me else { return }
            observedDeck = nil
            if active == nil || current?.finished == true {
                if runs.contains(where:{$0.games.contains(where:{$0.key == key})}) { return }
                start("game-"+key,date:m.startDate ?? date)
            }
            guard let i = runs.firstIndex(where:{$0.id == active}) else { return }
            beforeSnapshot = nil
            runs[i].mode = m.type == "GT_UNDERGROUND_ARENA" ? "Underground" : "Arena"
            if let hero = m.arenaTrackerClass(for:me,run:nil) { runs[i].heroClass = hero }
            if redrafting || runs[i].cards.count != 30 || m.phase == .mulligan {
                let cards = m.entities.values.filter {
                    $0.owner == me && !$0.generated && $0.isCard && !$0.original.isEmpty &&
                    $0.original != "GAME_005" && ["HAND","DECK"].contains($0.zone)
                }.map(\.original)
                if cards.count == 30 { runs[i].cards = cards.sorted() }
            }
            if let battleDeck { runs[i].cards = battleDeck }
            else if runs[i].cards.count > 30 { runs[i].cards = [] }
            redrafting = false
            redraftStarted = nil
            redraftID = nil
            replacements = []
            choices = []
            observedOffer = nil
            if m.arenaFinished && !runs[i].games.contains(where:{$0.key == key}) {
                let deck = runs[i].cards.count == 30 ? runs[i].cards : nil
                let draws = m.events.filter { $0.player == me && $0.action == "Draw" }.map(\.card)
                runs[i].games.append(.init(key:key,won:m.outcome,opponent:m.arenaTrackerClass(for:3-me,run:nil) ?? "Unknown",
                                           deck:deck,draws:draws,
                                           wentFirst:m.firstPlayer.flatMap { [1,2].contains($0) ? $0 == me : nil },
                                           durationSeconds:m.duration.flatMap { $0 > 0 ? $0 : nil },seat:me,events:m.events))
            }
        }
    }
}

@MainActor
final class ArenaStore: ObservableObject {
    static let shared = ArenaStore(root:ReferenceLibraryCache.directoryURL)
    let root:URL
    @Published private(set) var book = DraftBook()
    @Published private(set) var stats = ArenaStatsFile()
    @Published private(set) var error:String?
    func displayStats(_ run:DraftRun) -> ArenaStatsFile {
        let hub = IndependentStats.shared
        guard hub.source(.arena) != .legacy else { return stats }
        var out = ArenaStatsFile()
        let initial = run.games.isEmpty && run.mode == "Arena"
        let mode = initial ? (UserDefaults.standard.string(forKey:"stats.draftMode") ?? "Arena") : run.mode
        if hub.uses(.arena) {
            out = FirestoneDraft.shared.current(mode:mode,hero:run.heroClass)
            if out.cards?.isEmpty != false {
                out.independent = hub.arena(mode,run.heroClass)
            }
            if !out.independentHeroes.isEmpty { return out }
        } else {
            guard hub.independentFor(.arena) else { return stats }
            out.independent = hub.arena(mode,run.heroClass)
        }
        for hero in StatFrame.classes {
            let slice = hub.arena(mode,hero)
            let key = slice.prefix+"all/hero"
            var metric = ArenaMetrics(pickRate:slice.frame.rate(key),deckWinRate:slice.frame.rate(slice.prefix+"all/game"))
            metric.games = slice.games
            metric.offeredCount = slice.frame.count(key)
            metric.sourceInfo = slice.source+" · "+slice.time()
            metric.evidence = slice.detail("all")
            out.independentHeroes[hero] = metric
        }
        // Grade only within one mode and one source. Auto may mix local and
        // community classes, so never rank the fallback against community rates.
        for (key,metric) in out.independentHeroes {
            guard let rate = metric.winRate, (metric.games ?? 0) >= 5 else { continue }
            let population = out.independentHeroes.values.filter {
                $0.shortSource == metric.shortSource && ($0.games ?? 0) >= 5
            }.compactMap(\.winRate)
            if population.count >= 3 {
                out.independentHeroes[key]?.heroGrade = ArenaCommunity.grade(rate,among:population)
            }
        }
        return out
    }
    var provider:any ArenaStatsProviding { stats }
    private let database:ArenaDatabase?
    private var dirty = false
    private var lastRecord: LiveDeckLog.ArenaRecord?
    private var modified:Date?
    var url:URL { root.appendingPathComponent("arena-runs.json") }
    var current:DraftRun? { book.current }
    func adjustScore(runID:String,before key:String,adding win:Bool?) {
        guard !key.isEmpty, book.active == runID,
              let i = book.runs.firstIndex(where:{$0.id == runID}) else { return }
        let run = book.runs[i]
        guard !run.games.contains(where:{$0.key == key}) else { return }
        if let win {
            let wins = run.wins + (win ? 1 : 0)
            let losses = run.losses + (win ? 0 : 1)
            // The player is already playing another game in this run.
            guard wins < (run.mode == "Underground" ? 12 : 5),
                  losses < (run.mode == "Underground" ? 3 : 2) else { return }
            book.runs[i].confirmedScore = .init(beforeGame:key,wins:wins,losses:losses)
        } else {
            book.runs[i].confirmedScore = nil
        }
        save()
    }
    func observe(_ scan:ArenaScan) {
        guard let i = book.runs.firstIndex(where:{$0.id == book.active}), !book.runs[i].finished else { return }
        let ids = scan.ids.compactMap { $0 }
        let oldCards = book.runs[i].cards
        var changed = book.observeOpening(scan,index:i)
        if oldCards != book.runs[i].cards {
            stats.local = ArenaLocalStats(book:book,aliases:stats.aliases ?? [:])
            book.runs[i].score = provider.score(book.runs[i])
        }
        if scan.stage == .hero && ids.count == 3 && book.runs[i].hero.isEmpty && book.runs[i].heroOffer != ids {
            book.runs[i].heroOffer = ids
            changed = true
        }
        if (scan.stage == .redraft || scan.stage == .discard) && !book.redrafting && (book.completedRedraftGame == nil || book.completedRedraftGame != book.current?.games.last?.key) {
            book.runs[i].mode = "Underground"
            book.opening = nil
            book.redrafting = true
            book.redraftStarted = Date()
            book.replacements = []
            changed = true
        }
        if scan.stage == .legendary || scan.stage == .pick || scan.stage == .redraft {
            let offer = scan.stage == .legendary ? book.opening?.leaders : (ids.count == 3 ? ids : nil)
            if book.observedOffer != offer {
                book.observedOffer = offer
                changed = true
            }
        }
        let deck = book.checkedPickDeck(scan,index:i)
        if book.observedDeck != deck {
            book.observedDeck = deck
            changed = true
        }
        if changed { save() }
    }
    init(root:URL) {
        self.root = root
        database = ArenaDatabase(root:root)
        if let saved = database?.read(matching:url) {
            book = saved
        } else if FileManager.default.fileExists(atPath:url.path) {
            do {
                let bytes = try Data(contentsOf:url)
                book = try JSONDecoder().decode(DraftBook.self,from:bytes)
                if database?.store(bytes,matching:url) != true { error = "Arena SQLite unavailable · using JSON" }
            }
            catch { self.error = "Arena history unreadable" }
        }
        // 0.3.42 classified the Chinese first-pick header as a redraft.
        // Only undo that flag on a pristine run without any redraft evidence.
        if book.redrafting, book.redraftID == nil, book.replacements.isEmpty,
           let i = book.runs.firstIndex(where:{$0.id == book.active}),
           book.runs[i].games.isEmpty, book.runs[i].cards.isEmpty, book.runs[i].first == nil,
           book.runs[i].picks?.isEmpty != false {
            book.redrafting = false
            book.runs[i].mode = "Arena"
            book.observedOffer = nil
            save()
        }
        stats.local = ArenaLocalStats(book:book,aliases:[:])
        reload()
    }
    func reload() {
        let file = root.appendingPathComponent("arena-stats.json")
        let stamp = (try? file.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate
        guard modified != stamp else { return }
        modified = stamp
        stats = (try? JSONDecoder().decode(ArenaStatsFile.self,from:Data(contentsOf:file))) ?? ArenaStatsFile()
        if let season = stats.season,!season.isEmpty { book.season = season }
        stats.local = ArenaLocalStats(book:book,aliases:stats.aliases ?? [:])
        if let i = book.runs.firstIndex(where:{$0.id == book.active}), !book.runs[i].finished,
           let value = provider.score(book.runs[i]) {
            book.runs[i].score = value
            save()
        }
    }
    func restore(_ run:DraftRun) throws {
        guard error == nil else { throw CloudFailure.local }
        guard !book.runs.contains(where:{ $0.id == run.id }) else { return }
        book.runs.append(run)
        stats.local = ArenaLocalStats(book:book,aliases:stats.aliases ?? [:])
        save()
        if error != nil { throw CloudFailure.local }
    }
    func beginSeason() {
        guard stats.season == nil else { return }
        book.season = UUID().uuidString
        stats.local = ArenaLocalStats()
        save()
    }
    func save() {
        guard error != "Arena history unreadable" else { return }
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            let bytes = try JSONEncoder().encode(book)
            try bytes.write(to:url,options:.atomic)
            dirty = false
            error = database?.store(bytes,matching:url) == true ? nil : "Arena SQLite unavailable · using JSON"
        } catch { self.error = "Arena save failed"; dirty = true }
    }
    func consume(_ state:LiveSnapshot, catalog:[String:RefCard]) {
        let messages = state.arenaMessages
        // Decks.log is an independent stream. A launch code can arrive after
        // the final Arena.log poll, or be replayed with the old cursor on upgrade.
        let records = state.decks.arenaRecords
        let changed = records.last != lastRecord || state.session != book.session
        lastRecord = records.last
        let repaired = book.repairRepeatedPreviews { catalog[$0]?.rarity?.uppercased() == "LEGENDARY" }
        if repaired || !messages.isEmpty || (changed && !records.isEmpty) {
            var next = book
            if next.session != state.session {
                next.observedDeck = nil
                next.session = state.session
                next.cursor = 0
            }
            let start = LiveFeed.date(URL(fileURLWithPath:state.session)) ?? Date()
            func timestamp(_ clock:String) -> Date {
                let parts = clock.prefix(8).split(separator:":").compactMap { Int($0) }
                guard parts.count == 3, let stamp = Calendar.current.date(bySettingHour:parts[0],minute:parts[1],second:parts[2],of:start) else { return start }
                let date = stamp < start ? stamp.addingTimeInterval(86400) : stamp
                return date.addingTimeInterval(Double("0" + clock.dropFirst(8)) ?? 0)
            }
            // A 0.10.5 save can already be at the end of Arena.log when upgraded.
            if next.redrafting, next.redraftStarted == nil, let id = next.redraftID,
               let begin = messages.last(where:{
                   if case .draft(let line) = $0.event { return line.contains("Got new redraft deck with ID: " + id) }
                   return false
               }) { next.redraftStarted = timestamp(begin.time) }
            let offset = state.arenaCount - messages.count
            if next.cursor < offset { next.observedDeck = nil }
            if next.cursor > offset {
                // On upgrade this whole entry may be behind the saved cursor.
                for message in messages.prefix(next.cursor-offset).reversed() where next.activeDeck == nil {
                    guard case .draft(let line) = message.event else { break }
                    if line.contains("SetDraftMode - ") {
                        next.activeDeck = line.contains("SetDraftMode - ACTIVE_DRAFT_DECK")
                        break
                    }
                    if line.contains("Draft Deck ID:") { break }
                }
                next.recoverOpening(from:messages.prefix(next.cursor-offset),catalog:catalog)
            }
            for (index,message) in messages.enumerated() where offset+index >= next.cursor {
                let date = timestamp(message.time)
                var deck:[String]?
                if case .game = message.event, let active = next.active {
                    deck = records.last { $0.deck.id == active && timestamp($0.stamp) <= date }?.cards
                }
                next.apply(message.event,date:date,catalog:catalog,battleDeck:deck)
                next.cursor += 1
            }
            if let i = next.runs.firstIndex(where:{$0.id == next.active}) {
                if let prior = state.arenaResume, prior.id == next.active, prior.hero == next.runs[i].hero,
                   next.runs[i].mode == "Arena", !next.redrafting, !next.runs[i].hasScore,
                   next.activeDeck != nil, next.runs[i].cards.count < 30 {
                    next.runs[i].cards = ArenaResume.preservingCopies(prior.cards,in:next.runs[i].cards)
                }
                // Restore only missing decks with a same-session, same-run launch
                // shortly before CREATE_GAME. An edit belongs to a future game.
                if changed {
                    let session = URL(fileURLWithPath:state.session).lastPathComponent + "-"
                    for j in next.runs[i].games.indices where next.runs[i].games[j].deck == nil {
                        let key = next.runs[i].games[j].key
                        guard key.hasPrefix(session) else { continue }
                        let time = timestamp(String(key.dropFirst(session.count)))
                        let candidates = records.filter {
                            $0.deck.id == next.active && !$0.edited && (0...120).contains(time.timeIntervalSince(timestamp($0.stamp)))
                        }
                        if candidates.count == 1 { next.runs[i].games[j].deck = candidates[0].cards }
                    }
                }
                // Arena.log may list only distinct cards. The anonymous Decks.log
                // records carry multiplicity and use the main run ID, even for edits.
                if let record = records.last(where:{ $0.deck.id == next.active }), !next.runs[i].finished {
                    let afterBegin = next.redraftStarted.map { timestamp(record.stamp) >= $0 } ?? false
                    if next.redrafting && !(record.edited && afterBegin) {
                        next.runs[i].cards = record.cards + next.replacements
                    } else {
                        next.runs[i].cards = record.cards
                        if record.edited && next.redrafting {
                            next.completedRedraftGame = next.runs[i].games.last?.key
                            next.redrafting = false
                            next.redraftStarted = nil
                            next.redraftID = nil
                            next.replacements = []
                            next.observedOffer = nil
                            next.choices = []
                        }
                    }
                }
                next.finishOpening(index:i)
                if next.runs[i].first == nil, !next.redrafting, next.runs[i].cards.count <= 5 {
                    next.runs[i].first = next.runs[i].cards.first { catalog[$0]?.rarity?.uppercased() == "LEGENDARY" }
                }
                // Freeze the draft-time estimate before this run contributes results.
                if next.runs[i].games.isEmpty && next.runs[i].cards.count <= 30 {
                    next.runs[i].score = provider.score(next.runs[i])
                }
            }
            book = next
            stats.local = ArenaLocalStats(book:next,aliases:stats.aliases ?? [:])
            dirty = true
        }
        if dirty { save() }
    }
}
