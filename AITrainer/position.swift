import Foundation
@testable import FirestoneUIPrototype

// Diagnostic counterfactuals only, on validation games. Use the same opponent,
// effects and tribe pool throughout. No results from the held-out games.
struct SwapProbe: Encodable {
    let game: String
    let turn: Int
    let swapped: [Int]
    let original: [Int]
    let candidate: [Int]
    let searched: Int
    let engine: String

    static func simulate(_ r: BGRound, in g: BGGame, n: Int) async throws -> BGForecast {
        let f = await BGEngine.shared.run(r, me:g.me, tribes:g.tribes, trials:n,
                                          maxSeconds:3, allowBasic:false)
        guard f.engine == r.forecast?.engine, f.count >= n/2 else {
            throw NSError(domain:"Simulator unavailable, changed or timed out",code:1)
        }
        return f
    }

    static func run(_ rows: [CombatTrainingExport.Sample], games: [String: BGGame]) async throws -> [Self] {
        var reports = [Self]()
        for row in rows where row.mine.count >= 2 && row.target.max()! < 0.95 {
            guard let g = games[row.game],
                  let r = BGMatchReport(g).rounds.first(where:{ $0.id == row.turn }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var best = r, score = -1.0
            let choices = BGSimulationSetup.candidates(r.mine)
            for lineup in choices {
                var alt = r
                alt.mine = lineup
                let s = try await simulate(alt,in:g,n:256)
                let value = Double(s.wins)/Double(s.count)
                if value > score { best = alt; score = value }
            }
            // Do not report the maximized search score. Repeat both evaluations
            // from scratch with a larger, equal budget, even when no swap won.
            let a = try await simulate(r,in:g,n:2048)
            let b = try await simulate(best,in:g,n:2048)
            let changes = r.mine.indices.filter { r.mine[$0].id != best.mine[$0].id }.map { $0+1 }
            reports.append(Self(game:row.game, turn:row.turn, swapped:changes,
                                original:[a.wins,a.ties,a.losses], candidate:[b.wins,b.ties,b.losses],
                                searched:choices.count, engine:a.engine))
        }
        return reports
    }
}
