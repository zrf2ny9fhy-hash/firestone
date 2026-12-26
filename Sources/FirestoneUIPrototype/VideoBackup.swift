import Foundation

// Video is available only in builds signed for a configured regional server.
// Recording, private sync and training consent have independent lifetimes.
@MainActor final class VideoBackup:ObservableObject {
    static let shared = VideoBackup()
    @Published private(set) var status = ""
    @Published private(set) var busy = false
    private let defaults = UserDefaults.standard
    private var nextCheck = Date.distantPast
    private var generation = 0
    private func key(_ user:PlayerSession,_ suffix:String) -> String { "movie."+user.id+"."+suffix }
    func enabled(_ user:PlayerSession) -> Bool { PlayerService.videoAvailable && defaults.double(forKey:key(user,"from")) > 0 }
    func training(_ user:PlayerSession) -> Bool { enabled(user) && defaults.double(forKey:key(user,"ai")) > 0 }
    func enable(_ user:PlayerSession,training:Bool) {
        guard PlayerService.videoAvailable else { return }
        generation += 1
        let now = Date().timeIntervalSince1970
        if !enabled(user) { defaults.set(now,forKey:key(user,"from")) }
        defaults.set(training ? now : 0,forKey:key(user,"ai"))
        status = "从下一局开始备份"
        nextCheck = .distantPast
    }
    func pause(_ user:PlayerSession) {
        generation += 1
        defaults.removeObject(forKey:key(user,"from"))
        defaults.removeObject(forKey:key(user,"ai"))
        status = "已暂停视频上传"
    }
    struct Offset:Decodable { let offset:Int }
    private func request(_ user:PlayerSession,_ method:String,_ path:String,_ data:Data? = nil) async throws -> Int {
        guard let origin = PlayerService.regional,PlayerService.videoAvailable,
              let url = URL(string:origin.absoluteString+"/api/v1/videos/"+path) else { throw CloudFailure.unbound }
        var req = URLRequest(url:url)
        req.httpMethod = method
        req.setValue("Bearer "+user.token,forHTTPHeaderField:"Authorization")
        req.setValue("application/octet-stream",forHTTPHeaderField:"Content-Type")
        req.httpBody = data
        let (bytes,response) = try await session.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CloudFailure.service }
        return try JSONDecoder().decode(Offset.self,from:bytes).offset
    }
    private lazy var session = URLSession(configuration:.ephemeral,delegate:CloudRedirectPolicy(),delegateQueue:nil)
    func revoke(_ user:PlayerSession) async {
        guard !busy else { return }
        generation += 1
        defaults.removeObject(forKey:key(user,"ai"))
        busy = true
        defer { busy = false }
        do {
            _ = try await request(user,"DELETE","training")
            status = "已撤回服务器视频训练许可"
        } catch { status = "服务器未确认撤回，请联网重试" }
    }
    func check(_ cloud:CloudHistory) {
        guard PlayerService.videoAvailable,!busy,cloud.autoSync,let user = cloud.player,enabled(user),
              Date() >= nextCheck else { return }
        nextCheck = Date().addingTimeInterval(60)
        MatchRecording.shared.refresh()
        let files = MatchRecording.shared.files
        let start = defaults.double(forKey:key(user,"from")), ai = defaults.double(forKey:key(user,"ai"))
        let ticket = generation
        busy = true
        Task {
            defer { busy = false }
            do {
                for file in files {
                    guard ticket==generation,cloud.autoSync,cloud.player?.token==user.token else { return }
                    let parts = file.deletingPathExtension().lastPathComponent.split(separator:"-")
                    guard parts.count==3,let stamp = Double(parts[0]),stamp>=start,
                          parts[2].count==64, parts[2].allSatisfy({ $0.isHexDigit }) else { continue }
                    let id = CloudRow.hash(file.lastPathComponent)
                    let done = key(user,id)
                    if defaults.bool(forKey:done) { continue }
                    let handle = try FileHandle(forReadingFrom:file)
                    defer { try? handle.close() }
                    let size = Int(try handle.seekToEnd())
                    let path = id+"?size=\(size)&ai=\(ai>0 && stamp>=ai ? 1:0)"
                    var offset = try await request(user,"GET",path)
                    guard (0...size).contains(offset) else { throw CloudFailure.invalid }
                    try handle.seek(toOffset:UInt64(offset))
                    while offset<size {
                        guard ticket==generation,cloud.autoSync,cloud.player?.token==user.token else { return }
                        guard let bytes = try handle.read(upToCount:4*1024*1024),!bytes.isEmpty else { throw CloudFailure.local }
                        let saved = try await request(user,"PUT",path+"&offset=\(offset)",bytes)
                        guard saved==offset+bytes.count else { throw CloudFailure.invalid }
                        offset = saved
                        status = "录像已上传 \(offset*100/size)%"
                    }
                    defaults.set(true,forKey:done)
                    status = "录像已备份"
                }
            } catch { status = "视频已保留，稍后自动续传" }
        }
    }
}
