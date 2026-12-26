import Foundation
import Security

struct PlayerSession: Codable {
    let id: String
    let nickname: String
    let token: String
    let expires: Int
    var code: String?
    var pendingRotation: String?
    var offerAfterSaving: Bool?
    func shouldOfferUpload(owner:String?, automatic:Bool) -> Bool {
        !expired && !automatic && code == nil && (owner == nil || owner == id)
    }
    static func replacement() throws -> String {
        var bytes = [UInt8](repeating:0,count:32)
        guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes) == errSecSuccess else { throw CloudFailure.keychain }
        return "FS1-" + Data(bytes).base64EncodedString().replacingOccurrences(of:"+",with:"-")
            .replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
    }
    var api: CloudAPI {
        CloudAPI(connection:CloudConnection(endpoint:PlayerService.endpoint,token:token),owner:id)
    }
    var expired: Bool { TimeInterval(expires) <= Date().timeIntervalSince1970 }
    private static var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"com.firestone.ui-prototype.account.v1",
         kSecAttrAccount as String:PlayerService.regional?.host ?? "current"]
    }

    func store() throws {
        var attributes = Self.query
        let data = try JSONEncoder().encode(self)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        var status = SecItemAdd(attributes as CFDictionary,nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(Self.query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        }
        guard status == errSecSuccess else { throw CloudFailure.keychain }
    }

    static func load() throws -> Self? {
        var query = Self.query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary,&result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw CloudFailure.keychain }
        return try JSONDecoder().decode(Self.self,from:data)
    }

    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CloudFailure.keychain }
    }
}

enum PlayerService {
    // Only the signed distribution may choose a regional backend.
    static let regional:URL? = {
        guard let value = Bundle.main.object(forInfoDictionaryKey:"FirestoneBackendOrigin") as? String,
              let url = URL(string:value),url.scheme=="https",url.host != nil,url.path.isEmpty,
              url.user == nil,url.password == nil,url.port == nil,url.query == nil,url.fragment == nil,
              !value.hasSuffix("/") else { return nil }
        return url
    }()
    static var videoAvailable:Bool { regional != nil && Bundle.main.object(forInfoDictionaryKey:"FirestoneVideoEnabled") as? Bool == true }
    static let endpoint = regional?.absoluteString ?? "https://firestone-accounts.zrf2ny9fhy-6c0.workers.dev"
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 30
        return URLSession(configuration:config,delegate:CloudRedirectPolicy(),delegateQueue:nil)
    }()
    struct Receipt: Decodable { let ok: Bool }
    struct Replacement: Decodable { let code: String }

    static func call<T:Decodable>(_ type:T.Type, _ path:String, _ payload:[String:String],
                                   _ current:PlayerSession? = nil) async throws -> T {
        var req = URLRequest(url:URL(string:endpoint+"/api/v1/account/"+path)!)
        req.httpMethod = "POST"
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if let current { req.setValue("Bearer "+current.token,forHTTPHeaderField:"Authorization") }
        req.httpBody = try JSONEncoder().encode(payload)
        let (data,response) = try await session.data(for:req)
        guard let http = response as? HTTPURLResponse else { throw CloudFailure.service }
        switch http.statusCode {
        case 200: return try JSONDecoder().decode(type,from:data)
        case 401: throw CloudFailure.login
        case 429: throw CloudFailure.limit
        case 400: throw CloudFailure.nickname
        default: throw CloudFailure.service
        }
    }
}

struct AccountBinding {
    let defaults: UserDefaults
    init(_ defaults:UserDefaults = .standard) { self.defaults = defaults }
    private let key = "cloud.v2.localHistoryOwner"
    var owner: String? { defaults.string(forKey:key) }
    func claim(_ id:String) throws {
        guard owner == nil || owner == id else { throw CloudFailure.differentOwner }
        defaults.set(id,forKey:key)
    }
    func release(_ id:String) {
        if owner == id { defaults.removeObject(forKey:key) }
    }
}

// Record provenance before writing a restored game. A crash may omit a contribution,
// but must never turn a downloaded game into a new sample for the community.
@MainActor enum CloudRestore {
    private static var file:URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("restored-ids.json") }
    static func excluded() throws -> Set<String> {
        guard FileManager.default.fileExists(atPath:file.path) else { return [] }
        return try JSONDecoder().decode(Set<String>.self,from:Data(contentsOf:file))
    }
    private static func mark(_ id:String) throws {
        var ids = try excluded()
        if ids.insert(id).inserted { try JSONEncoder().encode(ids).write(to:file,options:.atomic) }
    }
    static func insert(_ row:CloudRow,_ data:Data) throws -> Bool {
        let decoder = JSONDecoder()
        func verify(_ key:String) throws {
            guard !key.isEmpty, CloudRow.hash(row.kind+":"+key) == row.id,
                  CloudRow.hash(String(decoding:data,as:UTF8.self)) == row.digest else { throw CloudFailure.invalid }
        }
        switch row.kind {
        case "constructed":
            var game = try decoder.decode(LocalGame.self,from:data)
            try verify(game.id)
            game.opponentLabel = nil
            let db = TrackerStatDatabase.shared
            guard !db.hasGame(game.id) else { return false }
            try mark(row.id)
            guard db.persist(game) else { throw CloudFailure.local }
        case "bg":
            let game = try decoder.decode(BGGame.self,from:data)
            try verify(game.id)
            guard game.ended, game.hasResult, game.mode.hasPrefix("GT_BATTLEGROUNDS") else { throw CloudFailure.invalid }
            let store = BGStore.shared
            let keys = Set([game.id]+(game.segments ?? []))
            guard !store.games.contains(where:{ keys.contains($0.id) || !keys.isDisjoint(with:$0.segments ?? []) }),
                  store.live.map({ !keys.contains($0.game.id) }) ?? true else { return false }
            try mark(row.id)
            store.record(game)
            guard store.games.contains(where:{ $0.id == game.id }) else { throw CloudFailure.local }
        case "arena":
            let run = try decoder.decode(DraftRun.self,from:data)
            try verify(run.id)
            guard !run.games.isEmpty else { throw CloudFailure.invalid }
            let store = ArenaStore.shared
            guard !store.book.runs.contains(where:{ $0.id == run.id }) else { return false }
            try mark(row.id)
            try store.restore(run)
        default: throw CloudFailure.invalid
        }
        return true
    }
}
