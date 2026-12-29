import Foundation

// The combat-v1 format from feature/live-learning-v1, restricted to the fields
// actually consumed by the tokenizer. No entity IDs, scripts, logs or outcomes.
enum CombatTrainingExport {
    struct Unit: Encodable {
        let card: String
        let attack, health, tier: Int
        let shield, taunt, reborn, venom, poison, windfury, golden, stealth: Bool
        init(_ u: BGUnit) {
            card = u.card
            attack = u.attack
            health = u.health
            tier = u.tier
            shield = u.shield
            taunt = u.taunt
            reborn = u.reborn
            venom = u.venom
            poison = u.poison
            windfury = u.windfury
            golden = u.golden
            stealth = u.stealth ?? false
        }
    }

    struct Sample: Encodable {
        let version = 1
        let game: String
        let turn, cap: Int
        let heroes: [String]
        let health, tiers: [Int]
        let mine, theirs: [Unit]
        let engine: String
        let counts: [Int]
        var target: [Double] {
            let total = Double(counts.reduce(0,+))
            return counts.map { Double($0) / total }
        }
    }

    static func valid(_ board: [BGUnit]) -> Bool {
        (1...7).contains(board.count) && board.allSatisfy {
            !$0.card.isEmpty && (0...1_000_000).contains($0.attack)
                && (1...1_000_000).contains($0.health) && (0...7).contains($0.tier)
        }
    }

    // Whole games in chronological order. Ordinals only have meaning in this export.
    static func samples(_ games: [BGGame], excluded: Set<String>,
                        audit: ((Sample, BGGame, Int?) -> Void)? = nil) -> [Sample] {
        var rows = [Sample]()
        let merged = Set(games.flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
        var seen = Set<String>()
        var index = 0
        for g in games.sorted(by: { ($0.start,$0.id) < ($1.start,$1.id) }) {
            guard g.ended, g.mode == "GT_BATTLEGROUNDS", g.me > 0,
                  g.id.hasPrefix("Hearthstone_"), !merged.contains(g.id),
                  !excluded.contains(CloudRow.hash("bg:"+g.id)), seen.insert(g.id).inserted else { continue }
            let before = rows.count
            for r in BGMatchReport(g).rounds {
                guard let f = r.forecast, f.engine.hasPrefix("Firestone "),
                      [f.wins,f.ties,f.losses].allSatisfy({ (0...49999).contains($0) }),
                      (100...49999).contains(f.count), (1...100).contains(r.id),
                      r.rival > 0, g.me != r.rival, valid(r.mine), valid(r.theirs),
                      let me = r.players.first(where: { $0.id == g.me }),
                      let rival = r.players.first(where: { $0.id == r.rival }),
                      !me.hero.isEmpty, !rival.hero.isEmpty else { continue }
                let row = Sample(game:String(index),turn:r.id,cap:r.cap,heroes:[me.hero,rival.hero],
                    health:[me.health,rival.health],tiers:[me.tier,rival.tier],
                    mine:r.mine.map(Unit.init),theirs:r.theirs.map(Unit.init),
                    engine:f.engine,counts:[f.wins,f.ties,f.losses])
                rows.append(row)
                audit?(row,g,r.damage)
            }
            if rows.count > before { index += 1 }
        }
        return rows
    }
}
