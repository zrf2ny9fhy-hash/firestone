import Foundation

enum PartnerFeed: String, CaseIterable {
    case reports = "www.vicioussyndicate.com"
    case decks = "hearthstone-decks.net"

    var title: String { self == .reports ? "Vicious Syndicate" : "Hearthstone-Decks" }
    var url: URL { URL(string:"https://\(rawValue)/feed/")! }
    static let limit = 512 * 1024

    struct Article: Identifiable {
        let id: URL
        let title: String
        let date: Date?
        let deck: PartnerDeck?
    }

    static let deckPosts = URL(string:"https://hearthstone-decks.net/wp-json/wp/v2/posts?per_page=36&_fields=link,date_gmt,title,content")!

    struct Snapshot {
        let articles:[Article]
        let source:URL
        let readAt:Date
        var fallback:Bool { source.host == PartnerFeed.decks.rawValue && source != PartnerFeed.deckPosts }
    }

    func fetch(read:(URL) async throws -> Data = PartnerFeed.download) async throws -> Snapshot {
        if self == .decks {
            do {
                let posts = try parsePosts(try await read(Self.deckPosts))
                try Task.checkCancellation()
                return Snapshot(articles:posts,source:Self.deckPosts,readAt:Date())
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
            }
        }
        let articles = try parse(try await read(url))
        return Snapshot(articles:articles,source:url,readAt:Date())
    }

    private struct Post:Decodable {
        struct Field:Decodable { let rendered:String }
        let title, content:Field
        let link, date_gmt:String
    }

    func parsePosts(_ data:Data) throws -> [Article] {
        guard self == .decks, data.count <= Self.limit else { throw URLError(.cannotParseResponse) }
        let posts = try JSONDecoder().decode([Post].self,from:data)
        let date = ISO8601DateFormatter()
        var seen = Set<URL>()
        var articles = [Article]()
        for post in posts.prefix(36) {
            try Task.checkCancellation()
            guard let url = Self.articleURL(post.link,host:rawValue), seen.insert(url).inserted,
                  !post.title.rendered.isEmpty, post.title.rendered.utf8.count <= 1024 else { continue }
            let title = ["&#8211;":"–","&#8217;":"’","&#039;":"'","&#038;":"&","&quot;":"\"","&amp;":"&"]
                .reduce(post.title.rendered) { $0.replacingOccurrences(of:$1.key,with:$1.value) }
            // Never render publisher HTML, execute scripts, or follow embedded image links.
            let deck = PartnerDeck.extract(post.content.rendered)
            articles.append(.init(id:url,title:title,date:date.date(from:post.date_gmt+"Z"),deck:deck))
        }
        guard articles.contains(where: { $0.deck != nil }) else { throw URLError(.cannotParseResponse) }
        return articles
    }

    static func articleURL(_ link:String,host:String) -> URL? {
        guard link.utf8.count < 2048, let url = URL(string:link), url.scheme == "https", url.host == host,
              url.port == nil, url.user == nil, url.password == nil else { return nil }
        return url
    }

    private static func download(_ url:URL) async throws -> Data {
        guard await !PartnerAccess.inGame else { throw CancellationError() }
        guard url == deckPosts || allCases.contains(where:{ $0.url == url }) else { throw URLError(.badURL) }
        let options = URLSessionConfiguration.ephemeral
        options.httpShouldSetCookies = false
        options.httpCookieStorage = nil
        options.urlCredentialStorage = nil
        options.urlCache = nil
        options.timeoutIntervalForRequest = 10
        options.timeoutIntervalForResource = 18
        let receiver = PartnerResponse(expected:url)
        let session = URLSession(configuration:options,delegate:receiver,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with:url)
        task.priority = URLSessionTask.lowPriority
        let chunks = AsyncThrowingStream<Data,Error> { continuation in
            receiver.stream = continuation
            task.resume()
        }
        var data = Data()
        for try await chunk in chunks {
            try Task.checkCancellation()
            data.append(chunk)
        }
        try Task.checkCancellation()
        return data
    }

    func parse(_ data:Data) throws -> [Article] {
        guard data.count <= Self.limit, !data.contains(0), String(data:data,encoding:.utf8) != nil,
              data.range(of:Data("<!DOCTYPE".utf8)) == nil, data.range(of:Data("<!ENTITY".utf8)) == nil
        else { throw URLError(.cannotParseResponse) }
        let parser = XMLParser(data:data)
        let reader = RSSReader(host:rawValue)
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil, !reader.entries.isEmpty else { throw URLError(.cannotParseResponse) }
        return reader.entries
    }
}

private final class RSSReader:NSObject, XMLParserDelegate {
    let host:String
    var entries = [PartnerFeed.Article]()
    private var seen = Set<URL>()
    private var path = [String]()
    private var fields = [String:String]()
    private let date = DateFormatter()
    init(host:String) {
        self.host = host
        date.locale = Locale(identifier:"en_US_POSIX")
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
    }
    func parser(_ parser:XMLParser, didStartElement elementName:String, namespaceURI:String?,
                qualifiedName qName:String?, attributes attributeDict:[String:String] = [:]) {
        path.append(elementName)
        if path.count > 24 { parser.abortParsing() }
        if path == ["rss","channel","item"] { fields.removeAll() }
    }
    func parser(_ parser:XMLParser, foundCDATA data:Data) {
        self.parser(parser,foundCharacters:String(decoding:data,as:UTF8.self))
    }
    func parser(_ parser:XMLParser, foundCharacters string:String) {
        guard path.count == 4, path[2] == "item", ["link","title","description","pubDate"].contains(path[3]) else { return }
        fields[path[3],default:""] += string
    }
    func parser(_ parser:XMLParser, didEndElement elementName:String, namespaceURI:String?, qualifiedName qName:String?) {
        defer { if !path.isEmpty { path.removeLast() } }
        guard path == ["rss","channel","item"], entries.count < 60 else { return }
        func value(_ key:String) -> String { (fields[key] ?? "").trimmingCharacters(in:.whitespacesAndNewlines) }
        let link = value("link")
        let title = value("title")
        guard !title.isEmpty, title.utf8.count < 1024, link.utf8.count < 2048,
              let url = PartnerFeed.articleURL(link,host:host), seen.insert(url).inserted else { return }
        entries.append(.init(id:url,title:title,date:date.date(from:value("pubDate")),
                             deck:PartnerDeck.extract(value("description"))))
    }
}

/// Only invoked from a user-opened sheet. No timer or subscriptions to the overlay.
@MainActor enum PartnerAccess {
    static func busy(_ scene:String) -> Bool {
        ["GAMEPLAY","GAMEPLAY_LOADING","LOADING"].contains(scene)
    }
    static var inGame:Bool { busy(LiveOverlay.shared.state.scene) }
    static let paused = "对局中暂停读取，回到大厅后可重试。"
    static var cache = [PartnerFeed:PartnerFeed.Snapshot]()
    static func recent(_ feed:PartnerFeed, now:Date = Date()) -> PartnerFeed.Snapshot? {
        guard let snapshot = cache[feed], (0..<300).contains(now.timeIntervalSince(snapshot.readAt)) else { return nil }
        return snapshot
    }
}

/// One task per session. URLSession serializes these callbacks on its delegate
/// queue. Bound the decoded payload before yielding chunks, even for gzip.
private final class PartnerResponse:NSObject,URLSessionDataDelegate,@unchecked Sendable {
    private let expected:URL
    private var remaining = PartnerFeed.limit
    var stream:AsyncThrowingStream<Data,Error>.Continuation?
    init(expected:URL) { self.expected = expected }
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,
                    completionHandler:@escaping (URLSession.ResponseDisposition)->Void) {
        guard response.url == expected, (response as? HTTPURLResponse)?.statusCode == 200,
              response.expectedContentLength <= remaining else {
            stream?.finish(throwing:URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data) {
        guard data.count <= remaining else {
            stream?.finish(throwing:URLError(.dataLengthExceedsMaximum))
            dataTask.cancel()
            return
        }
        remaining -= data.count
        stream?.yield(data)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        stream?.finish(throwing:error)
        stream = nil
    }
}
