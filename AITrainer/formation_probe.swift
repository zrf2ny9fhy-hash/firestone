import Foundation
@testable import FirestoneUIPrototype

// A local development-prefix replay. The caller has already fixed every board
// and ordering. No log, identifier or rival is returned to the ranking model.
struct Probe: Decodable {
    let group, offset, turn, tier, gold, hand, life: Int
    let board, shop: [String]
    let boardStrength, strength: [Int]
    let stress: Bool
    // Nonnegative = original board index. Negative = -(shop index + 1).
    let layouts: [[Int]]

    func matches(_ s: AIShopState) -> Bool {
        s.turn == turn && s.tier == tier && s.gold == gold && s.hand == hand &&
        s.board.map(\.card) == board && s.shop.map(\.card) == shop &&
        s.board.map(\.strength) == boardStrength && s.shop.map(\.strength) == strength
    }
}

struct Request: Decodable {
    let build: String
    let probes: [Probe]
    let checkBoards: [[String]]?
}

struct Trial: Encodable {
    let wins, losses, ties, deaths, taken: Int
    let engine: String
}

struct Result: Encodable {
    var skipped: String?
    var trials = [Trial]()
}

func evaluate(_ p: Probe, _ state: AIShopState, _ game: BGGame, _ earlier: [BGRound]) async throws -> Result {
    guard p.matches(state), state.me == game.me, p.life > 0 else { return Result(skipped:"snapshot") }
    let matches = game.rounds.filter { $0.id == p.turn }
    guard matches.count == 1, let actual = matches.first else { return Result(skipped:"round") }
    func eligible(_ r: BGRound) -> Bool {
        !r.theirs.isEmpty && r.players.contains(where:{ $0.id == r.rival && $0.health > 0 })
    }
    let strength = state.board.reduce(0) { $0 + $1.strength }
    func gap(_ r: BGRound) -> Int {
        abs(r.theirs.reduce(0) { $0 + $1.strength } - strength)
    }
    // A separate stress test, chosen from earlier games without using the
    // observed fight result or any strengths of the replacement boards.
    let pool = p.stress ? earlier.filter { abs($0.id-p.turn) <= 2 && eligible($0) } : [actual]
    guard let fight = pool.min(by:{ gap($0) < gap($1) }), eligible(fight),
          let opponent = fight.players.first(where:{ $0.id == fight.rival })
    else { return Result(skipped:"opponent") }

    // Combat-only comparison. Do not copy the actual end-of-turn friendly
    // effects, hand, stats, history, or forecast into any proposed layout.
    var setup = BGSimulationSetup()
    setup.round.id = p.turn
    setup.round.cap = actual.cap
    setup.round.players[0].health = p.life
    setup.round.players[0].tier = p.tier
    setup.round.players[1].health = opponent.health
    setup.round.players[1].tier = opponent.tier
    // Both sides use the visible unit tags. Recruit snapshots do not store
    // separate enchantment lists, so do not provide those only to the rival.
    setup.round.theirs = fight.theirs.enumerated().map { i, unit in
        var rival = unit
        rival.enchantments = nil
        if p.stress { rival.id = 20_000_000+i }
        return rival
    }
    setup.tribes = game.tribes
    var result = Result()
    for layout in p.layouts {
        try AITraining.checkScene()
        guard (1...7).contains(layout.count), Set(layout).count == layout.count,
              layout.allSatisfy({ $0 >= -state.shop.count && $0 < state.board.count })
        else { throw CocoaError(.fileReadCorruptFile) }
        setup.round.mine = layout.map { $0 < 0 ? state.shop[-1-$0] : state.board[$0] }
        guard setup.valid else { return Result(skipped:"invalidBoard") }
        var trials = BGForecast()
        // Hold the number of completed draws constant even under CPU throttling.
        for _ in 0..<16 {
            if trials.count == 1024 { break }
            try AITraining.checkScene()
            let n = min(256, 1024-trials.count)
            let f = await BGEngine.shared.run(setup.round,me:setup.me,tribes:setup.tribes,
                                              trials:n,maxSeconds:3,allowBasic:false)
            guard (1...n).contains(f.count), f.engine.hasPrefix("Firestone "),
                  trials.count == 0 || trials.engine == f.engine else { return Result(skipped:"engine") }
            trials.wins += f.wins
            trials.losses += f.losses
            trials.ties += f.ties
            trials.deaths += f.deaths
            trials.taken += f.taken
            trials.engine = f.engine
        }
        guard trials.count == 1024 else { return Result(skipped:"budget") }
        result.trials.append(Trial(wins:trials.wins,losses:trials.losses,ties:trials.ties,
                                   deaths:trials.deaths,taken:trials.taken,engine:trials.engine))
    }
    return result
}

func replay() async throws {
    try AITraining.checkScene()
    let decoder = JSONDecoder()
    let request = try decoder.decode(Request.self,from:FileHandle.standardInput.readDataToEndOfFile())
    guard request.build == "37.2.258741", let last = request.probes.map(\.group).max(),
          last >= 0, request.probes.allSatisfy({ $0.group >= 0 && $0.offset >= 0 })
    else { throw CocoaError(.fileReadCorruptFile) }
    let root = ReferenceLibraryCache.directoryURL
    let url = root.appendingPathComponent("restored-ids.json")
    let excluded = FileManager.default.fileExists(atPath:url.path)
        ? try decoder.decode(Set<String>.self,from:Data(contentsOf:url)) : []
    let sql = """
    SELECT snapshot FROM bg_games
    WHERE json_extract(CAST(snapshot AS TEXT),'$.mode') = 'GT_BATTLEGROUNDS'
    AND json_extract(CAST(snapshot AS TEXT),'$.clientBuild') IN ('37.2.258741','客户端 37.2.258741')
    ORDER BY json_extract(CAST(snapshot AS TEXT),'$.start') LIMIT \(last+1)
    """
    let games = try CloudLocal.rows(root,"battlegrounds",sql).map { try decoder.decode(BGGame.self,from:$0) }
    guard games.count == last+1, Set(games.map(\.start)).count == games.count else {
        throw CocoaError(.fileReadCorruptFile)
    }
    var parser = ActionParser(), states = [Int:[AIShopState]]()
    parser.audit.observeConfirmed = { g, state in states[g,default:[]].append(state) }
    _ = try RecruitSample.extract(games, excluded:excluded, logs:AIReport.logs, requiredBuild:258741,
        observe:{ parser.read($0,$1,$2) },check:AITraining.checkScene)
    parser.finish()
    // Post-prediction audit only. No combat, opposing board or entity IDs.
    if CommandLine.arguments.dropFirst().first == "--verify-lineups" {
        guard let boards = request.checkBoards, boards.count == request.probes.count,
              request.probes.allSatisfy({ $0.layouts.isEmpty && !$0.stress })
        else { throw CocoaError(.fileReadCorruptFile) }
        let labels = zip(request.probes,boards).map { p, board -> String in
            let game = games[p.group]
            guard let rows = states[p.group], rows.indices.contains(p.offset),
                  p.matches(rows[p.offset]), rows[p.offset].me == game.me else { return "missing" }
            let matches = game.rounds.filter { $0.id == p.turn }
            guard matches.count == 1, let round = matches.first,
                  !round.mine.isEmpty, !board.isEmpty else { return "missing" }
            return round.mine.map(\.card) == board ? "same" : "different"
        }
        try AITraining.checkScene()
        FileHandle.standardOutput.write(try JSONEncoder().encode(labels))
        return
    }
    guard request.checkBoards == nil else { throw CocoaError(.fileReadCorruptFile) }
    var results = [Result]()
    let first = request.probes.map(\.group).min() ?? 0
    let earlier = games.prefix(first).filter {
        $0.ended && !excluded.contains(CloudRow.hash("bg:"+$0.id))
        && $0.start.addingTimeInterval(TimeInterval(max(0,$0.duration))) < games[first].start
    }.flatMap(\.rounds)
    for p in request.probes {
        guard let rows = states[p.group], rows.indices.contains(p.offset) else {
            results.append(Result(skipped:"unavailable"))
            continue
        }
        results.append(try await evaluate(p,rows[p.offset],games[p.group],earlier))
        fputs("已核对 \(results.count)/\(request.probes.count)\n",stderr)
    }
    try AITraining.checkScene()
    FileHandle.standardOutput.write(try JSONEncoder().encode(results))
}

do { try await replay() }
catch is AITraining.InMatch { fputs("对局中或场景不明，停止模拟。\n",stderr); exit(2) }
catch { fputs("无法核对本机对局或模拟输入。\n",stderr); exit(1) }
