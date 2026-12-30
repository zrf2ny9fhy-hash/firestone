import Foundation
@testable import FirestoneUIPrototype

// Only the offline evaluator sees both armies. Responses contain counts, never cards.
struct Fixture: Decodable {
    let mine, theirs: [BGUnit]
    let tier, rivalTier, life, rivalLife, turn, cap: Int
    let tribes: [String]
    let layouts: [[Int]]
}

struct Request: Decodable {
    let build: String
    let budget: Int
    let fixtures: [Fixture]
}

struct Stats: Encodable {
    var wins = 0, ties = 0, losses = 0, deaths = 0, taken = 0
    var total: Int { wins + ties + losses }
}

func simulate(_ fixture: Fixture, budget: Int) async throws -> [Stats] {
    let invalid = CocoaError(.fileReadCorruptFile)
    let f = fixture
    guard (2...7).contains(f.mine.count), (1...7).contains(f.theirs.count),
          f.life > 0, f.rivalLife > 0, (0...100).contains(f.cap),
          (1...24).contains(f.layouts.count), Set(f.layouts).count == f.layouts.count
    else { throw invalid }
    var scene = BGSimulationSetup()
    scene.round.id = f.turn
    scene.round.cap = f.cap
    scene.round.players[0].health = f.life
    scene.round.players[0].tier = f.tier
    scene.round.players[1].health = f.rivalLife
    scene.round.players[1].tier = f.rivalTier
    scene.round.theirs = f.theirs
    var results = [Stats]()
    for order in f.layouts {
        guard order.sorted() == Array(f.mine.indices) else { throw invalid }
        scene.round.mine = order.map { f.mine[$0] }
        guard scene.valid else { throw invalid }
        var stats = Stats()
        for _ in 0..<24 {
            if stats.total == budget { break }
            try AITraining.checkScene()
            let n = min(budget - stats.total, 256)
            let sample = await BGEngine.shared.run(scene.round, me:scene.me, tribes:f.tribes,
                                                   trials:n, maxSeconds:3, allowBasic:false)
            guard sample.engine == "Firestone 2.1.7", (1...n).contains(sample.count),
                  (0...sample.losses).contains(sample.deaths), sample.taken >= 0
            else { throw invalid }
            stats.wins += sample.wins
            stats.ties += sample.ties
            stats.losses += sample.losses
            stats.deaths += sample.deaths
            stats.taken += sample.taken
        }
        guard stats.total == budget else { throw invalid }
        results.append(stats)
    }
    return results
}

do {
    try AITraining.checkScene()
    let input = try JSONDecoder().decode(Request.self,from:FileHandle.standardInput.readDataToEndOfFile())
    guard input.build == "37.2.258741", [128,256,512,1024].contains(input.budget),
          (1...128).contains(input.fixtures.count) else { throw CocoaError(.fileReadCorruptFile) }
    var output = [[Stats]]()
    for fixture in input.fixtures {
        output.append(try await simulate(fixture,budget:input.budget))
    }
    try AITraining.checkScene()
    FileHandle.standardOutput.write(try JSONEncoder().encode(output))
} catch is AITraining.InMatch {
    fputs("进入对局或场景不明，停止站位模拟。\n",stderr)
    exit(2)
} catch {
    fputs("无法核对站位、模拟器版本或抽样数量。\n",stderr)
    exit(1)
}
