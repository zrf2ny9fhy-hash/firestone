import Foundation

/// The first "Client chooses" opens a legendary package. It can be repeated
/// indefinitely without adding a single card to the deck.
struct ArenaOpening: Codable, Equatable {
    var leaders = [String]()
    var preview: String?
    var contents = [String:[String]]()
    var hasEnteredPicks = false

    // Verified in the Chinese Hunter draft. These are display hints only.
    // Never insert a static package into a deck or use it as pick evidence.
    static let hunter: [String:[String]] = [
        "WW_815": ["DEEP_037","WW_807","WW_808"],
        "TTN_092": ["RLK_827","RLK_825","LOOT_222"],
        "END_036": ["TIME_003","TIME_002","TIME_004"]
    ]

    func rows(for hero:String) -> [String] {
        leaders.flatMap { id -> [String] in
            let companions = contents[id] ?? (hero == "Hunter" ? Self.hunter[id] : nil)
            return [id] + (companions ?? [])
        }
    }
}

extension DraftBook {
    // v0.10.10 persisted every preview click. Two or three identical
    // legendary leaders, picked repeatedly from the same still-open offer,
    // cannot be a completed four-card opening. Do not touch ordinary doubles.
    mutating func repairRepeatedPreviews(isLegendary:(String)->Bool) -> Bool {
        guard opening == nil, !redrafting, let i = runs.firstIndex(where: { $0.id == active }),
              runs[i].games.isEmpty, !runs[i].hasScore, (2...3).contains(runs[i].cards.count),
              let first = runs[i].first, runs[i].cards.allSatisfy({ $0 == first }),
              let leaders = observedOffer, leaders.count == 3, Set(leaders).count == 3,
              leaders.contains(first), leaders.allSatisfy(isLegendary),
              let picks = runs[i].picks, picks.count >= 2,
              picks.allSatisfy({ $0.offered == leaders && $0.selected == first }) else { return false }
        runs[i].first = nil
        runs[i].cards = []
        runs[i].picks = nil
        runs[i].score = nil
        opening = ArenaOpening(leaders:leaders,preview:first)
        return true
    }

    // A legacy preview can have fewer picks than cards if OCR missed an
    // offer. Only repair a live, empty opening with no other deck evidence.
    mutating func observeOpening(_ scan:ArenaScan, index i:Int) -> Bool {
        guard !redrafting, runs[i].games.isEmpty, !runs[i].hasScore else { return false }
        let before = opening
        let oldCards = runs[i].cards
        let ids = scan.ids.compactMap { $0 }
        if scan.stage == .legendary {
            let offered = choices.count == 3 ? choices : ids
            guard offered.count == 3, Set(offered).count == 3 else { return false }
            if !runs[i].cards.isEmpty {
                guard scan.deckCount == 0, runs[i].cards.count < 30, runs[i].cards.allSatisfy(offered.contains),
                      runs[i].picks?.allSatisfy({ offered.contains($0.selected) }) != false else { return false }
                runs[i].cards = []
                runs[i].picks = nil
                runs[i].first = nil
                runs[i].score = nil
                opening = nil
            }
            if opening == nil { opening = ArenaOpening() }
            opening?.leaders = offered
            opening?.hasEnteredPicks = false
        } else if scan.stage == .package, let id = opening?.preview,
                  ids.count == 3, scan.ids.count == 3, runs[i].cards.isEmpty {
            opening?.contents[id] = ids
        } else if scan.stage == .pick, let pending = opening {
            // A card selection screen with an actual four-card deck confirms
            // the package. Prefer the visible deck over any preview.
            if let count = scan.deckCount, count >= 4 { opening?.hasEnteredPicks = true }
            if runs[i].cards.isEmpty && scan.deckCount == 4 {
                let leaders = pending.leaders.filter(scan.deckRows.contains)
                if scan.deckRows.count == 4, leaders.count == 1, let leader = leaders.first {
                    runs[i].cards = scan.deckRows
                    runs[i].first = leader
                } else if let id = pending.preview, let companions = pending.contents[id],
                          scan.deckRows.contains(id), scan.deckRows.allSatisfy({ $0 == id || companions.contains($0) }) {
                    runs[i].cards = [id] + companions
                    runs[i].first = id
                }
            }
            if runs[i].cards.count >= 4 { finishOpening(index:i) }
        }
        return before != opening || oldCards != runs[i].cards
    }

    mutating func finishOpening(index i:Int) {
        guard let pending = opening, runs[i].cards.count >= 4 else { return }
        let matches = pending.leaders.filter(runs[i].cards.contains)
        if matches.count == 1 {
            runs[i].first = matches[0]
            if pending.leaders.count == 3 {
                let pick = ArenaPick(offered:pending.leaders,selected:matches[0])
                if runs[i].picks == nil { runs[i].picks = [] }
                if runs[i].picks?.first != pick { runs[i].picks?.insert(pick,at:0) }
            }
        }
        opening = nil
        if observedOffer == pending.leaders { observedOffer = nil }
        if choices == pending.leaders { choices = [] }
    }
}
