import Foundation
import SwiftUI

enum TrackerPhase: String {
    case chooseDeck
    case deckSelect
    case mulligan
    case battle
}

struct TrackerDeckSelectChoiceSeed: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let heroClass: String
    let isSelected: Bool
}

/// Data for the Hearthstone ladder "选择套牌" screen (Standard / Legend in the fixture).
struct TrackerDeckSelectSeed: Codable, Hashable {
    let mode: String
    let rank: String
    let rankStars: Int?
    let seasonWins: Int?
    let seasonGoal: Int?
    let choices: [TrackerDeckSelectChoiceSeed]
}

enum TrackerMarker: String {
    case skull
    case gift
}

struct TrackerCardSeed: Codable, Hashable {
    let name: String
    let cost: Int
    let count: Int
    let marker: String?
    var spent: Bool? = nil
    var used: Bool? = nil
    var cardID: String? = nil
    var originLabel: String? = nil

    var mark: TrackerMarker? { marker.flatMap(TrackerMarker.init(rawValue:)) }
}

struct TrackerZoneSeed: Codable, Identifiable, Hashable {
    let id: String
    let label: String
    let total: Int
    let cards: [TrackerCardSeed]
    let shaded: Bool
    let showTotal: Bool?

    var showsTotal: Bool { showTotal ?? true }
}

struct TrackerSideSeed: Codable, Hashable {
    static func opponentLabel(_ opponent:String) -> String {
        let names = ["DEATHKNIGHT":"死亡骑士","DEMONHUNTER":"恶魔猎手","DRUID":"德鲁伊",
                     "HUNTER":"猎人","MAGE":"法师","PALADIN":"圣骑士","PRIEST":"牧师",
                     "ROGUE":"潜行者","SHAMAN":"萨满祭司","WARLOCK":"术士","WARRIOR":"战士"]
        let key = opponent.uppercased().replacingOccurrences(of:" ",with:"")
        return "vs " + (names[key] ?? refClassLabel(opponent))
    }

    let handCount: Int
    let deckCount: Int
    let matchupLabel: String?
    let matchupWinRate: Double?
    let matchupWins: Int?
    let matchupLosses: Int?
    let globalEffects: [String]
    let zones: [TrackerZoneSeed]
}

struct TrackerTimerSeed: Codable, Hashable {
    let turn: Int
    let turnTime: String
    let playerName: String
    let opponentName: String
    let playerTurnTime: String
    let opponentTurnTime: String
    let playerTotalTime: String
    let opponentTotalTime: String
    let playerWentFirst: Bool?

    /// One round = the first player's personal turn + the second player's personal turn.
    /// `turn` counts individual personal turns, so current round = ceil(turn / 2).
    var roundNumber: Int { max(1, (turn + 1) / 2) }

    /// The Timer passes "–" for the inactive side's time, so a non-dash player time
    /// means it is the player's turn; otherwise the opponent is the active side.
    var playerIsActive: Bool {
        let t = playerTurnTime.trimmingCharacters(in: .whitespaces)
        return !(t.isEmpty || t == "–" || t == "-")
    }

    /// Hearthstone gives each turn 75 seconds. The orange bar shows the active side's
    /// elapsed turn time growing from 0 → full as that turn runs.
    static let turnTimeLimitSeconds = 75
    private static func seconds(_ text:String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }
    var playerTurnSeconds: Int? { Self.seconds(playerTurnTime) }
    var opponentTurnSeconds: Int? { Self.seconds(opponentTurnTime) }
    func progress(seconds:Int) -> Double { min(1, max(0, Double(seconds) / Double(Self.turnTimeLimitSeconds))) }
    var playerTurnProgress: Double? { playerTurnSeconds.map(progress) }
    var opponentTurnProgress: Double? { opponentTurnSeconds.map(progress) }
}

/// One known / triggered counter instance. An entry is present only when the tracker
/// has learned about it (e.g. the deck contains C'Thun from game start, or an opponent
/// has revealed spell schools). Absent entries are unknown and must not be displayed.
struct TrackerCounterSeed: Codable, Identifiable, Hashable {
    let id: String
    let label: String
    let value: String
    /// Card whose artwork is shown in the round counter slot.
    let cardID: String?
    /// Fixed-icon overrides (currently only "fatigue" -> FATIGUE.jpg).
    let icon: String?
    let tooltip: String?
}

struct TrackerCountersSeed: Codable, Hashable {
    let player: [TrackerCounterSeed]
    let opponent: [TrackerCounterSeed]
}

/// Board-attack widget input. Its displayed value is always computed:
/// sum(player minion attacks) + sum(opponent minion attacks) + opponent weapon attack.
/// A long-lasting effect card shown in the restored two-column Counters panel
/// (start-of-game, hero-power, battlecry or other game-wide effects).
struct TrackerGlobalEffectCardSeed: Codable, Identifiable, Hashable {
    let id: String
    let label: String
    let effect: String?
    let cardID: String
    let tooltip: String?
}

struct TrackerGlobalEffectsSeed: Codable, Hashable {
    let player: [TrackerGlobalEffectCardSeed]
    let opponent: [TrackerGlobalEffectCardSeed]
}

struct TrackerBoardAttackSeed: Codable, Hashable {
    let playerMinions: [Int]
    let opponentMinions: [Int]
    let playerWeapon: Int
    let opponentWeapon: Int

    /// Per-side board attack: own minion attack sum + own equipped weapon attack.
    var playerAttack: Int { playerMinions.reduce(0, +) + playerWeapon }
    var opponentAttack: Int { opponentMinions.reduce(0, +) + opponentWeapon }
}

/// Excavate is a four-tier cycle: raw count 1→1/4, 2→2/4, 3→3/4, 4→4/4,
/// 5→1/4 ... i.e. always ((count - 1) % 4) + 1. Raw count 0 means not triggered yet.
struct TrackerExcavateSeed: Codable, Hashable {
    let player: Int
    let opponent: Int

    static func tier(for count: Int) -> Int { count <= 0 ? 0 : ((count - 1) % 4) + 1 }
    var playerTier: Int { Self.tier(for: player) }
    var opponentTier: Int { Self.tier(for: opponent) }

    /// Excavate counters only advance for cards whose text has the Excavate keyword.
    static func triggers(for card: RefCard) -> Bool {
        (card.text ?? "").lowercased().contains("<b>excavate</b>") || (card.text ?? "").lowercased().contains("excavate")
    }
}

struct TrackerSecretHelperSeed: Codable, Hashable {
    let secretCount: Int
    /// Observations of actions the secret could have reacted to but did not.
    /// Each observation invalidates the secrets whose trigger condition would have fired.
    let observations: [String]
}

struct TrackerOpponentEntryMarkerSeed: Codable, Identifiable, Hashable {
    let id: String
    /// Personal-turn number at which this card entered the opponent's hand.
    let enteredTurn: Int
    /// Anchor normalized to the 1315×700 replay board image (0…1).
    let x: Double
    let y: Double
    let label: String?

    /// Display value: one round = first player turn + second player turn.
    var enteredRound: Int { max(1, (enteredTurn + 1) / 2) }
}

struct TrackerOpponentEntryTurnsSeed: Codable, Hashable {
    let hand: [TrackerOpponentEntryMarkerSeed]
    let board: [TrackerOpponentEntryMarkerSeed]
}

struct TrackerBattleSeed: Codable, Hashable {
    let player: TrackerSideSeed
    let opponent: TrackerSideSeed
    let timer: TrackerTimerSeed
    let boardAttack: TrackerBoardAttackSeed
    let counters: TrackerCountersSeed
    let globalEffectCards: TrackerGlobalEffectsSeed
    let opponentClass: String?
    let secretHelper: TrackerSecretHelperSeed?
    let excavate: TrackerExcavateSeed?
    let opponentEntryTurns: TrackerOpponentEntryTurnsSeed?
}

struct TrackerMulliganRowSeed: Codable, Hashable, Identifiable {
    let name: String
    let cost: Int
    let kept: Double
    let impact: Double
    var id: String { "\(name)#\(cost)" }
}

struct TrackerMulliganSeed: Codable, Hashable {
    let filterLine: String
    let games: Int
    let rows: [TrackerMulliganRowSeed]
    let hand: [TrackerMulliganRowSeed]
}

struct TrackerLocalData: Codable, Hashable {
    let version: Int
    let source: String
    let mulligan: TrackerMulliganSeed
    let battle: TrackerBattleSeed
    let deckSelect: TrackerDeckSelectSeed?
}

/// Local data port. A future live/event-stream source can implement the same `load()` contract.
protocol ConstructedTrackerDataPort {
    func load() throws -> TrackerLocalData
}

struct ConstructedTrackerLocalFilePort: ConstructedTrackerDataPort {
    let url: URL

    func load() throws -> TrackerLocalData {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(TrackerLocalData.self, from: data)
    }

    static func commandLineURL() -> URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--tracker-data"), args.indices.contains(i + 1) else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }

    static func bundledURL() -> URL? {
        for root in FSResources.roots {
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            while let url = e.nextObject() as? URL {
                if url.lastPathComponent == "TrackerLocalData.json" { return url }
            }
        }
        return nil
    }

    static func defaultURL() -> URL? { commandLineURL() ?? bundledURL() }
}

@MainActor
final class ConstructedTrackerBackend: ObservableObject {
    @Published var phase: TrackerPhase = .chooseDeck
    @Published var data: TrackerLocalData?
    @Published var selectedDeck: DeckSummary?
    @Published var record: TrackerStatRecord?
    @Published var loadError: String?
    @Published var uploadStatus: String = "Local upload: not sent yet"

    private let previewDB = TrackerStatDatabase(path:":memory:")
    private var didBoot = false

    func boot(decks: [DeckSummary]) {
        guard !didBoot else { return }
        didBoot = true
        if data == nil {
            if let url = ConstructedTrackerLocalFilePort.defaultURL() {
                do { data = try ConstructedTrackerLocalFilePort(url: url).load() }
                catch { loadError = "Tracker local data: \(error.localizedDescription)" }
            } else { loadError = "TrackerLocalData.json not found" }
        }
        let args = CommandLine.arguments
        var cliDeck: DeckSummary?
        if let i = args.firstIndex(of: "--tracker-deck"), args.indices.contains(i + 1) {
            cliDeck = decks.first { $0.id == args[i + 1] }
        }
        var phaseArg: TrackerPhase?
        if let i = args.firstIndex(of: "--tracker-phase"), args.indices.contains(i + 1) {
            switch args[i + 1] {
            case "select", "choose": phaseArg = .chooseDeck
            case "deckselect", "deck-select", "preselect": phaseArg = .deckSelect
            case "mulligan", "starting-hand": phaseArg = .mulligan
            case "battle", "match": phaseArg = .battle
            default: break
            }
        }
        if let cliDeck {
            selectedDeck = cliDeck
            phase = phaseArg ?? .mulligan
        } else if let phaseArg {
            if phaseArg != .chooseDeck {
                selectedDeck = decks.first { $0.id == "d01" } ?? decks.first
                phase = phaseArg
            } else { phase = phaseArg }
        }
        if phase == .battle && selectedDeck == nil { selectedDeck = decks.first { $0.id == "d01" } ?? decks.first }
        if let selectedDeck {
            record = previewDB.recognize(selectedDeck)
            if let i = args.firstIndex(of: "--tracker-result"), args.indices.contains(i + 1) {
                let won = args[i + 1].lowercased().hasPrefix("w")
                let timer = data?.battle.timer
                record = previewDB.recordResult(
                    selectedDeck, won: won,
                    opponentClass: data?.battle.opponentClass,
                    turns: timer?.turn,
                    durationSeconds: timer.flatMap { Self.parseDuration($0.turnTime) },
                    wentFirst: timer?.playerWentFirst)
                sendUpload(deck: selectedDeck, lastResult: won ? "win" : "loss")
            } else {
                sendUpload(deck: selectedDeck, lastResult: nil)
            }
        }
    }

    func chooseDeck(_ deck: DeckSummary) {
        selectedDeck = deck
        record = previewDB.recognize(deck)
        sendUpload(deck: deck, lastResult: nil)
        phase = .mulligan
    }

    func continueToBattle() {
        guard let selectedDeck else { return }
        // Explicit pre-battle recognition: re-sync the selected deck's mode + rank +
        // full decklist snapshot before leaving the mulligan screen.
        record = previewDB.recognize(selectedDeck)
        sendUpload(deck: selectedDeck, lastResult: nil)
        phase = .battle
    }

    /// Record a completed game and push the result + winrate + deck details to the local client.
    func reportResult(won: Bool) {
        guard let selectedDeck else { return }
        record = previewDB.recordResult(selectedDeck, won: won)
        sendUpload(deck: selectedDeck, lastResult: won ? "win" : "loss")
    }

    private static func parseDuration(_ s: String) -> Int? {
        let parts = s.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    private func sendUpload(deck: DeckSummary, lastResult: String?) {
        uploadStatus = "演示数据不计入战绩"
    }

    func showDeckSelectPreview() { phase = .deckSelect }
    func backToChooseDeck() { phase = .chooseDeck }
    func backToMulligan() { phase = .mulligan }
}

extension TrackerZoneSeed {
    static func flatten(_ zones:[Self],combine:Bool,usedLast:Bool) -> [Self] {
        struct Key:Hashable {
            var card:String
            var cost:Int
            var marker:String?
            var origin:String?
            var spent:Bool
        }
        var groups = [Key:[(TrackerCardSeed,Bool,Bool)]]()
        for zone in zones {
            let spent = zone.id == "Other"
            for card in zone.cards {
                let key = Key(card:card.cardID ?? card.name,cost:combine ? 0 : card.cost,
                              marker:combine ? nil : card.marker,origin:card.originLabel,spent:!combine && spent)
                groups[key,default:[]].append((card,spent,zone.shaded))
            }
        }
        let entries = groups.values.compactMap { group -> (TrackerCardSeed,Bool)? in
            guard let first = group.first else { return nil }
            let card = first.0
            let row = TrackerCardSeed(name:card.name,cost:card.cost,count:group.reduce(0){ $0+$1.0.count },
                marker:group.allSatisfy { $0.0.marker == card.marker } ? card.marker : nil,
                spent:group.allSatisfy { $0.1 },used:group.allSatisfy { $0.2 },cardID:card.cardID,originLabel:card.originLabel)
            return (row,group.allSatisfy { $0.1 })
        }.sorted { a,b in
            if usedLast && a.1 != b.1 { return !a.1 }
            if trackerCardDisplayOrder(a.0,b.0) { return true }
            if trackerCardDisplayOrder(b.0,a.0) { return false }
            return a.0.id < b.0.id
        }
        return [Self(id:"All",label:"全部卡牌",total:zones.reduce(0) { $0+$1.total },
                     cards:entries.map(\.0),shaded:false,showTotal:true)]
    }
}
