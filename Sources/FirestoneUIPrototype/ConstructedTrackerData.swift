import Foundation
import SwiftUI

enum TrackerPhase: String {
    case chooseDeck
    case mulligan
    case battle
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
    let opponentWeapon: Int

    var total: Int {
        playerMinions.reduce(0, +) + opponentMinions.reduce(0, +) + opponentWeapon
    }
}

struct TrackerBattleSeed: Codable, Hashable {
    let player: TrackerSideSeed
    let opponent: TrackerSideSeed
    let timer: TrackerTimerSeed
    let boardAttack: TrackerBoardAttackSeed
    let counters: TrackerCountersSeed
    let globalEffectCards: TrackerGlobalEffectsSeed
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
            record = TrackerStatDatabase.shared.recognize(selectedDeck)
            if let i = args.firstIndex(of: "--tracker-result"), args.indices.contains(i + 1) {
                record = TrackerStatDatabase.shared.recordResult(selectedDeck, won: args[i + 1].lowercased().hasPrefix("w"))
            }
        }
    }

    func chooseDeck(_ deck: DeckSummary) {
        selectedDeck = deck
        record = TrackerStatDatabase.shared.recognize(deck)
        phase = .mulligan
    }

    func continueToBattle() {
        guard selectedDeck != nil else { return }
        phase = .battle
    }

    func backToChooseDeck() { phase = .chooseDeck }
    func backToMulligan() { phase = .mulligan }
}
