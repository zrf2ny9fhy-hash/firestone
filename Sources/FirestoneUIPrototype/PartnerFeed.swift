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

    func fetch() async throws -> [Article] {
        let options = URLSessionConfiguration.ephemeral
        options.httpShouldSetCookies = false
        options.httpCookieStorage = nil
        options.urlCredentialStorage = nil
        options.urlCache = nil
        options.timeoutIntervalForRequest = 10
        options.timeoutIntervalForResource = 18
        let session = URLSession(configuration:options,delegate:CloudRedirectPolicy(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == url,
              response.expectedContentLength <= Self.limit else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        try Task.checkCancellation()
        return try parse(data)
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
              let url = URL(string:link), url.scheme == "https", url.host == host,
              url.port == nil, url.user == nil, url.password == nil, seen.insert(url).inserted else { return }
        entries.append(.init(id:url,title:title,date:date.date(from:value("pubDate")),
                             deck:PartnerDeck.extract(value("description"))))
    }
}
