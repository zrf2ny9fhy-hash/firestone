#if DEBUG
import AVFoundation
import AppKit

enum StreamFrameExport {
    static func write(_ source: URL, before action: Double, to directory: URL) throws {
        guard source.isFileURL, directory.isFileURL, action.isFinite, action > 0.8 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let generator = AVAssetImageGenerator(asset:AVURLAsset(url:source))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:1280,height:720)
        generator.requestedTimeToleranceBefore = CMTime(seconds:0.07,preferredTimescale:600)
        generator.requestedTimeToleranceAfter = .zero
        let key = UUID().uuidString
        var files = [URL](), times = [Int]()
        let start = Int(action*1000)
        do {
            for delta in [0.75,0.45,0.15] {
                try AITraining.checkScene()
                var actual = CMTime.invalid
                let image = try generator.copyCGImage(at:CMTime(seconds:action-delta,preferredTimescale:600),
                                                       actualTime:&actual)
                guard actual.seconds.isFinite else { throw CocoaError(.fileReadCorruptFile) }
                let ms = Int(actual.seconds*1000)
                guard ms >= 0, (ms < start), (ms > (times.last ?? -1)),
                      let data = NSBitmapImageRep(cgImage:image).representation(using:.jpeg,properties:[.compressionFactor:0.88])
                else { throw CocoaError(.fileReadCorruptFile) }
                let name = String(format:"firestone-%@-%02d.jpg",key,files.count)
                let url = directory.appendingPathComponent(name)
                try data.write(to:url,options:.withoutOverwriting)
                files.append(url)
                times.append(ms)
            }
            let row: [String:Any] = ["frames":files.map(\.lastPathComponent),"frame_ms":times,"action_ms":start,
                                     "creator":"","game":"","source":"","build":"","rights_ref":"","split":"",
                                     "legal":[],"target":NSNull(),"reviewed":false,
                                     "view":"unknown","outcome_confirmed":false]
            let line = try JSONSerialization.data(withJSONObject:row,options:.sortedKeys)
            try (line+Data([10])).write(to:directory.appendingPathComponent("review-"+key+".jsonl"),
                                      options:.withoutOverwriting)
        } catch {
            for url in files { try? FileManager.default.removeItem(at:url) }
            throw error
        }
    }
}
#endif
