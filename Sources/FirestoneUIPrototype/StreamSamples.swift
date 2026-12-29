import Foundation
import ImageIO
import CryptoKit

/// Local review state is separate from trainer input. Only filenames found by
/// the scanner are used for reads. Never resolve a path supplied by a sidecar.
struct StreamSamples {
    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
    static let actions = ["购买","出售","打出","刷新","冻结","解冻","升级","移位","发现","技能"]
    static let skips = ["无法确认","重复动作","非本人视角","非招募阶段","遮挡或断帧","原位拖动或无动作","自动触发"]
    static let evidence = ["意图未知","根据结果推测","主播明确说明"]
    static let stateFile = "firestone-review-v1.json"

    struct Clip: Identifiable, Equatable {
        let batch: String
        let start: Int
        let frames: [String]
        let following: String?
        var id: String { frames[0] }
        var range: String { String(format: "%02d – %02d", start, start + 2) }
    }

    struct Label: Codable, Equatable {
        var game = ""
        var build = ""
        var action = ""
        var skip = ""
        var note = ""
        var basis = StreamSamples.evidence[0]
        var confirmed = false
        var fingerprints: [String] = []

        var approved: Bool {
            confirmed && skip.isEmpty && StreamSamples.actions.contains(action)
        }

        func validate(batch: String) throws {
            guard approved, fingerprints.count == 3 else { throw Problem("请选择动作并确认三张图都在该动作之前。") }
            guard game.range(of: #"^[A-Za-z0-9_-]{1,48}$"#, options:.regularExpression) != nil,
                  game.lowercased() != batch.lowercased() else {
                throw Problem("请输入匿名对局编号，如 M01。同一局的不同批次使用同一个编号。")
            }
            guard build.range(of: #"^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{4,10}$"#, options:.regularExpression) != nil else {
                throw Problem("请填写完整游戏构建号，如 37.2.258741。版本未知时可先存草稿。")
            }
            guard StreamSamples.evidence.contains(basis),
                  basis == StreamSamples.evidence[0] || !note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
            else { throw Problem("请记下推测依据或主播的解释，无法判断时选意图未知。") }
        }
    }

    struct Preview {
        let image: CGImage
        let digest: String
    }

    private struct State: Codable {
        var version = 1
        var labels: [String:Label] = [:]
    }

    private struct TrainingRow: Encodable {
        let version = 1
        let reviewed = true
        let game, build, action: String
        let frames: [String]
    }

    let folder: URL
    let clips: [Clip]
    let frameCount: Int
    private var state: State
    private var revision: Data?
    private var stateURL: URL { folder.appendingPathComponent(Self.stateFile) }
    func label(_ clip: Clip) -> Label? { state.labels[clip.id] }

    private static func local(_ file: URL, maxSize: Int) throws -> Data {
        let info = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, size > 0, size <= maxSize else {
            throw Problem("文件无效、过大或为符号链接，请核对 " + file.lastPathComponent)
        }
        return try Data(contentsOf:file)
    }

    private static func progress(_ url: URL) throws -> Data? {
        guard (try? FileManager.default.attributesOfItem(atPath:url.path)) != nil else { return nil }
        return try local(url,maxSize:32*1024*1024)
    }

    static func open(_ directory: URL) throws -> Self {
        let folder = directory.standardizedFileURL.resolvingSymlinksInPath()
        let names = try FileManager.default.contentsOfDirectory(atPath:folder.path)
        var groups: [String:[Int:String]] = [:]
        for name in names {
            try Task.checkCancellation()
            guard name.hasPrefix("firestone-"), name.hasSuffix(".jpg"), name.utf8.count == 53,
                  name.range(of:#"^firestone-[0-9a-fA-F-]{36}-[0-9]{2}\.jpg$"#,options:.regularExpression) != nil else { continue }
            let batch = String(name.dropFirst(10).prefix(36))
            guard UUID(uuidString:batch) != nil,
                  let index = Int(name.dropLast(4).suffix(2)) else { continue }
            let file = folder.appendingPathComponent(name)
            guard let info = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                  info.isRegularFile == true, info.isSymbolicLink == false else { continue }
            groups[batch,default:[:]][index] = name
        }
        var clips: [Clip] = []
        for batch in groups.keys.sorted() {
            guard let frames = groups[batch] else { continue }
            for start in frames.keys.sorted() {
                let names = (start...start+2).compactMap { frames[$0] }
                if names.count == 3 {
                    clips.append(Clip(batch:batch,start:start,frames:names,following:frames[start+3]))
                }
            }
        }
        guard !clips.isEmpty else { throw Problem("没有同批连续三帧。请选择包含 Firestone 采样 JPG 的文件夹。") }
        let raw = try progress(folder.appendingPathComponent(stateFile))
        var state = State()
        if let raw {
            guard let saved = try? JSONDecoder().decode(State.self,from:raw), saved.version == 1
            else { throw Problem("标注文件无法读取，已保留原文件。请检查 " + stateFile) }
            state = saved
        }
        return Self(folder:folder,clips:clips,frameCount:groups.values.reduce(0) { $0 + $1.count },
                    state:state,revision:raw)
    }

    func preview(_ name: String) throws -> Preview {
        try Task.checkCancellation()
        let data = try Self.local(folder.appendingPathComponent(name),maxSize:24*1024*1024)
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetType(source) as String? == "public.jpeg",
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, (1...3840).contains(w),
              let h = props[kCGImagePropertyPixelHeight] as? Int, (1...2160).contains(h),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceShouldCacheImmediately:true,
                kCGImageSourceThumbnailMaxPixelSize:1440] as CFDictionary),
              CGImageSourceGetStatusAtIndex(source,0) == .statusComplete
        else { throw Problem("图片损坏或尺寸不支持，请跳过 " + name) }
        return Preview(image:image,digest:Data(SHA256.hash(data:data)).base64EncodedString())
    }

    func suggested(_ clip: Clip) -> Label {
        if let saved = label(clip) { return saved }
        var next = Label()
        if let other = clips.first(where:{ $0.batch == clip.batch && label($0)?.approved == true }),
           let verified = label(other) {
            next.build = verified.build
            next.game = verified.game
        }
        return next
    }

    private func validateGrouping() throws {
        var batches: [String:String] = [:]
        var builds: [String:String] = [:]
        for clip in clips {
            guard let entry = label(clip), entry.approved else { continue }
            try entry.validate(batch:clip.batch)
            if let previous = batches[clip.batch], previous != entry.game {
                throw Problem("本批已有对局编号 " + previous + "。跨局片段请跳过，改组前请撤销该批原标注。")
            }
            if let previous = builds[entry.game], previous != entry.build {
                throw Problem("同一局不能使用两个游戏版本，请核对对局编号和构建号。")
            }
            batches[clip.batch] = entry.game
            builds[entry.game] = entry.build
        }
    }

    func saving(_ entry: Label?, for clip: Clip) throws -> Self {
        var next = self
        if let entry, entry.confirmed {
            try entry.validate(batch:clip.batch)
            try verify(clip,entry)
        }
        next.state.labels[clip.id] = entry
        try next.validateGrouping()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(next.state)
        guard data.count <= 32*1024*1024 else { throw Problem("标注文件过大，请另选一批。") }
        try ensureCurrent()
        try Task.checkCancellation()
        try data.write(to:stateURL,options:revision == nil ? .withoutOverwriting : .atomic)
        next.revision = data
        return next
    }

    private func ensureCurrent() throws {
        guard try Self.progress(stateURL) == revision else {
            throw Problem("标注文件在其他窗口已更改，请重新打开文件夹。")
        }
    }

    private func verify(_ clip: Clip, _ entry: Label) throws {
        for (name,digest) in zip(clip.frames,entry.fingerprints) {
            try Task.checkCancellation()
            let data = try Self.local(folder.appendingPathComponent(name),maxSize:24*1024*1024)
            guard Data(SHA256.hash(data:data)).base64EncodedString() == digest else {
                throw Problem("原图已变化，请重新审核 " + name)
            }
        }
    }

    struct Export {
        let url: URL
        let rows: Int
        let games: Int
    }

    func export(build: String) throws -> Export {
        try validateGrouping()
        try ensureCurrent()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = Data()
        var games = Set<String>()
        var fingerprints = Set<[String]>()
        for clip in clips {
            try Task.checkCancellation()
            guard let entry = label(clip), entry.approved, entry.build == build else { continue }
            try verify(clip,entry)
            guard fingerprints.insert(entry.fingerprints).inserted else {
                throw Problem("三帧内容重复，请将重复窗口标为跳过。批次 " + clip.batch.prefix(8) + " · " + clip.range)
            }
            let row = TrainingRow(game:entry.game,build:build,action:entry.action,frames:clip.frames)
            data.append(try encoder.encode(row))
            data.append(10)
            games.insert(entry.game)
        }
        guard !data.isEmpty else { throw Problem("所选版本没有已审核样本。") }
        let name = "clips-" + build + "-" + UUID().uuidString + ".jsonl"
        let url = folder.appendingPathComponent(name)
        try ensureCurrent()
        try Task.checkCancellation()
        try data.write(to:url,options:.withoutOverwriting)
        return Export(url:url,rows:fingerprints.count,games:games.count)
    }
}
