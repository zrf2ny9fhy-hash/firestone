import Foundation

/// Shares concurrent reads of the same aggregate. Never send user identifiers,
/// cookies, credentials, the deck code or any personal match record.
actor FirestoneFeed {
    static let shared = FirestoneFeed()
    private var pending = [URL:Task<(Data,URLResponse),Error>]()
    private var retryAfter = [URL:Date]()
    private let session:URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.httpMaximumConnectionsPerHost = 2
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 30
        session = URLSession(configuration:config)
    }
    func read(_ url:URL, force:Bool = false) async throws -> (Data,URLResponse) {
        try Task.checkCancellation()
        guard url.host == "static.zerotoheroes.com", url.path.hasPrefix("/api/"), FirestoneAccess.permits(url)
        else { throw URLError(.noPermissionsToReadFile) }
        if let task = pending[url] { return try await task.value }
        if !force, let retry = retryAfter[url], retry > Date() { throw URLError(.resourceUnavailable) }
        let task = Task.detached(priority:.utility) { [session] in
            let (data,response) = try await session.data(from:url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url == url, !data.isEmpty, data.count <= 32*1024*1024
            else { throw URLError(.badServerResponse) }
            return (data,response)
        }
        pending[url] = task
        defer { pending[url] = nil }
        do {
            let result = try await task.value
            retryAfter[url] = nil
            return result
        } catch {
            retryAfter[url] = Date().addingTimeInterval(60)
            throw error
        }
    }

    // Allow for delayed hourly snapshots, never indefinitely reuse a prior patch.
    static func recent(_ date:Date, now:Date = Date()) -> Bool {
        (-300...172800).contains(now.timeIntervalSince(date))
    }
    static func recent(_ stamp:String) -> Bool {
        let iso = ISO8601DateFormatter()
        iso.formatOptions.insert(.withFractionalSeconds)
        guard let date = iso.date(from:stamp) ?? ISO8601DateFormatter().date(from:stamp) else { return false }
        return recent(date)
    }
}
