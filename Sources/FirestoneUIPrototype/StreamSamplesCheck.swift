import Foundation
import ImageIO

enum StreamSamplesCheck {
    static func run() throws -> Bool {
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
        for i in 0...2 {
            try fm.copyItem(at:file(1,i+2),to:file(2,i+1))
            try fm.copyItem(at:file(1,i),to:file(3,i))
        }
        try fm.createSymbolicLink(at:file(1,5),withDestinationURL:file(1,0))
        var set = try StreamSamples.open(root)
        guard set.frameCount == 12, set.clips.map(\.start) == [0,1,2,1,0],
              set.clips[0].following == name(1,3), set.clips[2].following == nil else { return false }
        let first = set.clips[0], next = set.clips[1], draft = set.clips[2]
        let other = set.clips[3], duplicate = set.clips[4]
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
        set = try set.saving(label(other,"M02",newer),for:other)
        set = try set.saving(label(duplicate,"M01",build),for:duplicate)
        guard try rejected({ try set.export(build:build) }) else { return false }
        set = try set.saving(.init(skip:"重复动作"),for:duplicate)
        set = try StreamSamples.open(root)
        guard set.label(draft)?.confirmed == false, set.label(duplicate)?.skip == "重复动作" else { return false }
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
        try Data(contentsOf:file(1,6)).write(to:file(1,0), options:.atomic)
        return try rejected { try set.export(build:build) }
    }
}
