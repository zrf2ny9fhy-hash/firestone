import Foundation

struct RecruitSample {
    let game, turn: Int
    let shop, board: [BGUnit]
    let picked: Int

    static func extract(_ games: [BGGame], excluded: Set<String>, logs: URL, requiredBuild: Int? = nil,
                        observe: ((String, BGPower, [String:Int]) -> Void)? = nil,
                        check: () throws -> Void) throws -> (rows: [Self], attempts: Int) {
        let merged = Set(games.flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
        var mapping = [String:Int]()
        for (n,g) in games.sorted(by: { $0.start < $1.start }).enumerated()
        where g.mode == "GT_BATTLEGROUNDS" && !merged.contains(g.id) && !excluded.contains(CloudRow.hash("bg:"+g.id)) {
            for segment in [g.id] + (g.segments ?? []) { mapping[segment] = n }
        }
        let names = Set(mapping.keys.map { String($0.prefix(while: { $0 != "-" })) })
        var rows = [Self](), attempts = 0, seen = Set<String>()
        for dir in try FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys:nil)
            .sorted(by:{ $0.path < $1.path }) where names.contains(dir.lastPathComponent) {
            let url = dir.appendingPathComponent("Power.log")
            guard url.resolvingSymlinksInPath().path == url.standardizedFileURL.path,
                  FileManager.default.fileExists(atPath:url.path) else { continue }
            try check()
            let file = try FileHandle(forReadingFrom:url)
            defer { try? file.close() }
            var power = BGPower(), buffer = Data()
            var build: Int?
            var pending: (sample: Self, segment: String)?
            while let chunk = try file.read(upToCount:131072), !chunk.isEmpty {
                try check()
                buffer.append(chunk)
                while let i = buffer.firstIndex(of:10) {
                    let raw = buffer[..<i]
                    buffer.removeSubrange(...i)
                    guard raw.dropFirst(18).starts(with:" GameState.DebugPrint".utf8) else { continue }
                    let line = String(decoding:raw,as:UTF8.self)
                    let root = "GameState.DebugPrintPower() - "
                    if line.contains(root+"CREATE_GAME") { build = nil; pending = nil }
                    if let field = line.range(of:"GameState.DebugPrintGame() - BuildNumber=") {
                        build = Int(line[field.upperBound...].prefix(while: \.isNumber))
                    }
                    if let observe, let requiredBuild, build == requiredBuild,
                       line.contains(root+"BLOCK_") || line.contains("GameState.DebugPrintOptions() - id=") ||
                       line.contains("GameState.DebugPrintOptions() -   option ") ||
                       line.contains("GameState.DebugPrintOptions() -     target ") ||
                       line.contains("GameState.DebugPrintEntityChoices()") ||
                       line.contains("GameState.DebugPrintEntitiesChosen()") ||
                       line.contains(" tag=NUM_OPTIONS_PLAYED_THIS_TURN ") {
                        observe(line,power,mapping)
                    }
                    // A versioned observer handles its own labels. The in-app
                    // legacy extractor is kept separate for the original lab.
                    if observe == nil, line.contains(root+"BLOCK_START ") {
                        pending = nil
                        if requiredBuild == nil || requiredBuild == build,
                           line.contains("BlockType=PLAY "), line.contains("cardId=TB_BaconShop_DragBuy "),
                           let f = power.frame, !f.combat, !f.game.ended, f.turn > 0,
                           let game = mapping[f.segmentID], let target = line.range(of:" Target=["),
                           line[..<target.lowerBound].contains("player=\(f.game.me)]") {
                            attempts += 1
                            let info = line[target.upperBound...]
                            if let key = info.range(of:"id="),
                               let id = Int(info[key.upperBound...].prefix(while:\.isNumber)),
                               f.shop.count > 1, f.board.count <= 7,
                               let pick = f.shop.firstIndex(where:{ $0.id == id }),
                               info.contains("cardId=\(f.shop[pick].card) ") {
                                pending = (Self(game:game,turn:f.turn,shop:f.shop,board:f.board,picked:pick),f.segmentID)
                            }
                        }
                    }
                    power.consume(line,session:dir)
                    if let (row,segment) = pending, line.contains(root+"BLOCK_END") {
                        pending = nil
                        let id = row.shop[row.picked].id
                        if power.confirmsPurchase(id,segment:segment),
                           seen.insert("\(row.game)-\(row.turn)-\(id)").inserted { rows.append(row) }
                    }
                }
                if buffer.count > 1_048_576 { throw CocoaError(.fileReadCorruptFile) }
            }
        }
        return (rows,attempts)
    }
}
