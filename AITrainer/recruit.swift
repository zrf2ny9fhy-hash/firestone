import Foundation
@testable import FirestoneUIPrototype

// Offline export. No dates, entity IDs, player names or text from logs.
struct Choice: Encodable {
    let group, turn, target: Int
    let shop, board: [String]
    let strength: [Int]
    let base: [[Double]]
}

struct Batch: Encodable {
    let build, mode: String
    let attempts: Int
    let rows: [Choice]
    let actions: ActionAudit
    let historicalBoards: [[[String]]]
    let legacyWeights: [Double]
}

let root = ReferenceLibraryCache.directoryURL
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
let decoder = JSONDecoder()
let restored = root.appendingPathComponent("restored-ids.json")
let excluded = FileManager.default.fileExists(atPath:restored.path)
    ? try decoder.decode(Set<String>.self,from:Data(contentsOf:restored)) : []
var checkAt = Date.distantPast
func check() throws {
    if Date() >= checkAt {
        try AITraining.checkScene()
        checkAt = Date().addingTimeInterval(1)
    }
}
func run() throws {
    try check()
    let games = try CloudLocal.rows(root,"battlegrounds","SELECT snapshot FROM bg_games")
        .map { try decoder.decode(BGGame.self,from:$0) }.sorted { $0.start < $1.start }
    let mode = "GT_BATTLEGROUNDS"
    let requested = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
    let latest = games.last { $0.mode == mode && !excluded.contains(CloudRow.hash("bg:"+$0.id)) }
    let build = requested ?? CommunityAnalytics.patch(latest?.clientBuild)
    guard build.range(of:"^[0-9]+[.][0-9]+([.][0-9]+)?[.][0-9]{5,9}$",options:.regularExpression) != nil,
          let suffix = build.split(separator:".").last, let number = Int(suffix) else {
        print("最新战绩缺少精确版本。请明确指定带构建号的版本。")
        exit(2)
    }
    let compatible = games.filter { $0.mode == mode && CommunityAnalytics.patch($0.clientBuild) == build }
    var parser = ActionParser()
    _ = try RecruitSample.extract(compatible,excluded:excluded,logs:AIReport.logs,requiredBuild:number,
        observe:{ parser.read($0,$1,$2) },check:check)
    parser.finish()
    let purchases = parser.audit.purchases
    let groups = Set(purchases.map(\.game)).sorted()
    guard groups.count >= 3, let first = groups.first else {
        print("至少需要三局含可核验购买的单人战棋。")
        exit(2)
    }
    let merged = Set(games.flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
    // Historical boards are a popularity prior only, never purchase labels.
    let past = compatible.prefix(first).filter {
        $0.ended && $0.mode == "GT_BATTLEGROUNDS" && !merged.contains($0.id)
        && !excluded.contains(CloudRow.hash("bg:"+$0.id))
        && $0.start.addingTimeInterval(TimeInterval(max(0,$0.duration))) < compatible[first].start
    }.map { g in
        g.rounds.compactMap { r in
            (1...7).contains(r.mine.count) ? r.mine.map(\.card) : nil
        }
    }.filter { !$0.isEmpty }
    var examples = [AIExample]()
    var rows = [Choice]()
    for r in purchases {
        try check()
        let options = r.shop.map { AIReport.option($0,board:r.board,turn:r.turn) }
        examples.append(AIExample(group:r.game,context:"",options:options,label:r.picked))
        rows.append(Choice(group:r.game,turn:r.turn,target:r.picked,shop:r.shop.map(\.card),
                           board:r.board.map(\.card),strength:r.shop.map(\.strength),base:options.map(\.features)))
    }
    let attempts = parser.audit.attempts["buy",default:0]
    guard let original = try AIReport.train(.bg,rows:examples,attempts:attempts) else { exit(2) }
    let batch = Batch(build:build,mode:mode,attempts:attempts,rows:rows,actions:parser.audit,
                      historicalBoards:past,legacyWeights:original.policy.weights)
    try JSONEncoder().encode(batch).write(to:folder.appendingPathComponent("batch.json"),options:.withoutOverwriting)
    print("Build",build,"Original",original.correct,original.top3,original.test.count,"history",past.count)
}
do { try run() }
catch is AITraining.InMatch { print("进入对局或无法确认场景，训练停止。"); exit(2) }
catch { print("无法读取本机战绩或写出训练数据。"); exit(1) }
