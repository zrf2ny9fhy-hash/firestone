import Foundation

struct StreamFeed:Decodable {
    let streams:[LiveStreamRow]
    var live:[LiveStreamRow] {
        var seen = Set<String>()
        return streams.filter { $0.type == "live" && $0.link != nil && seen.insert($0.user_id).inserted }
    }
}
struct LiveStreamRow:Identifiable,Decodable {
    let id,user_id,user_login,user_name,title,type,language:String
    let playerRank,playerCardId,opponentCardId:String?
    let viewer_count:Int
    var link:URL? {
        guard user_login.range(of:"^[a-zA-Z0-9_]{1,32}$",options:.regularExpression) != nil else { return nil }
        return URL(string:"https://www.twitch.tv/"+user_login)
    }
    var streamer:String { user_name }
    var flag:String { language.uppercased() }
    var viewers:Int { viewer_count }
    var rating:String { playerRank?.replacingOccurrences(of:"legend-",with:"") ?? "–" }
    private func hero(_ id:String?) -> String? {
        guard let id, id.hasPrefix("HERO_"), let n = Int(id.dropFirst(5).prefix(2)), (1...11).contains(n) else { return nil }
        return ["Warrior","Shaman","Rogue","Paladin","Hunter","Druid","Warlock","Mage","Priest","Demon Hunter","Death Knight"][n-1]
    }
    var leftClass:String { hero(playerCardId) ?? "" }
    var rightClass:String? { hero(opponentCardId) }
}

@MainActor final class StreamsBackend:ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var streams:[LiveStreamRow] = []
    @Published private(set) var error:String?
    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let result = try await PublicFeed.read("https://omqtnjt75toehuhll2ybdnfmd40jlelu.lambda-url.us-west-2.on.aws/",as:StreamFeed.self)
            streams = result.live
        } catch {
            streams = []
            self.error = "无法读取直播列表，请重试。"
        }
    }
}
