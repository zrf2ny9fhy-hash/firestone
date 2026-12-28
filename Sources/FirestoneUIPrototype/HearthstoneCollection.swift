import Foundation
import Darwin

/// Read the user's last offline snapshot. Nothing from this file is written to
/// the account-progress store, analytics, exports or deck provider requests.
enum HearthstoneCollection {
    static var directory:URL {
        if CommandLine.arguments.contains("--integration-check") || CommandLine.arguments.contains("--backend-self-test") {
            return ReferenceLibraryCache.directoryURL.appendingPathComponent("Offline")
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/Blizzard/Hearthstone/Cache/Offline",isDirectory:true)
    }
    struct Stamp:Equatable {
        let url:URL
        let date:Date
        let size:Int
        var region:String {
            let suffix = url.deletingPathExtension().lastPathComponent.components(separatedBy:"_REGION_").last
            return ["CN":"国服","US":"美服","EU":"欧服","KR":"亚服","AP":"亚服"][suffix ?? ""] ?? "本机"
        }
    }
    struct Snapshot {
        let stamp:Stamp
        let collection:RecommendationCollection
        let multiple:Bool
    }
    enum Failure:Error { case malformed, unsupported, changing }
    static let limit = 16 * 1024 * 1024
    private static func stamp(_ url:URL) throws -> Stamp? {
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let date = info.contentModificationDate, let size = info.fileSize else { return nil }
        return Stamp(url:url,date:date,size:size)
    }
    static func candidates(_ directory:URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath:directory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        return files.filter { $0.lastPathComponent.hasPrefix("offlineData_") && $0.pathExtension == "cache" }
    }
    static func read(directory:URL,previous:Snapshot? = nil) throws -> Snapshot? {
        let stamps = try candidates(directory).compactMap { try stamp($0) }
        // Never merge different accounts or use an older account if the newest file is incomplete.
        guard let newest = stamps.max(by:{ $0.date < $1.date }) else { return nil }
        guard stamps.filter({ $0.date == newest.date }).count == 1 else { throw Failure.changing }
        if let previous, previous.stamp == newest, previous.multiple == (stamps.count > 1) { return previous }
        guard newest.size > 0, newest.size <= limit else { throw Failure.malformed }
        let fd = open(newest.url.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Failure.changing }
        let file = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? file.close() }
        guard let bytes = try file.read(upToCount:limit+1), bytes.count == newest.size,
              try stamp(URL(fileURLWithPath:newest.url.path)) == newest else { throw Failure.changing }
        return try Snapshot(stamp:newest,collection:decode(bytes),multiple:stamps.count > 1)
    }

    static func decode(_ data:Data) throws -> RecommendationCollection {
        guard data.count <= limit else { throw Failure.malformed }
        var file = Cursor(data)
        guard try file.integer() == 3 else { throw Failure.unsupported }
        _ = try file.integer() // next offline deck ID
        let fakeIDs = try file.integer()
        try file.skip(fakeIDs * 8)
        // Original/local deck lists, deck contents and favourite heroes.
        for _ in 0..<5 {
            let n = try file.integer()
            guard n <= 20000 else { throw Failure.malformed }
            for _ in 0..<n { _ = try file.block() }
        }
        try file.flag()
        _ = try file.block() // card backs
        try file.flag()
        var cards = try file.block()
        _ = try file.block() // coins
        try file.flag()
        _ = try file.block() // pets
        try file.flag()
        guard file.finished else { throw Failure.malformed }

        var totals = [String:Int](), unknown = 0, entries = 0
        let index = ZhCardIndex.shared
        while !cards.finished {
            let key = try cards.varint()
            guard key == 10 else { try cards.skipField(key); continue }
            entries += 1
            if entries % 256 == 0 { try Task.checkCancellation() }
            guard entries <= 100000 else { throw Failure.malformed }
            var stack = try cards.message()
            var asset:Int?, count:Int?
            while !stack.finished {
                let field = try stack.varint()
                switch field {
                case 10:
                    var definition = try stack.message()
                    while !definition.finished {
                        let tag = try definition.varint()
                        if tag == 8 { asset = try definition.varint() }
                        else { try definition.skipField(tag) } // all finishes count for deck building
                    }
                case 24: count = try stack.varint() // field 4 is NumSeen, not ownership
                default: try stack.skipField(field)
                }
            }
            guard let asset, asset > 0, let count, count <= 1000000 else { throw Failure.malformed }
            guard count > 0 else { continue }
            guard let id = index.ids[String(asset)] else { unknown += 1; continue }
            totals[id,default:0] += count
        }
        guard !totals.isEmpty else { throw Failure.malformed }
        return RecommendationCollection(copies:totals,ignored:unknown)
    }

    /// A bounded view of an existing data buffer. Nested fields do not copy payloads.
    private struct Cursor {
        let data:Data
        var offset:Int
        let end:Int
        var finished:Bool { offset == end }
        init(_ data:Data) { self.data = data; offset = data.startIndex; end = data.endIndex }
        private init(_ data:Data,_ start:Int,_ end:Int) { self.data = data; offset = start; self.end = end }
        mutating func skip(_ n:Int) throws {
            guard n >= 0, n <= end - offset else { throw Failure.malformed }
            offset += n
        }
        mutating func flag() throws {
            try skip(1)
            guard data[offset-1] <= 1 else { throw Failure.malformed }
        }
        mutating func integer() throws -> Int {
            let start = offset
            try skip(4)
            var n = 0
            for i in 0..<4 { n |= Int(data[start+i]) << (8*i) }
            return n
        }
        private mutating func slice(_ n:Int) throws -> Cursor {
            let start = offset
            try skip(n)
            return Cursor(data,start,offset)
        }
        mutating func block() throws -> Cursor { try slice(integer()) }
        mutating func message() throws -> Cursor { try slice(varint()) }
        mutating func varint() throws -> Int {
            var result = 0
            for shift in stride(from:0,through:56,by:7) {
                try skip(1)
                let b = data[offset-1]
                result |= Int(b & 127) << shift
                if b < 128 { return result }
            }
            throw Failure.malformed
        }
        mutating func skipField(_ key:Int) throws {
            guard key >= 8 else { throw Failure.malformed }
            switch key & 7 {
            case 0: _ = try varint()
            case 1: try skip(8)
            case 2: try skip(varint())
            case 5: try skip(4)
            default: throw Failure.malformed
            }
        }
    }
}

/// Observe both in-place writes and atomic replacement while the recommendations
/// view is mounted. No timer, game process access or continuous log reads.
final class CollectionObservation {
    private var sources = [DispatchSourceFileSystemObject]()
    init(directory:URL, changed:@escaping @Sendable ()->Void) {
        // Observe creation of the first snapshot and in-place changes on account switches.
        let root = FileManager.default.fileExists(atPath:directory.path) ? directory : directory.deletingLastPathComponent()
        let files = (try? HearthstoneCollection.candidates(directory)) ?? []
        for url in [root] + files.prefix(16) {
            let fd = open(url.path,O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { continue }
            let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,
                eventMask:[.write,.extend,.rename,.delete,.revoke],queue:.global(qos:.utility))
            watcher.setEventHandler(handler:changed)
            watcher.setCancelHandler { close(fd) }
            sources.append(watcher)
            watcher.resume()
        }
    }
    deinit { for watcher in sources { watcher.cancel() } }
}
