import Foundation
import SQLite3
@testable import FirestoneUIPrototype

// A read-only connection to an existing database. No local account, logs or
// identifier is included in the export. Keep real outcomes separate for scoring.
func readGames(_ url: URL) throws -> [BGGame] {
    var db: OpaquePointer?
    defer { sqlite3_close(db) }
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK,
          sqlite3_prepare_v2(db,"SELECT snapshot FROM bg_games WHERE ended = 1",-1,&statement,nil) == SQLITE_OK
    else { throw CocoaError(.fileReadUnknown) }
    var games = [BGGame]()
    while true {
        let code = sqlite3_step(statement)
        if code == SQLITE_DONE { return games }
        guard code == SQLITE_ROW, let bytes = sqlite3_column_blob(statement,0) else { throw CocoaError(.fileReadCorruptFile) }
        let data = Data(bytes:bytes,count:Int(sqlite3_column_bytes(statement,0)))
        games.append(try JSONDecoder().decode(BGGame.self,from:data))
    }
}

struct Audit: Encodable {
    let game: String
    let turn: Int
    let result: Int?
}

let root = URL(fileURLWithPath:CommandLine.arguments[1])
let folder = URL(fileURLWithPath:CommandLine.arguments[2])
let exclude = root.appendingPathComponent("restored-ids.json")
let restored = FileManager.default.fileExists(atPath:exclude.path)
    ? try JSONDecoder().decode(Set<String>.self,from:Data(contentsOf:exclude)) : []
let games = try readGames(root.appendingPathComponent("battlegrounds.sqlite"))
var audit = [Audit]()
var lookup = [String: BGGame]()
let rows = CombatTrainingExport.samples(games,excluded:restored) { row, game, damage in
    lookup[row.game] = game
    audit.append(Audit(game:row.game,turn:row.turn,result:damage.map { $0 > 0 ? 0 : ($0 < 0 ? 2 : 1) }))
}
func write<T:Encodable>(_ items: [T], _ name:String) throws {
    var data = Data()
    let encoder = JSONEncoder()
    for item in items {
        data.append(try encoder.encode(item))
        data.append(10)
    }
    try data.write(to:folder.appendingPathComponent(name),options:.withoutOverwriting)
}
guard let split = BGCombatLearner.Split(rows) else {
    print("有效对局不足 5 局，跳过训练")
    exit(2)
}
let start = ProcessInfo.processInfo.systemUptime
let small = try BGCombatLearner.fit(split.train)
print("Swift fit ms",Int((ProcessInfo.processInfo.systemUptime-start)*1000))
let predictions = split.test.map { small.predict(.init($0.mine,$0.theirs,turn:$0.turn)) }
try write(split.train,"train.jsonl")
try write(split.validation,"validation.jsonl")
try write(split.test,"test.jsonl")
let heldOut = Set(split.test.map(\.game))
try write(audit.filter { heldOut.contains($0.game) },"results.jsonl")
try write(predictions,"compact.jsonl")
print("Complete games",games.count,"usable games",Set(rows.map(\.game)).count,
      "rounds",rows.count,"train",split.train.count,"validation",split.validation.count,"test",split.test.count)

if CommandLine.arguments.contains("--positions") {
    let swaps = try await SwapProbe.run(split.validation,games:lookup)
    try write(swaps,"positions.jsonl")
    print("Position checks",swaps.count)
}
