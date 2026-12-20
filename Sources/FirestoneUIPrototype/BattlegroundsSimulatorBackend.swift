import Foundation
import SwiftUI

struct SimulatorMinion: Identifiable, Hashable {
    let id: String
    let attack: Int
    let health: Int
    let symbol: String
    let golden: Bool
}

@MainActor
final class BattlegroundsSimulatorBackend: ObservableObject {
    @Published var turn = 9
    @Published var topHealth = 7
    @Published var bottomHealth = 15
    @Published var topGlobalUndead = 0
    @Published var topGlobalEternal = 0
    @Published var bottomGlobalUndead = 0
    @Published var bottomGlobalEternal = 0
    @Published var isSimulating = false
    @Published var hasSimulated = false
    @Published var repositioned = false
    @Published var isLoading = false

    let topBoard: [SimulatorMinion] = MockSimulatorData.topBoard
    let bottomBoard: [SimulatorMinion] = MockSimulatorData.bottomBoard
    let winRate = 99.2
    let tieRate = 0.8
    let lossRate = 0.0
    let topDamage = 11.5
    let bottomDamage = 5.0
    let winDamage = 99.2

    var displayedBottomBoard: [SimulatorMinion] {
        repositioned ? Array(bottomBoard.reversed()) : bottomBoard
    }

    func simulate() async {
        guard !isSimulating else { return }
        isSimulating = true
        hasSimulated = false
        try? await Task.sleep(nanoseconds: 550_000_000)
        isSimulating = false
        hasSimulated = true
    }

    func reset() {
        turn = 9
        topHealth = 7
        bottomHealth = 15
        topGlobalUndead = 0
        topGlobalEternal = 0
        bottomGlobalUndead = 0
        bottomGlobalEternal = 0
        hasSimulated = false
        repositioned = false
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
    }
}

enum MockSimulatorData {
    static let topBoard: [SimulatorMinion] = [
        .init(id: "t1", attack: 23, health: 20, symbol: "person.fill", golden: true),
        .init(id: "t2", attack: 10, health: 11, symbol: "person.fill", golden: false),
        .init(id: "t3", attack: 8, health: 4, symbol: "person.fill", golden: false),
        .init(id: "t4", attack: 21, health: 22, symbol: "person.fill", golden: false),
        .init(id: "t5", attack: 8, health: 9, symbol: "shield.fill", golden: false),
        .init(id: "t6", attack: 3, health: 2, symbol: "bolt.fill", golden: false),
        .init(id: "t7", attack: 8, health: 8, symbol: "person.fill", golden: false)
    ]
    static let bottomBoard: [SimulatorMinion] = [
        .init(id: "b1", attack: 2, health: 2, symbol: "person.fill", golden: false),
        .init(id: "b2", attack: 57, health: 59, symbol: "person.fill", golden: true),
        .init(id: "b3", attack: 3, health: 3, symbol: "person.fill", golden: false),
        .init(id: "b4", attack: 21, health: 20, symbol: "sparkles", golden: false),
        .init(id: "b5", attack: 4, health: 6, symbol: "shield.fill", golden: false),
        .init(id: "b6", attack: 6, health: 6, symbol: "person.fill", golden: false),
        .init(id: "b7", attack: 31, health: 30, symbol: "person.fill", golden: true)
    ]
}
