import Foundation
import CryptoKit
import Security
import SQLite3

enum CloudFailure: String, LocalizedError {
    case login = "登录码无效或登录已过期，请重新登录"
    case limit = "请求较多，请稍等一分钟再试"
    case nickname = "昵称需为 1 至 24 个字符"
    case differentOwner = "本地战绩已绑定其他账号。多人共用电脑请使用独立的 macOS 用户。"
    case unbound = "尚未配置 Cloudflare 连接"
    case auth = "云端拒绝授权，请检查同步凭据"
    case local = "本机数据库暂时不可读"
    case invalid = "云端数据校验失败"
    case service = "未能完成云端请求，稍后可重试"
    case keychain = "无法访问登录钥匙串"
    var errorDescription: String? { rawValue }
}

// The endpoint and its scoped token are provisioned locally, never in the bundle.
struct CloudConnection: Codable {
    let endpoint: String
    let token: String
    private static var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"com.firestone.ui-prototype.cloud.v1",
         kSecAttrAccount as String:"history"]
    }
    func validate() throws {
        guard let url = URL(string:endpoint), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty, !endpoint.hasSuffix("/"), token.count >= 32,
              token.rangeOfCharacter(from:.whitespacesAndNewlines) == nil else { throw CloudFailure.invalid }
    }
    func save() throws {
        try validate()
        var item = Self.query
        let data = try JSONEncoder().encode(self)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var result = SecItemAdd(item as CFDictionary,nil)
        if result == errSecDuplicateItem {
            result = SecItemUpdate(Self.query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        }
        guard result == errSecSuccess else { throw CloudFailure.keychain }
    }
    static func load() throws -> Self {
        var q = query
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary,&result)
        if code == errSecItemNotFound { throw CloudFailure.unbound }
        guard code == errSecSuccess, let bytes = result as? Data else { throw CloudFailure.keychain }
        let value = try JSONDecoder().decode(Self.self,from:bytes)
        try value.validate()
        return value
    }
}

struct CloudRow: Codable, Identifiable {
    var id, kind: String
    let played: Int
    let label, detail, digest: String
    var payload, base: String?
    var date: Date { Date(timeIntervalSince1970:Double(played)) }
    static func hash(_ text:String) -> String {
        SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined()
    }
    init<T:Encodable>(_ kind:String,_ key:String,_ date:Date,_ label:String,_ detail:String,_ data:T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys,.withoutEscapingSlashes]
        let text = String(decoding:try encoder.encode(data),as:UTF8.self)
        guard !key.isEmpty, !text.contains("/Users/"), text.utf8.count <= 1_800_000 else { throw CloudFailure.invalid }
        id = Self.hash(kind+":"+key)
        self.kind = kind
        played = Int(date.timeIntervalSince1970)
        self.label = label
        self.detail = detail
        digest = Self.hash(text)
        payload = text
    }
}

enum CloudLocal {
    // Read saved snapshots only, excluding inferred legacy rows, mock decks and recognition logs.
    static func rows(_ root:URL, _ name:String, _ sql:String) throws -> [Data] {
        let url = root.appendingPathComponent(name+".sqlite")
        guard FileManager.default.fileExists(atPath:url.path) else { return [] }
        var db:OpaquePointer?, st:OpaquePointer?
        defer { sqlite3_finalize(st); sqlite3_close(db) }
        guard sqlite3_open_v2(url.path,&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK else { throw CloudFailure.local }
        sqlite3_busy_timeout(db,2000)
        guard sqlite3_prepare_v2(db,sql,-1,&st,nil) == SQLITE_OK else { throw CloudFailure.local }
        var result = [Data]()
        while true {
            let step = sqlite3_step(st)
            if step == SQLITE_DONE { return result }
            guard step == SQLITE_ROW, let ptr = sqlite3_column_blob(st,0) else { throw CloudFailure.local }
            result.append(Data(bytes:ptr,count:Int(sqlite3_column_bytes(st,0))))
        }
    }

    static func arenaRow(_ run:DraftRun) throws -> CloudRow {
        // Preserve the existing cloud schema and digest. Decision-time snapshots
        // and training metadata belong to the local draft book only.
        var history = run
        history.picks = run.picks?.map { ArenaPick(offered:$0.offered,selected:$0.selected) }
        let detail = "\(run.wins) 胜 \(run.losses) 负  ·  \(run.games.count) 场"
        return try CloudRow("arena",run.id,run.created,run.heroClass,detail,history)
    }

    static func collect(root:URL = ReferenceLibraryCache.directoryURL) throws -> [CloudRow] {
        let decoder = JSONDecoder()
        var records = [CloudRow]()
        let bg = try rows(root,"battlegrounds","SELECT snapshot FROM bg_games WHERE ended=1")
            .map { try decoder.decode(BGGame.self,from:$0) }
        let merged = Set(bg.flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
        for game in bg where game.hasResult && !merged.contains(game.id) {
            let delta = bgDelta(game.change)
            let score = game.ratingAfter.map(String.init) ?? "–"
            let mode = game.duos ? "双打" : "单人"
            let detail = "\(mode)  \(game.placementLabel)  ·  \(score)  (\(delta))  ·  \(game.rounds.count) 轮"
            records.append(try CloudRow("bg",game.id,game.start,game.hero,detail,game))
        }
        for blob in try rows(root,"tracker_stats","SELECT payload FROM constructed_games") {
            var game = try decoder.decode(LocalGame.self,from:blob)
            game.opponentLabel = nil
            let detail = (game.deck.format == "Brawl" ? "乱斗 · " : "") + "\(game.result)  ·  \(game.opponent)  ·  \(game.progression)  ·  \(game.turns) 回合"
            records.append(try CloudRow("constructed",game.id,game.started,game.deck.deckName,detail,game))
        }
        for blob in try rows(root,"arena","SELECT snapshot FROM arena_book") {
            for run in try decoder.decode(DraftBook.self,from:blob).runs where !run.games.isEmpty {
                records.append(try arenaRow(run))
            }
        }
        guard Set(records.map(\.id)).count == records.count else { throw CloudFailure.invalid }
        return records
    }
}

final class CloudRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

struct CloudAPI {
    let connection:CloudConnection
    var owner:String? = nil
    private static let session:URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.httpShouldSetCookies = false
        options.urlCredentialStorage = nil
        options.timeoutIntervalForResource = 60
        return URLSession(configuration:options,delegate:CloudRedirectPolicy(),delegateQueue:nil)
    }()
    private func request<T:Decodable>(_ type:T.Type, path:String = "", body:Data? = nil) async throws -> T {
        try connection.validate()
        guard let url = URL(string:connection.endpoint+"/api/v1/records"+path) else { throw CloudFailure.invalid }
        var req = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:25)
        req.setValue("Bearer "+connection.token,forHTTPHeaderField:"Authorization")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = body
        }
        let (data,response) = try await Self.session.data(for:req)
        guard let http = response as? HTTPURLResponse else { throw CloudFailure.service }
        if http.statusCode == 429 { throw CloudFailure.limit }
        if [401,403].contains(http.statusCode) { throw owner == nil ? CloudFailure.auth : CloudFailure.login }
        guard http.statusCode == 200 else { throw CloudFailure.service }
        return try JSONDecoder().decode(type,from:data)
    }
    private struct Page:Decodable { let items:[CloudRow]; let next:String? }
    private struct Receipt:Decodable { let changed:Int }
    private func valid(_ id:String) -> Bool {
        id.count == 64 && id.allSatisfy { $0.isHexDigit && $0.isASCII }
    }
    func list() async throws -> [CloudRow] {
        var rows = [CloudRow]()
        var cursor = ""
        repeat {
            let page = try await request(Page.self,path:cursor.isEmpty ? "" : "?after="+cursor)
            for row in page.items {
                guard valid(row.id), valid(row.digest), row.id > cursor else { throw CloudFailure.invalid }
                cursor = row.id
                rows.append(row)
            }
            guard let next = page.next else { break }
            guard !page.items.isEmpty, next == cursor else { throw CloudFailure.invalid }
        } while true
        return rows.sorted { $0.played > $1.played }
    }
    func retrieve(_ item:CloudRow) async throws -> Data {
        guard valid(item.id) else { throw CloudFailure.invalid }
        let row = try await request(CloudRow.self,path:"/"+item.id)
        guard row.id == item.id, row.digest == item.digest, let payload = row.payload,
              CloudRow.hash(payload) == item.digest else { throw CloudFailure.invalid }
        return Data(payload.utf8)
    }

    struct Result { let rows:[CloudRow]; let changed, conflicts:Int }
    func sync(root:URL = ReferenceLibraryCache.directoryURL) async throws -> Result {
        let local = try CloudLocal.collect(root:root)
        let scope = connection.endpoint + (owner.map { "/"+$0 } ?? "")
        let checkpoint = root.appendingPathComponent("cloud-"+CloudRow.hash(scope)+".json")
        let saved = (try? JSONDecoder().decode([String:String].self,from:Data(contentsOf:checkpoint))) ?? [:]
        var remote = try await list()
        let versions = Dictionary(uniqueKeysWithValues:remote.map { ($0.id,$0.digest) })
        var batch = [CloudRow](), changed = 0, size = 0
        for var row in local where versions[row.id] != row.digest {
            if let current = versions[row.id], current != saved[row.id] { continue }
            row.base = versions[row.id]
            let length = try JSONEncoder().encode(row).count
            if !batch.isEmpty && (size+length > 3_900_000 || batch.count >= 20) {
                changed += try await request(Receipt.self,body:JSONEncoder().encode(batch)).changed
                batch = []; size = 0
            }
            batch.append(row)
            size += length+2
        }
        if !batch.isEmpty {
            changed += try await request(Receipt.self,body:JSONEncoder().encode(batch)).changed
            remote = try await list()
        }
        let confirmed = Dictionary(uniqueKeysWithValues:remote.map { ($0.id,$0.digest) })
        let matched = local.filter { confirmed[$0.id] == $0.digest }
        var state = saved
        for row in matched { state[row.id] = row.digest }
        try JSONEncoder().encode(state).write(to:checkpoint,options:.atomic)
        return Result(rows:remote,changed:changed,conflicts:local.count-matched.count)
    }
}

// The persisted game databases are the queue. Every run reconciles them with
// server digests, so the in-memory schedule can safely disappear on app exit.
struct CloudUploadPlan {
    private(set) var online:Bool?
    private var due = Date.distantPast
    private var failures = 0
    mutating func network(_ available:Bool, now:Date = Date()) {
        guard available != online else { return }
        online = available
        if available { failures = 0; due = now }
    }
    mutating func changed(now:Date = Date()) {
        if failures == 0 { due = min(due,now.addingTimeInterval(4)) }
    }
    func ready(enabled:Bool,busy:Bool,now:Date = Date()) -> Bool {
        enabled && !busy && online == true && now >= due
    }
    mutating func begin(now:Date = Date()) {
        due = now.addingTimeInterval(300)
    }
    mutating func finish(success:Bool,now:Date = Date()) {
        if success { failures = 0; return }
        failures = min(failures+1,3)
        due = min(due,now.addingTimeInterval([30.0,90.0,300.0][failures-1]))
    }
}
