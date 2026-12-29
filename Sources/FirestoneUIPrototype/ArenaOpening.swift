import Foundation

/// The first "Client chooses" opens a legendary package. It can be repeated
/// indefinitely without adding a single card to the deck.
struct ArenaOpening: Codable, Equatable {
    var leaders = [String]()
    var preview: String?
    var contents = [String:[String]]()
    var hasEnteredPicks = false
    // Confirmed clicks after the preview, pending an identifiable team.
    // Optional for books saved before 0.10.12.
    var followups: [String]?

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

    // Replay only the already consumed tail of the same empty draft. Older
    // builds advanced the cursor even when the first normal pick was dropped.
    mutating func recoverOpening(from consumed:ArraySlice<ArenaMessage>, catalog:[String:RefCard]) {
        guard let pending = opening, pending.hasEnteredPicks, pending.followups == nil,
              let leader = pending.preview, pending.leaders.count == 3,
              !redrafting, let run = current, run.cards.isEmpty, run.games.isEmpty, !run.hasScore,
              let head = consumed.lastIndex(where: {
                  if case .draft(let line) = $0.event { return line.contains("OnChoicesAndContents - Draft Deck ID:") }
                  return false
              }), case .draft(let header) = consumed[head].event,
              header.contains("Draft Deck ID: " + run.id + ",") else { return }
        var tail = [String]()
        for message in consumed[(head+1)...] {
            guard case .draft(let line) = message.event else { return }
            if line.contains("SetDraftMode - DRAFTING") { continue }
            guard line.contains("Client chooses: "), let open = line.lastIndex(of:"("),
                  let end = line.lastIndex(of:")"), open < end else { return }
            let id = String(line[line.index(after:open)..<end])
            if pending.leaders.contains(id) { tail = [id] }
            else if !tail.isEmpty {
                guard let card = catalog[id], card.rarity?.uppercased() != "LEGENDARY",
                      !id.hasPrefix("HERO_") else { return }
                tail.append(id)
            }
        }
        guard tail.first == leader, (2...27).contains(tail.count),
              let i = runs.firstIndex(where:{ $0.id == active }) else { return }
        opening?.followups = Array(tail.dropFirst())
        resolveTeam(index:i)
    }

    // A normal pick proves the preview phase ended. Only use companions
    // observed for this leader in this run, never the display-only hints.
    mutating func resolveTeam(index i:Int) {
        guard runs[i].cards.isEmpty, let pending = opening,
              let leader = pending.preview, pending.leaders.contains(leader),
              let members = pending.contents[leader], members.count == 3,
              !members.contains(leader), let extra = pending.followups, !extra.isEmpty,
              extra.count <= 26 else { return }
        runs[i].cards = [leader] + members + extra
        runs[i].first = leader
        finishOpening(index:i)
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
            opening?.followups = nil
        } else if scan.stage == .package, let id = opening?.preview,
                  ids.count == 3, scan.ids.count == 3, runs[i].cards.isEmpty {
            opening?.contents[id] = ids
        } else if scan.stage == .pick, let pending = opening {
            if let count = scan.deckCount, (4...30).contains(count), runs[i].cards.isEmpty {
                opening?.hasEnteredPicks = true
                let leaders = pending.leaders.filter(scan.deckRows.contains)
                if leaders.count == 1, let leader = leaders.first {
                    let extra = pending.followups ?? []
                    if count == 4 + extra.count {
                        // Check multiplicities, not just membership. A partial
                        // list can validate a known team but cannot supply one.
                        func includes(_ cards:[String], _ subset:[String]) -> Bool {
                            var rest = cards
                            for id in subset {
                                guard let index = rest.firstIndex(of:id) else { return false }
                                rest.remove(at:index)
                            }
                            return true
                        }
                        if scan.deckRows.count == count && includes(scan.deckRows,[leader] + extra) {
                            runs[i].cards = scan.deckRows
                            runs[i].first = leader
                        } else if let companions = pending.contents[leader], companions.count == 3,
                                  !companions.contains(leader), includes([leader] + companions + extra,scan.deckRows) {
                            runs[i].cards = [leader] + companions + extra
                            runs[i].first = leader
                        }
                    }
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
                let pick = ArenaPick(offered:pending.leaders,selected:matches[0],phase:"legendary")
                if runs[i].picks == nil { runs[i].picks = [] }
                if let first = runs[i].picks?.first, first.offered == pick.offered, first.selected == pick.selected {
                    runs[i].picks?[0] = pick
                } else { runs[i].picks?.insert(pick,at:0) }
            }
        }
        opening = nil
        if observedOffer == pending.leaders { observedOffer = nil }
        if choices == pending.leaders { choices = [] }
    }
}
