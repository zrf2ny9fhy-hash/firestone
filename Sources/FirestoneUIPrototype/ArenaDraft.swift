import Foundation
import SwiftUI

extension LiveMatch {
    var isArena: Bool { ["GT_ARENA","GT_UNDERGROUND_ARENA","GT_DRAFT"].contains(type) }
    var arenaFinished: Bool { isArena && phase == .ended && me != nil && (outcome != nil || tied) }
}

struct ArenaMetrics: Codable {
    var impact, drawnImpact, deckImpact, pickRate, pr6, deckWinRate: Double?
    // Keep P(6+ wins | picked) distinct from P(picked | 6+ wins).
    var highWinPickRate:Double?
    var games, wins: Int?
    var winRate: Double? {
        if let games, let wins, games > 0, (0...games).contains(wins) { return 100*Double(wins)/Double(games) }
        return deckWinRate.flatMap { (0...100).contains($0) ? $0 : nil }
    }
}

protocol ArenaStatsProviding {
    func metrics(_ id:String, run:DraftRun) -> ArenaMetrics
    func score(_ run:DraftRun) -> Double?
}

// Percent units for rates, percentage points for differences. Canonical IDs
// allow golden, reprinted and signature variants to share a single sample.
struct ArenaStatsFile: Codable, ArenaStatsProviding {
    var season: String?
    var aliases: [String:String]?
    var cards: [String:ArenaMetrics] = [:]
    var classes: [String:Double]?
    var scopes: [String:[String:ArenaMetrics]]?
    func metrics(_ id:String,run:DraftRun) -> ArenaMetrics {
        let key = aliases?[id] ?? id
        let scope = run.mode+"/"+run.heroClass
        var metric = scopes?[scope]?[key] ?? cards[key] ?? ArenaMetrics()
        if let base = classes?[scope] ?? classes?[run.heroClass], let rate = metric.winRate {
            metric.deckImpact = rate-base
        }
        return metric
    }
    func score(_ run:DraftRun) -> Double? {
        guard !run.cards.isEmpty else { return nil }
        let base = classes?[run.mode+"/"+run.heroClass] ?? classes?[run.heroClass]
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
}

struct DraftRun: Identifiable, Codable, Equatable {
    var id:String
    var season:String
    var created = Date()
    var mode = "Arena"
    var hero = ""
    var heroClass = "Unknown"
    var first:String?
    var cards = [String]()
    var score:Double?
    var games = [ArenaOutcome]()
    var wins:Int { games.filter { $0.won == true }.count }
    var losses:Int { games.filter { $0.won == false }.count }
    var finished:Bool { mode == "Underground" ? wins >= 12 || losses >= 3 : wins >= 5 || losses >= 2 }
    var counts:[String:Int] { Dictionary(grouping:cards,by:{$0}).mapValues(\.count) }
    var totals:TrackerStatTotals { .init(wins:wins,losses:losses) }
    mutating func setHero(_ id:String) {
        guard id.hasPrefix("HERO_") else { return }
        hero = id
        let names = ["Unknown","Warrior","Shaman","Rogue","Paladin","Hunter","Druid","Warlock","Mage","Priest","Demon Hunter","Death Knight"]
        if let i = Int(id.dropFirst(5).prefix(2)), names.indices.contains(i) { heroClass = names[i] }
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
    var choices = [String]()
    var current:DraftRun? { runs.first { $0.id == active } }
    var editing:Bool { redrafting && ((current?.cards.count ?? 0) >= 35 || ((current?.cards.count ?? 0) > 30 && replacements.count >= 5)) }
    var awaitingRedraft:Bool {
        guard let r = current else { return false }
        return r.mode == "Underground" && !r.finished && (1...2).contains(r.losses) && r.games.last?.won == false
    }

    mutating func start(_ id:String, date:Date) {
        guard !id.isEmpty, active != id else { return }
        active = id
        redrafting = false
        replacements = []
        redraftID = nil
        choices = []
        if !runs.contains(where:{$0.id == id}) {
            runs.insert(DraftRun(id:id,season:season,created:date),at:0)
        }
    }

    mutating func apply(_ event:ArenaEvent, date:Date, catalog:[String:RefCard]) {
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
                active = nil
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
                if active == nil { start(identifier(raw),date:date) }
                redrafting = true
                redraftID = identifier(raw)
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
                    replacements = []
                }
            }
            guard let i = runs.firstIndex(where:{$0.id == active}) else { return }
            if snapshot != nil {
                runs[i].setHero(after("Hero Card = ").map(identifier) ?? "")
                runs[i].cards = []
                choices = []
            } else if let raw = after("Draft deck contains card ") {
                let id = identifier(raw)
                if !id.isEmpty { runs[i].cards.append(id) }
            } else if let raw = after("OnChosen(): hero=") {
                runs[i].setHero(identifier(raw))
            } else if let raw = after("Client chooses: ") {
                let id = identifier(raw)
                guard !id.isEmpty else { return }
                if id.hasPrefix("HERO_") { runs[i].setHero(id); return }
                choices = []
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
            if active == nil || current?.finished == true {
                if runs.contains(where:{$0.games.contains(where:{$0.key == key})}) { return }
                start("game-"+key,date:m.startDate ?? date)
            }
            guard let i = runs.firstIndex(where:{$0.id == active}) else { return }
            runs[i].mode = m.type == "GT_UNDERGROUND_ARENA" ? "Underground" : "Arena"
            if let hero = m.classes[me] { runs[i].heroClass = refClassLabel(hero) }
            if redrafting || runs[i].cards.count != 30 || m.phase == .mulligan {
                let cards = m.entities.values.filter {
                    $0.owner == me && !$0.generated && $0.isCard && !$0.original.isEmpty &&
                    $0.original != "GAME_005" && ["HAND","DECK"].contains($0.zone)
                }.map(\.original)
                if cards.count == 30 { runs[i].cards = cards.sorted() }
            }
            redrafting = false
            redraftID = nil
            replacements = []
            choices = []
            if m.arenaFinished && !runs[i].games.contains(where:{$0.key == key}) {
                runs[i].games.append(.init(key:key,won:m.outcome,opponent:refClassLabel(m.classes[3-me] ?? "Unknown")))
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
    var provider:any ArenaStatsProviding { stats }
    private var dirty = false
    private var modified:Date?
    var url:URL { root.appendingPathComponent("arena-runs.json") }
    var current:DraftRun? { book.current }
    func observe(_ scan:ArenaScan) {
        guard scan.stage == .redraft || scan.stage == .discard,
              let i = book.runs.firstIndex(where:{$0.id == book.active}),
              !book.runs[i].finished, !book.redrafting else { return }
        book.runs[i].mode = "Underground"
        book.redrafting = true
        book.replacements = []
        save()
    }
    init(root:URL) {
        self.root = root
        if FileManager.default.fileExists(atPath:url.path) {
            do { book = try JSONDecoder().decode(DraftBook.self,from:Data(contentsOf:url)) }
            catch { self.error = "Arena history unreadable" }
        }
        reload()
    }
    func reload() {
        let file = root.appendingPathComponent("arena-stats.json")
        let stamp = (try? file.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate
        guard modified != stamp else { return }
        modified = stamp
        stats = (try? JSONDecoder().decode(ArenaStatsFile.self,from:Data(contentsOf:file))) ?? ArenaStatsFile()
        if let season = stats.season,!season.isEmpty { book.season = season }
        if let i = book.runs.firstIndex(where:{$0.id == book.active}), !book.runs[i].finished,
           let value = provider.score(book.runs[i]) {
            book.runs[i].score = value
            save()
        }
    }
    func beginSeason() {
        guard stats.season == nil else { return }
        book.season = UUID().uuidString
        save()
    }
    func save() {
        guard error != "Arena history unreadable" else { return }
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            try JSONEncoder().encode(book).write(to:url,options:.atomic)
            dirty = false
            error = nil
        } catch { self.error = "Arena save failed"; dirty = true }
    }
    func consume(_ state:LiveSnapshot, catalog:[String:RefCard]) {
        let messages = state.arenaMessages
        if !messages.isEmpty {
            var next = book
            if next.session != state.session {
                next.session = state.session
                next.cursor = 0
            }
            let start = LiveFeed.date(URL(fileURLWithPath:state.session)) ?? Date()
            for (index,message) in messages.enumerated() where state.arenaCount-messages.count+index >= next.cursor {
                let clock = message.time.prefix(8).split(separator:":").compactMap { Int($0) }
                var date = start
                if clock.count == 3, let stamp = Calendar.current.date(bySettingHour:clock[0],minute:clock[1],second:clock[2],of:start) {
                    date = stamp < start ? stamp.addingTimeInterval(86400) : stamp
                }
                next.apply(message.event,date:date,catalog:catalog)
                next.cursor += 1
            }
            if let i = next.runs.firstIndex(where:{$0.id == next.active}) {
                if next.runs[i].first == nil, !next.redrafting, next.runs[i].cards.count <= 5 {
                    next.runs[i].first = next.runs[i].cards.first { catalog[$0]?.rarity?.uppercased() == "LEGENDARY" }
                }
                if next.runs[i].cards.count <= 30 && (!next.redrafting || next.runs[i].cards.count == 30) {
                    next.runs[i].score = provider.score(next.runs[i])
                }
            }
            book = next
            dirty = true
        }
        if dirty { save() }
    }
}
