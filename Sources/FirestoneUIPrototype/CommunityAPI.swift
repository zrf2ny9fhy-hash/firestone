import Foundation
import Security

enum CommunityAPI {
    static let endpoint = URL(string:"https://firestone-community-stats.zrf2ny9fhy-6c0.workers.dev/v1/stats")!
    private static let session:URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 20
        return URLSession(configuration:config,delegate:CloudRedirectPolicy(),delegateQueue:nil)
    }()
    private static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"com.firestone.ui-prototype.community.v1",
         kSecAttrAccount as String:"contribution"]
    }
    static func secret(create:Bool) throws -> String {
        var q = query
        q[kSecReturnData as String] = true
        var result:CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&result)
        if status == errSecSuccess, let bytes = result as? Data, bytes.count == 64 {
            return String(decoding:bytes,as:UTF8.self)
        }
        guard create, status == errSecItemNotFound else { throw CloudFailure.keychain }
        var bytes = [UInt8](repeating:0,count:32)
        guard SecRandomCopyBytes(kSecRandomDefault,bytes.count,&bytes) == errSecSuccess else { throw CloudFailure.keychain }
        let token = bytes.map { String(format:"%02x",$0) }.joined()
        var item = query
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(item as CFDictionary,nil) == errSecSuccess else { throw CloudFailure.keychain }
        return token
    }
    static func forget() { SecItemDelete(query as CFDictionary) }
    static func read() async throws -> StatFrame {
        let (data,res) = try await session.data(from:endpoint)
        guard (res as? HTTPURLResponse)?.statusCode == 200, data.count < 12_000_000 else { throw CloudFailure.service }
        let frame = try JSONDecoder().decode(StatFrame.self,from:data)
        guard frame.valid() else { throw CloudFailure.invalid }
        return frame
    }
    static func write(_ rows:[String:[Int]]?,secret:String) async throws {
        var request = URLRequest(url:endpoint)
        request.httpMethod = rows == nil ? "DELETE" : "PUT"
        request.setValue("Bearer "+secret,forHTTPHeaderField:"Authorization")
        if let rows {
            let data = try JSONEncoder().encode(rows)
            guard data.count <= 500000, rows.count <= 8000 else { throw CloudFailure.invalid }
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody = data
        }
        try Task.checkCancellation()
        let (bytes,res) = try await session.data(for:request)
        guard (res as? HTTPURLResponse)?.statusCode == 200,
              try JSONDecoder().decode([String:Bool].self,from:bytes)["ok"] == true else { throw CloudFailure.service }
    }
}
