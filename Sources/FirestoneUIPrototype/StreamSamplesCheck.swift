import Foundation
import ImageIO

enum StreamSamplesCheck {
    private static func directoryCheck() -> Bool {
        let all = StreamSource.all
        guard all.filter({ !$0.event }).count == 13, all.filter(\.event).count == 1,
              Set(all.map(\.id)).count == all.count,
              Set(all.map(\.address)).count == all.count,
              all.allSatisfy({ StreamSource.resolve(URL(string:$0.address)) == $0 }),
              StreamSource.matching("郭凤荷").first?.id == "S02",
              StreamSource.matching(" KIMMY ").first?.id == "S09",
              StreamSource.matching("48699").first?.id == "S03",
              StreamSource.matching("赛事").map(\.id) == ["E01"],
              StreamSource.resolve(URL(string:"https://www.huya.com/clkimmy/?from=list"))?.id == "S09",
              StreamSource.resolve(URL(string:"https://www.huya.com/hyls1"))?.event == true,
              StreamSource.resolve(URL(string:"https://douyu.com/8834570?tag=demo"))?.id == "S01"
        else { return false }
        return ["https://www.huya.com/8834570","https://huya.com.example.org/139473",
                "https://www.huya.com/139473/video","https://www.huya.com/139473%2F",
                "https://www.huya.com/?room=139473","http://www.douyu.com/48699",
                "https://www.douyu.com/11111111111111"].allSatisfy { StreamSource.resolve(URL(string:$0)) == nil }
    }

    private static func suggestions() -> Bool {
        typealias Gold = StreamSuggestion.Gold
        let valid = ["0/1","1/1","9/10","11/10","60/30"]
        let invalid = ["","1","1/","/10","1/0","61/10","1/31","100/10","00/10","09/10",
                       "1/01","1/010","-1/10","+1/10"," 1/10","1/10\n","1 /10","1/1/0",
                       "１/10","1/١٠","1／10","1/1O"]
        guard valid.allSatisfy({ Gold.parse($0) != nil }),
              invalid.allSatisfy({ Gold.parse($0) == nil }) else { return false }

        func candidate(_ before:String, _ after:String, shop:Double = 0.01, board:Double = 0.01,
                       hand:Double = 0.01, power:Double = 0.01, upgrade:Double = 0.01) -> String? {
            let change = StreamSuggestion.Change(shop:shop,board:board,hand:hand,power:power,upgrade:upgrade)
            return StreamSuggestion.classify(before:Gold.parse(before),after:Gold.parse(after),change:change).action
        }
        guard candidate("3/10","0/10",shop:0.5,hand:0.5) == "购买",
              candidate("9/10","8/10",shop:0.5) == "刷新",
              candidate("10/10","11/10",board:0.5) == "出售" else { return false }
        let ambiguous = [
            candidate("","8/10",shop:0.5), candidate("9/10","?",shop:0.5),
            candidate("6/9","3/10",shop:0.5,hand:0.5),
            candidate("9/10","9/10"), candidate("9/10","9/10",shop:0.5),
            candidate("9/10","9/10",board:0.5), candidate("9/10","8/10"),
            candidate("9/10","6/10",shop:0.5), candidate("9/10","6/10",hand:0.5),
            candidate("9/10","7/10",shop:0.5,hand:0.5),
            candidate("9/10","8/10",shop:0.5,power:0.5),
            candidate("9/10","6/10",shop:0.5,hand:0.5,upgrade:0.5),
            candidate("9/10","6/10",shop:0.5,board:0.5,hand:0.5),
            candidate("9/10","8/10",shop:0.5,hand:0.5),
            candidate("9/10","10/10",board:0.5,hand:0.5)
        ]
        return ambiguous.allSatisfy { $0 == nil }
    }

    static func run() throws -> Bool {
        guard suggestions(), directoryCheck() else { return false }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory:true)
        try fm.createDirectory(at:root, withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:root) }
        func name(_ batch:Int, _ frame:Int) -> String {
            String(format:"firestone-%08d-1111-4111-8111-111111111111-%02d.jpg",batch,frame)
        }
        func file(_ batch:Int, _ frame:Int) -> URL { root.appendingPathComponent(name(batch,frame)) }
        func rejected<T>(_ attempt:() throws -> T) throws -> Bool {
            do { _ = try attempt(); return false } catch is StreamSamples.Problem { return true }
        }

        guard let ctx = CGContext(data:nil,width:32,height:18,bitsPerComponent:8,bytesPerRow:0,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return false }
        for i in 0...6 where i != 5 {
            ctx.setFillColor(red:CGFloat(i)/7,green:0.3,blue:0.6,alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:32,height:18))
            guard let image = ctx.makeImage(),
                  let out = CGImageDestinationCreateWithURL(file(1,i) as CFURL,"public.jpeg" as CFString,1,nil)
            else { return false }
            CGImageDestinationAddImage(out,image,nil)
            guard CGImageDestinationFinalize(out) else { return false }
        }
        let thumbnails = try (0...4).map { try Data(contentsOf:file(1,$0)) }
        guard try screening(thumbnails) else { return false }
        for i in 0...2 {
            try fm.copyItem(at:file(1,i+2),to:file(2,i+1))
            try fm.copyItem(at:file(1,i),to:file(3,i))
            try fm.copyItem(at:file(1,6),to:file(4,i))
        }
        try fm.createSymbolicLink(at:file(1,5),withDestinationURL:file(1,0))
        // Batch 2 has frame 05 but lacks 04. Neither batch may borrow the other's frames.
        try fm.copyItem(at:file(1,6),to:file(2,5))
        var set = try StreamSamples.open(root)
        guard set.frameCount == 16, set.clips.map(\.start) == [0,1,2,1,0,0],
              set.clips.map(\.following) == [name(1,3),name(1,4),nil,nil,nil,nil],
              set.clips.map(\.settled) == [name(1,4),nil,nil,nil,nil,nil] else { return false }
        let first = set.clips[0], next = set.clips[1], draft = set.clips[2]
        let other = set.clips[3], duplicate = set.clips[4], stalled = set.clips[5]
        let build = "37.2.258741", newer = "37.4.259999"
        func label(_ clip:StreamSamples.Clip, _ game:String, _ version:String) throws -> StreamSamples.Label {
            let hashes = try clip.frames.map { try set.preview($0).digest }
            return .init(game:game,build:version,action:"刷新",note:"仅供审核",confirmed:true,fingerprints:hashes)
        }
        set = try set.saving(.init(game:"M01",build:build,action:"出售"),for:draft)
        guard try rejected({ try set.export(build:build) }),
              try rejected({ try set.saving(label(first,first.batch,build),for:first) }) else { return false }
        set = try set.saving(label(first,"M01",build),for:first)
        guard set.suggested(next).game == "M01", set.suggested(next).build == build,
              try rejected({ try set.saving(label(next,"M02",build),for:next) }),
              try rejected({ try set.saving(label(other,"M01",newer),for:other) }) else { return false }
        set = try set.saving(label(next,"M01",build),for:next)
        // The overlapping first and next clips are legal in one game. Frame 2
        // appears in both and must flag both when reused by M02 in this build.
        set = try set.saving(label(other,"M02",build),for:other)
        let shared = try set.audit().summary(build)
        guard shared.blocked == 3, shared.games == 0, shared.counts.isEmpty,
              try rejected({ try set.export(build:build) }) else { return false }
        set = try set.saving(label(other,"M02",newer),for:other)
        set = try set.saving(label(duplicate,"M01",build),for:duplicate)
        let repeated = try set.audit().summary(build)
        guard repeated.blocked == 2, repeated.clean.map(\.index) == [1],
              try rejected({ try set.export(build:build) }), try set.export(build:newer).rows == 1 else { return false }
        set = try set.saving(label(duplicate,"M02",newer),for:duplicate)
        guard try set.audit().rows.allSatisfy({ $0.issue == nil }) else { return false }
        set = try set.saving(.init(skip:"重复动作"),for:duplicate)
        set = try set.saving(label(stalled,"M01",build),for:stalled)
        let audit = try set.audit()
        let summary = audit.summary(build)
        guard audit.drafts == [2], audit.skipped == [4], audit.pending.isEmpty,
              summary.blocked == 1, summary.games == 1, summary.counts == ["刷新":2],
              summary.clean.map(\.index) == [0,1], try rejected({ try set.export(build:build) }) else { return false }
        set = try set.saving(nil,for:stalled)
        set = try StreamSamples.open(root)
        guard set.label(draft)?.confirmed == false, set.label(duplicate)?.skip == "重复动作",
              try set.audit().pending == [5] else { return false }
        // Replacing a fifth frame alone must not invalidate an approved three-frame input.
        try Data(contentsOf:file(1,6)).write(to:file(1,4),options:.atomic)
        guard first.frames == [name(1,0),name(1,1),name(1,2)],
              set.label(first)?.fingerprints.count == 3 else { return false }
        for (version, game, clips) in [(build,"M01",[first,next]),(newer,"M02",[other])] {
            let result = try set.export(build:version)
            let rows = try Data(contentsOf:result.url).split(separator:10)
            guard result.rows == clips.count, result.games == 1, rows.count == clips.count else { return false }
            for (line,clip) in zip(rows,clips) {
                guard let row = try JSONSerialization.jsonObject(with:line) as? [String:Any],
                      row.count == 6, row["version"] as? Int == 1, row["reviewed"] as? Bool == true,
                      row["frames"] as? [String] == clip.frames, row["action"] as? String == "刷新",
                      row["build"] as? String == version, row["game"] as? String == game else { return false }
            }
        }
        let source = StreamSource.quick[0]
        let marker = StreamSamples.sourceFile(root,first.batch)
        try StreamSamples.writeSource(source,batch:first.batch,folder:root)
        guard try rejected({ try set.export(build:build) }) else { return false }
        let tagged = try StreamSamples.open(root)
        guard tagged.sources[first.batch] == source, tagged.sources[other.batch] == nil else { return false }
        let fileRows = try Data(contentsOf:tagged.export(build:build).url).split(separator:10)
        guard fileRows.count == 2 else { return false }
        for line in fileRows {
            guard let row = try JSONSerialization.jsonObject(with:line) as? [String:Any],row.count == 7,
                  row["sourceCode"] as? String == source.id else { return false }
        }
        try Data("{}".utf8).write(to:marker,options:.atomic)
        guard try rejected({ try StreamSamples.open(root) }) else { return false }
        try fm.removeItem(at:marker)
        guard try rejected({ try tagged.export(build:build) }) else { return false }
        // A hand-merged progress file must not report incompatible games as usable.
        let progress = root.appendingPathComponent(StreamSamples.stateFile)
        let original = try Data(contentsOf:progress)
        guard var state = try JSONSerialization.jsonObject(with:original) as? [String:Any],
              var entries = state["labels"] as? [String:[String:Any]] else { return false }
        entries[next.id]?["game"] = "different-game"
        state["labels"] = entries
        try JSONSerialization.data(withJSONObject:state).write(to:progress,options:.atomic)
        let merged = try StreamSamples.open(root)
        guard try merged.audit().summary(build).blocked == 2,
              try rejected({ try merged.export(build:build) }),
              try merged.export(build:newer).rows == 1 else { return false }
        try original.write(to:progress,options:.atomic)
        try Data(contentsOf:file(1,6)).write(to:file(1,0), options:.atomic)
        guard try set.audit().summary(build).blocked == 1,
              try rejected({ try set.export(build:build) }) else { return false }
        try fm.removeItem(at:file(1,0))
        set = try StreamSamples.open(root)
        let missing = try set.audit().summary(build)
        guard missing.blocked == 1, let bad = missing.rows.first(where:{ $0.issue != nil }),
              set.clips[bad.index] == first, try rejected({ try set.export(build:build) }) else { return false }
        let fourth = try Data(contentsOf:file(1,3))
        try fm.removeItem(at:file(1,3))
        let gap = try StreamSamples.open(root)
        guard let recovered = gap.clips.first(where:{ $0.id == first.id }),
              recovered.following == nil, recovered.settled == nil else { return false }
        try fourth.write(to:file(1,3),options:.withoutOverwriting)
        set = try set.saving(.init(skip:"无法确认"),for:set.clips[bad.index])
        return try StreamSamples.open(root).export(build:build).rows == 1
    }

    // Five distinct synthetic thumbnails below the Vision size threshold.
    private static func screening(_ images:[Data]) throws -> Bool {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:root) }
        func file(_ i:Int, batch:Int = 1) -> URL {
            root.appendingPathComponent(String(format:"firestone-%08d-1111-4111-8111-111111111111-%02d.jpg",batch,i))
        }
        func snapshot() throws -> [String:Data] {
            let files = try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
            return try Dictionary(uniqueKeysWithValues:files.map { ($0.lastPathComponent,try Data(contentsOf:$0)) })
        }
        for i in 0...7 { try images[i%5].write(to:file(i)) }
        for i in 0...2 { try images[i].write(to:file(i,batch:2)) }
        var data = try StreamSamples.open(root)
        let clips = data.clips
        guard clips.count == 7 else { return false }
        let batch = clips[0].batch
        let hashes = try clips[2].frames.map { try data.preview($0).digest }
        data = try data.saving(.init(action:"刷新"),for:clips[0])
        data = try data.saving(.init(skip:"重复动作"),for:clips[1])
        data = try data.saving(.init(game:"M01",build:"37.2.258741",action:"刷新",confirmed:true,
                                     fingerprints:hashes),for:clips[2])
        let before = try snapshot()
        let results = try StreamScreening.scan(data,batch:batch)
        guard results.keys.sorted() == [3,4,5], results.values.allSatisfy({ $0.hint.action == nil }),
              let result = results[3], try snapshot() == before,
              try StreamSamples.open(root).audit().pending == [3,4,5,6] else { return false }
        let pics:[StreamSamples.Preview?] = try (3...7).map { try data.preview(file($0).lastPathComponent) }
        var changed = pics
        changed[3] = pics[4]
        guard result.matches(pics), !result.matches(changed), StreamScreening.settled(pics) != nil else { return false }
        changed = pics
        changed[4] = pics[3]
        guard !result.matches(changed), StreamScreening.settled(changed) == nil else { return false }
        changed[4] = pics[0]
        guard StreamScreening.block(changed,saved:.init()) != nil else { return false }

        // A failed decode must keep frame 4's empty slot, never shift frame 5 into it.
        try Data([0]).write(to:file(6))
        let damaged = try snapshot()
        guard let broken = try StreamScreening.scan(data,batch:batch)[3] else { return false }
        changed = pics
        changed[3] = nil
        guard broken.matches(changed), !result.matches(changed),
              !broken.matches([pics[0],pics[1],pics[2],pics[4],nil]),
              StreamScreening.block(changed,saved:.init()) != nil,
              StreamScreening.settled(changed) == nil, broken.hint.action == nil,
              try snapshot() == damaged else { return false }
        return true
    }
}
