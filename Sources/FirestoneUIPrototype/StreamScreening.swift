import Foundation

/// Local hints for the current batch only. Neither the previews nor the results
/// are written to the label file or training manifest.
enum StreamScreening {
    typealias Library = StreamSamples

    struct Result {
        let digests: [String?]
        let hint: StreamSuggestion

        func matches(_ pictures: [Library.Preview?]) -> Bool {
            digests == pictures.map { $0?.digest }
        }
    }

    static func block(_ pictures: [Library.Preview?], saved: Library.Label) -> String? {
        let inputs = pictures.prefix(3).compactMap { $0?.digest }
        guard inputs.count == 3 else { return "输入帧不完整，无法分析。" }
        guard pictures.count >= 4, let following = pictures[3] else {
            return "缺少同批后续图，可从原对局手动核对。"
        }
        guard !saved.approved || saved.fingerprints == inputs else { return "原图已变化，请重新核对标注。" }
        guard Set(inputs).count > 1, !inputs.contains(following.digest) else {
            return "画面重复，请检查停帧或原位操作。"
        }
        if pictures.count == 5, let fifth = pictures[4], inputs.contains(fifth.digest) {
            return "第 5 帧回到输入画面，请排除拖动或回放跳转。"
        }
        return nil
    }

    static func settled(_ pictures: [Library.Preview?]) -> Library.Preview? {
        guard pictures.count == 5, let fourth = pictures[3], let last = pictures[4],
              fourth.digest != last.digest else { return nil }
        return last
    }

    static func scan(_ data: Library, batch: String) throws -> [Int:Result] {
        var results = [Int:Result]()
        var cache = [String:Library.Preview]()
        for (index,clip) in data.clips.enumerated() {
            try Task.checkCancellation()
            guard clip.batch == batch, data.label(clip) == nil else { continue }
            results[index] = try autoreleasepool {
                let names = clip.frames + [clip.following,clip.settled].compactMap { $0 }
                // Drop obsolete frames before decoding. Keep failed slots in place.
                cache = cache.filter { names.contains($0.key) }
                for name in names where cache[name] == nil {
                    try Task.checkCancellation()
                    do { cache[name] = try data.preview(name) }
                    catch is CancellationError { throw CancellationError() }
                    catch { continue }
                }
                let pictures = names.map { cache[$0] }
                let hint: StreamSuggestion
                if let reason = block(pictures,saved:Library.Label()) {
                    hint = StreamSuggestion(action:nil,detail:reason,measurements:"")
                } else if let before = pictures[2], let after = pictures[3] {
                    do {
                        hint = try StreamSuggestion.analyze(before:before.image,after:after.image,
                                                            settled:settled(pictures)?.image)
                    } catch is CancellationError { throw CancellationError() }
                    catch {
                        hint = StreamSuggestion(action:nil,detail:"画面分析失败，请手动核对或跳过。",measurements:"")
                    }
                } else {
                    hint = StreamSuggestion(action:nil,detail:"输入帧不完整，无法分析。",measurements:"")
                }
                try Task.checkCancellation()
                return Result(digests:pictures.map { $0?.digest },hint:hint)
            }
        }
        return results
    }
}
