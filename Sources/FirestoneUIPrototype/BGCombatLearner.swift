import Foundation

// Compact model for small collections. Swapping boards must exchange win and
// loss probabilities exactly. Draw features are invariant under the swap.
struct BGCombatLearner {
    typealias Sample = CombatTrainingExport.Sample
    typealias Unit = CombatTrainingExport.Unit
    struct Features {
        let delta, draw: [Double]
        init(_ mine: [Unit], _ theirs: [Unit], turn: Int) {
            func side(_ units: [Unit]) -> [Double] {
                var attack = 0.0, health = 0.0, shields = 0.0, reborn = 0.0
                var lethal = 0.0, windfury = 0.0, stars = 0.0
                for u in units {
                    attack += Double(u.attack)
                    health += Double(u.health)
                    shields += u.shield ? 1 : 0
                    reborn += u.reborn ? 1 : 0
                    lethal += u.venom || u.poison ? 1 : 0
                    windfury += u.windfury ? 1 : 0
                    stars += Double(u.tier)
                }
                return [log1p(attack), log1p(health), Double(units.count)/2,
                        shields, reborn, lethal, windfury, stars/8]
            }
            let d = zip(side(mine),side(theirs)).map(-)
            delta = d
            draw = [1, min(Double(turn),15)/10, abs(d[0]+d[1]), abs(d[2])]
        }
    }

    private(set) var strength = [Double](repeating:0,count:8)
    private(set) var draw = [Double](repeating:0,count:4)
    func predict(_ x: Features) -> [Double] {
        let a = zip(strength,x.delta).reduce(0) { $0 + $1.0 * $1.1 }
        let b = zip(draw,x.draw).reduce(0) { $0 + $1.0 * $1.1 }
        let peak = max(abs(a),b)
        let y = [exp(a-peak),exp(b-peak),exp(-a-peak)]
        let total = y.reduce(0,+)
        return y.map { $0 / total }
    }

    static func fit(_ rows: [Sample]) throws -> Self {
        guard !rows.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let examples = rows.map { (Features($0.mine,$0.theirs,turn:$0.turn),$0.target) }
        var model = Self()
        for _ in 0..<250 {
            try Task.checkCancellation()
            var gradient = Self()
            for (x,y) in examples {
                let p = model.predict(x)
                let error = (p[0]-y[0]) - (p[2]-y[2])
                for j in x.delta.indices { gradient.strength[j] += error * x.delta[j] }
                for j in x.draw.indices { gradient.draw[j] += (p[1]-y[1]) * x.draw[j] }
            }
            let step = 0.18 / Double(rows.count)
            for j in model.strength.indices {
                model.strength[j] = 0.9946 * model.strength[j] - step * gradient.strength[j]
            }
            for j in model.draw.indices {
                let decay = j == 0 ? 1.0 : 0.9946
                model.draw[j] = decay * model.draw[j] - step * gradient.draw[j]
            }
        }
        return model
    }
}

extension BGCombatLearner {
    struct Split {
        let train, validation, test: [Sample]
        init?(_ rows: [Sample]) {
            var seen = Set<String>()
            let games = rows.map(\.game).filter { seen.insert($0).inserted }
            guard games.count >= 5 else { return nil }
            let n = games.count / 5
            let heldOut = Set(games.suffix(n))
            let tuning = Set(games.dropLast(n).suffix(n))
            train = rows.filter { !heldOut.contains($0.game) && !tuning.contains($0.game) }
            validation = rows.filter { tuning.contains($0.game) }
            test = rows.filter { heldOut.contains($0.game) }
        }
    }
}

extension BGCombatLearner {
    struct Report {
        let model: BGCombatLearner
        let trainGames, trainRounds, testGames, testRounds: Int
        let error, baseline: Double
    }

    // Called only by an explicit action in the offline simulator.
    static func evaluate(_ games: [BGGame], excluded: Set<String>) async throws -> Report? {
        let rows = CombatTrainingExport.samples(games,excluded:excluded)
        guard let split = Split(rows) else { return nil }
        let model = try fit(split.train)
        var avg = [Double](repeating:0,count:3)
        for r in split.train {
            for (i,value) in r.target.enumerated() { avg[i] += value / Double(split.train.count) }
        }
        var error = 0.0, baseline = 0.0
        for r in split.test {
            let p = model.predict(Features(r.mine,r.theirs,turn:r.turn))
            for (i,value) in r.target.enumerated() {
                error += abs(p[i] - value)
                baseline += abs(avg[i] - value)
            }
        }
        let n = Double(split.test.count * 3)
        return Report(model:model,trainGames:Set(split.train.map(\.game)).count,
                      trainRounds:split.train.count,testGames:Set(split.test.map(\.game)).count,
                      testRounds:split.test.count,error:error/n,baseline:baseline/n)
    }
}
