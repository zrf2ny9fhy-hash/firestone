import Foundation
import ImageIO
import CryptoKit

/// Local review state is separate from trainer input. Only filenames found by
/// the scanner or reconstructed from validated batch and frame numbers are read.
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
        let settled: String?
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
        let sourceCode: String?
    }

    // Store only the stable directory code. No host name, account or URL query.
    private struct SourceNote: Codable {
        let version: Int
        let code: String
    }

    static func sourceFile(_ folder: URL, _ batch: String) -> URL {
        folder.appendingPathComponent("firestone-source-" + batch + ".json")
    }

    static func writeSource(_ source: StreamSource?, batch: String, folder: URL) throws {
        guard let source else { return }
        guard UUID(uuidString:batch) != nil else { throw Problem("无效采样批次") }
        try JSONEncoder().encode(SourceNote(version:1,code:source.id))
            .write(to:sourceFile(folder,batch),options:.withoutOverwriting)
    }

    private static func readSource(_ folder: URL,_ batch: String) throws -> StreamSource? {
        guard UUID(uuidString:batch) != nil else { throw Problem("无效采样批次") }
        let url = sourceFile(folder,batch)
        guard (try? FileManager.default.attributesOfItem(atPath:url.path)) != nil else { return nil }
        let data = try local(url,maxSize:512)
        guard let tag = try? JSONDecoder().decode(SourceNote.self,from:data),
              tag.version == 1, let source = StreamSource.all.first(where:{ $0.id == tag.code }) else {
            throw Problem("批次来源编号无效，请核对 " + url.lastPathComponent)
        }
        return source
    }

    let folder: URL
    let clips: [Clip]
    let frameCount: Int
    let sources: [String:StreamSource]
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
        let raw = try progress(folder.appendingPathComponent(stateFile))
        var state = State()
        if let raw {
            guard let saved = try? JSONDecoder().decode(State.self,from:raw), saved.version == 1
            else { throw Problem("标注文件无法读取，已保留原文件。请检查 " + stateFile) }
            state = saved
        }
        func parse(_ name: String) -> (String,Int)? {
            guard name.hasPrefix("firestone-"), name.hasSuffix(".jpg"), name.utf8.count == 53,
                  name.range(of:#"^firestone-[0-9a-fA-F-]{36}-[0-9]{2}\.jpg$"#,options:.regularExpression) != nil else { return nil }
            let batch = String(name.dropFirst(10).prefix(36))
            guard UUID(uuidString:batch) != nil, let index = Int(name.dropLast(4).suffix(2)) else { return nil }
            return (batch,index)
        }
        var groups: [String:[Int:String]] = [:]
        for name in names {
            try Task.checkCancellation()
            guard let (batch,index) = parse(name) else { continue }
            let file = folder.appendingPathComponent(name)
            guard let info = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                  info.isRegularFile == true, info.isSymbolicLink == false else { continue }
            groups[batch,default:[:]][index] = name
        }
        // Both audit images are optional and never part of the three training frames.
        func clip(_ batch: String, _ start: Int, _ inputs: [String]) -> Clip {
            let frames = groups[batch]
            let following = frames?[start+3]
            return Clip(batch:batch,start:start,frames:inputs,following:following,
                        settled:following == nil ? nil : frames?[start+4])
        }
        var clips: [Clip] = []
        for (batch,frames) in groups {
            for start in frames.keys {
                let names = (start...start+2).compactMap { frames[$0] }
                if names.count == 3 {
                    clips.append(clip(batch,start,names))
                }
            }
        }
        // A removed input must not silently turn a previously approved row into
        // a smaller, apparently clean dataset. Reconstruct only canonical names.
        let present = Set(clips.map(\.id))
        for (id,entry) in state.labels where entry.approved && !present.contains(id) {
            try Task.checkCancellation()
            guard let (batch,start) = parse(id), start <= 97 else { throw Problem("标注中有无效的样本编号。") }
            let expected = (start...start+2).map { String(format:"firestone-%@-%02d.jpg",batch,$0) }
            clips.append(clip(batch,start,expected))
        }
        clips.sort { $0.id < $1.id }
        guard !clips.isEmpty else { throw Problem("没有同批连续三帧。请选择包含 Firestone 采样 JPG 的文件夹。") }
        var sources = [String:StreamSource]()
        for batch in Set(clips.map(\.batch)) {
            try Task.checkCancellation()
            sources[batch] = try readSource(folder,batch)
        }
        return Self(folder:folder,clips:clips,frameCount:groups.values.reduce(0) { $0 + $1.count },sources:sources,
                    state:state,revision:raw)
    }

    func preview(_ name: String, maxPixels: Int = 1440) throws -> Preview {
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
                kCGImageSourceThumbnailMaxPixelSize:maxPixels] as CFDictionary),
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

    private func groupingIssues() throws -> [String:String] {
        var gamesByBatch = [String:Set<String>]()
        var buildsByGame = [String:Set<String>]()
        for clip in clips {
            try Task.checkCancellation()
            guard let entry = label(clip), entry.approved else { continue }
            gamesByBatch[clip.batch,default:[]].insert(entry.game)
            buildsByGame[entry.game,default:[]].insert(entry.build)
        }
        var conflicts = [String:String]()
        for clip in clips {
            guard let entry = label(clip), entry.approved else { continue }
            if gamesByBatch[clip.batch]?.count != 1 { conflicts[clip.id] = "同批多个局号" }
            else if buildsByGame[entry.game]?.count != 1 { conflicts[clip.id] = "同局多个版本" }
        }
        return conflicts
    }

    func saving(_ entry: Label?, for clip: Clip) throws -> Self {
        var next = self
        if let entry, entry.confirmed {
            try entry.validate(batch:clip.batch)
            try verify(clip,entry)
        }
        next.state.labels[clip.id] = entry
        if entry?.approved == true, let issue = try next.groupingIssues()[clip.id] {
            throw Problem(issue + "，请核对局号和构建号，跨局片段请跳过。")
        }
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

    struct AuditRow: Identifiable {
        var id: Int { index }
        let index: Int
        let game, build, action: String
        var issue: String?
    }

    struct Audit {
        let id = UUID()
        let rows: [AuditRow]
        let pending, drafts, skipped: [Int]

        struct Summary {
            let rows: [AuditRow]
            let clean: [AuditRow]
            let games: Int
            let counts: [String:Int]
            var blocked: Int { rows.count - clean.count }
        }

        func summary(_ build: String) -> Summary {
            let selected = rows.filter { $0.build == build }
            let valid = selected.filter { $0.issue == nil }
            return Summary(rows:selected,clean:valid,games:Set(valid.map(\.game)).count,
                           counts:Dictionary(grouping:valid,by:\.action).mapValues(\.count))
        }
    }

    /// Check the same three inputs used by the trainer. Index overlapping windows
    /// once per filename and keep only their digests, not the decoded pictures.
    func audit(only selected: String? = nil) throws -> Audit {
        try ensureCurrent()
        let conflicts = try groupingIssues()
        var rows: [AuditRow] = []
        var pending = [Int](), drafts = [Int](), skipped = [Int]()
        var hashes = [String:String]()
        var unreadable = Set<String>()
        struct FrameKey: Hashable { let build, hash: String }
        struct SequenceKey: Hashable { let build: String; let hashes: [String] }
        var owners = [FrameKey:String]()
        var shared = Set<FrameKey>()
        var sequences = [SequenceKey:Int]()
        func flag(_ i: Int, _ reason: String) {
            if rows[i].issue == nil { rows[i].issue = reason }
        }
        for (index,clip) in clips.enumerated() {
            try Task.checkCancellation()
            guard let entry = label(clip) else { pending.append(index); continue }
            if !entry.skip.isEmpty { skipped.append(index); continue }
            guard entry.approved else { drafts.append(index); continue }
            if let selected, selected != entry.build { continue }
            let n = rows.count
            rows.append(AuditRow(index:index,game:entry.game,build:entry.build,action:entry.action))
            if let issue = conflicts[clip.id] { flag(n,issue); continue }
            do { try entry.validate(batch:clip.batch) }
            catch { flag(n,"标注不完整"); continue }
            for (name,expected) in zip(clip.frames,entry.fingerprints) {
                if hashes[name] == nil && !unreadable.contains(name) {
                    do {
                        hashes[name] = try autoreleasepool { try preview(name,maxPixels:32).digest }
                    } catch is CancellationError { throw CancellationError() }
                    catch { unreadable.insert(name) }
                }
                guard let actual = hashes[name] else {
                    flag(n,"原图缺失或损坏 · " + name.dropLast(4).suffix(2)); break
                }
                if actual != expected {
                    flag(n,"原图已变化 · " + name.dropLast(4).suffix(2)); break
                }
            }
            guard rows[n].issue == nil else { continue }
            if Set(entry.fingerprints).count == 1 {
                flag(n,"连续三帧相同"); continue
            }
            let key = SequenceKey(build:entry.build,hashes:entry.fingerprints)
            if let prior = sequences[key] {
                flag(prior,"三帧重复")
                flag(n,"三帧重复")
            } else { sequences[key] = n }
            // Adjacent decisions in one game normally share frames. Sharing
            // between game IDs can leak an input across the evaluation split.
            for digest in entry.fingerprints {
                let frame = FrameKey(build:entry.build,hash:digest)
                if let prior = owners[frame] {
                    if prior != entry.game { shared.insert(frame) }
                } else { owners[frame] = entry.game }
            }
        }
        // Mark both sides, including earlier same-game neighbours.
        for i in rows.indices where !shared.isEmpty && rows[i].issue == nil {
            try Task.checkCancellation()
            guard let entry = label(clips[rows[i].index]) else { continue }
            if entry.fingerprints.contains(where:{ shared.contains(FrameKey(build:entry.build,hash:$0)) }) {
                flag(i,"跨局共用输入图")
            }
        }
        try ensureCurrent()
        return Audit(rows:rows,pending:pending,drafts:drafts,skipped:skipped)
    }

    func export(build: String) throws -> Export {
        let summary = try audit(only:build).summary(build)
        if let bad = summary.rows.first(where:{ $0.issue != nil }) {
            let clip = clips[bad.index]
            throw Problem((bad.issue ?? "样本异常") + "，请在样本库核对批次 " + clip.batch.prefix(8) + " · " + clip.range)
        }
        guard !summary.clean.isEmpty else { throw Problem("所选版本没有已审核样本。") }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = Data()
        var checked = Set<String>()
        var gameSources = [String:String]()
        for row in summary.clean {
            try Task.checkCancellation()
            let clip = clips[row.index], code = sources[clip.batch]?.id
            if checked.insert(clip.batch).inserted, try Self.readSource(folder,clip.batch) != sources[clip.batch] {
                throw Problem("房间来源已变化，请重新打开样本库核对。")
            }
            if let code {
                let key = row.game.lowercased()
                if let prior = gameSources[key], prior != code {
                    throw Problem("同一对局包含不同直播间，请按对局编号核对并只保留一个视角。")
                }
                gameSources[key] = code
            }
            let item = TrainingRow(game:row.game,build:build,action:row.action,frames:clip.frames,sourceCode:code)
            data.append(try encoder.encode(item))
            data.append(10)
        }
        let name = "clips-" + build + "-" + UUID().uuidString + ".jsonl"
        let url = folder.appendingPathComponent(name)
        try ensureCurrent()
        try Task.checkCancellation()
        try data.write(to:url,options:.withoutOverwriting)
        return Export(url:url,rows:summary.clean.count,games:summary.games)
    }
}
