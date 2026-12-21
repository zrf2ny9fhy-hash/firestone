import Foundation

/// One local-only ladder prediction computed from the pre-match reading + result.
/// `matchedObservation` is set when the prediction is later compared with a real OCR reading
/// (either this game's post-match reading, or the next game's pre-match reading).
struct LadderPrediction: Codable, Equatable {
    var reading: LadderReading
    var rule: String
    var winStreakBefore: Int
    var matchedObservation: Bool?
}

/// Hearthstone ladder rules used for the local inference layer.
/// - Each league has ranks 10..1; each rank is three stars (0...3 in the OCR reader).
///   3 stars of a rank is the same progress as 0 stars of the next rank.
/// - A loss at 0 stars drops to the previous rank's 2 stars, except at rank floors
///   (every 5 ranks: 10 and 5): there the star is lost but the rank never drops.
/// - After winning the previous two non-drawn ranked games, wins award 2 stars,
///   but only while the displayed rank is below Diamond 5.
/// - A win from Diamond 1 with 3 stars (total 150 stars) promotes to Legend;
///   Legend itself has no stars and does not demote for the rest of the season.
/// This is deliberately a baseline: seasonal Star Bonus multipliers in the lobby are
/// not read, so a mismatch with a later OCR reading is recorded, not treated as an error.
enum LadderInferenceEngine {
    static let leagues = ["Bronze","Silver","Gold","Platinum","Diamond"]
    static let maxNormalTotal = 150

    static func isLegend(_ r: LadderReading) -> Bool {
        (r.rank ?? "").hasPrefix("Legend")
    }

    /// Index 0 = Bronze 10 ... 49 = Diamond 1. Stars are 0...3.
    static func state(_ r: LadderReading) -> (index: Int, stars: Int)? {
        guard let rank = r.rank, let stars = r.stars, (0...3).contains(stars) else { return nil }
        let p = rank.split(separator: " ")
        guard p.count == 2, let league = leagues.firstIndex(of: String(p[0])), let div = Int(p[1]), (1...10).contains(div) else { return nil }
        return (league*10 + (10-div), stars)
    }

    static func isValid(_ r: LadderReading) -> Bool { isLegend(r) || state(r) != nil }

    static func total(_ r: LadderReading) -> Int? {
        guard let s = state(r) else { return nil }
        return s.index*3 + s.stars
    }

    static func equivalent(_ a: LadderReading, _ b: LadderReading) -> Bool {
        if isLegend(a) && isLegend(b) { return true }
        guard let x = total(a), let y = total(b) else { return false }
        return x == y
    }

    static func reading(format: String, total: Int) -> LadderReading {
        if total > maxNormalTotal { return LadderReading(format: format, rank: "Legend", stars: nil) }
        let idx = min(49, total / 3)
        return LadderReading(format: format, rank: "\(leagues[idx/10]) \(10 - idx%10)", stars: total - idx*3)
    }

    /// Rank floors: Bronze 10, Silver 10, ... and every 5th rank (10 and 5).
    static func isFloor(total: Int) -> Bool {
        total % 3 == 0 && (total / 3) % 5 == 0
    }

    /// Whether the displayed rank is below Diamond 5 for the win-streak bonus.
    /// (Diamond 6 with 3 stars counts as below D5 for this purpose, matching the
    /// displayed rank rather than the canonical 0-star next rank.)
    static func isBelowDiamond5(_ r: LadderReading) -> Bool {
        let p = (r.rank ?? "").split(separator: " ")
        guard p.count == 2, let league = leagues.firstIndex(of: String(p[0])), let div = Int(p[1]) else { return false }
        return league < 4 || (league == 4 && div > 5)
    }

    static func predict(after before: LadderReading, won: Bool, winStreakBefore: Int = 0) -> (reading: LadderReading, rule: String)? {
        guard let rank = before.rank else { return nil }
        if isLegend(before) {
            return (LadderReading(format: before.format, rank: rank, stars: nil), "legend")
        }
        guard let t = total(before) else { return nil }
        if won {
            let reward = winStreakBefore >= 2 && isBelowDiamond5(before) ? 2 : 1
            return (reading(format: before.format, total: t + reward), reward == 2 ? "win-streak" : "win")
        }
        if isFloor(total: t) {
            return (reading(format: before.format, total: t), "floor")
        }
        return (reading(format: before.format, total: t - 1), "loss")
    }

    /// Annotate all local games in chronological order. Does not write to disk:
    /// `LadderPrediction` / `inferredBefore` are optional fields for the UI and SQL helpers.
    static func annotate(_ games: inout [LocalGame]) {
        for i in games.indices { games[i].ladderInference = nil; games[i].inferredBefore = nil }
        let calendar = Calendar.current
        // db.history() returns newest-first; walk it oldest-first.
        let order = games.indices.sorted {
            games[$0].started == games[$1].started ? games[$0].id < games[$1].id : games[$0].started < games[$1].started
        }
        var state: [String: LadderReading] = [:]
        var season: [String: Int] = [:]
        var streak: [String: Int] = [:]
        var pending: [String: Int] = [:]

        for idx in order {
            let g = games[idx]
            guard g.type == "GT_RANKED" else { continue }
            let fmt = g.deck.format
            let month = calendar.component(.year, from: g.started)*100 + calendar.component(.month, from: g.started)
            if season[fmt] != month { season[fmt] = month; streak[fmt] = 0; pending[fmt] = nil; state[fmt] = nil }

            let observed = LadderReading(format: fmt, rank: g.deck.rank, stars: g.deck.stars)
            let hasObservedBefore = isValid(observed)

            // If the previous game's missing after-prediction can be checked by this game's
            // observed pre-match reading, record the verification.
            if hasObservedBefore, let pi = pending[fmt] {
                if let p = games[pi].ladderInference { games[pi].ladderInference?.matchedObservation = equivalent(p.reading, observed) }
                pending[fmt] = nil
            }

            var before: LadderReading? = hasObservedBefore ? observed : state[fmt]
            if !hasObservedBefore, let b = before { games[idx].inferredBefore = b }

            var pred: (reading: LadderReading, rule: String)? = nil
            if let b = before, let won = g.won {
                pred = predict(after: b, won: won, winStreakBefore: streak[fmt] ?? 0)
            }

            var inference: LadderPrediction? = pred.map {
                LadderPrediction(reading: $0.reading, rule: $0.rule, winStreakBefore: streak[fmt] ?? 0, matchedObservation: nil)
            }
            if let after = g.after, isValid(after) {
                if let pred { inference?.matchedObservation = equivalent(pred.reading, after) }
                state[fmt] = after
                pending[fmt] = nil
            } else if let pred {
                state[fmt] = pred.reading
                pending[fmt] = idx
            }
            games[idx].ladderInference = inference
            if g.won == true { streak[fmt, default: 0] += 1 } else if g.won == false { streak[fmt] = 0 }
        }
    }
}
