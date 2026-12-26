import Foundation

enum PublicFeed {
    static func read<T:Decodable>(_ url:String, as:T.Type) async throws -> T {
        guard let target = URL(string:url), target.scheme == "https" else { throw URLError(.badURL) }
        let (bytes,response) = try await URLSession.shared.data(for:URLRequest(url:target,timeoutInterval:18))
        guard (response as? HTTPURLResponse)?.statusCode == 200, bytes.count <= 16_000_000 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self,from:bytes)
    }
}

struct BrawlFeed:Decodable {
    struct Info:Decodable { let scenarioId:Int; let name:String; let startDate:String }
    struct Stat:Decodable {
        let playerClass:String
        let matches:Int
        let wins:Int
        let decklist:String?
        let bestDecks:[Stat]?
        var heroClass:String { refClassLabel(playerClass.replacingOccurrences(of:"_",with:"").replacingOccurrences(of:" ",with:"")) }
        var winrate:Double { matches > 0 ? 100*Double(wins)/Double(matches) : 0 }
        var winrateLabel:String { String(format:"胜率 %.1f%%",winrate) }
        var gamesLabel:String { "\(matches) 场对局" }
        var deckCode:String? { decklist ?? bestDecks?.compactMap(\.decklist).first }
        var valid:Bool { matches > 0 && (0...matches).contains(wins) }
    }
    let info:Info
    let stats:[Stat]
}

@MainActor final class TavernBrawlMetaBackend:ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var error:String?
    @Published private(set) var overview:BrawlFeed?
    @Published private(set) var details:BrawlFeed?
    var entries:[BrawlFeed.Stat] { overview?.stats.filter(\.valid).sorted { $0.winrate > $1.winrate } ?? [] }
    var startedLabel:String {
        guard let info = overview?.info else { return "本周的乱斗模式" }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        let date = parser.date(from:info.startDate)?.formatted(.dateTime.month().day().locale(Locale(identifier:"zh_CN"))) ?? String(info.startDate.prefix(10))
        return "本周的乱斗模式是   \(info.name)（开始于 \(date)）"
    }
    func loadIfNeeded() async {
        guard FirestoneAccess.brawl.enabled else { error = "原版乱斗接口未申请授权，保持关闭。可在回放页查看本机对局。"; return }
        guard !isLoading else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let base = "https://static.zerotoheroes.com/api/tavern-brawl/"
            let current = try await PublicFeed.read(base+"tavern-brawl-stats-2.gz.json",as:BrawlFeed.self)
            overview = current
            if details?.info.scenarioId != current.info.scenarioId { details = nil }
            let decks = try await PublicFeed.read(base+"tavern-brawl-stats-detailed.gz.json",as:BrawlFeed.self)
            guard current.info.scenarioId == decks.info.scenarioId else { throw URLError(.cannotParseResponse) }
            details = decks
        } catch { self.error = "乱斗数据未能完整刷新，请重试。" }
    }
}
