import AppKit

/// Compare the interior of the illustration, away from the frame, mana
/// crystal and name ribbon. Never use an image alone to identify a card.
struct ArenaArtSample {
    private let rgb:[UInt8]
    private static let side = 8

    init?(_ image:CGImage, center:CGPoint, width:CGFloat) {
        let n = Self.side
        let rect = CGRect(x:center.x-width/2,y:center.y-width/2,width:width,height:width).integral
        guard width >= 20, CGRect(x:0,y:0,width:image.width,height:image.height).contains(rect),
              let crop = image.cropping(to:rect),
              let ctx = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,
                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),
              let pixels = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(crop,in:CGRect(x:0,y:0,width:n,height:n))
        var bytes = [UInt8]()
        for i in 0..<(n*n) { for channel in 0..<3 { bytes.append(pixels[4*i+channel]) } }
        guard let low = bytes.min(), let high = bytes.max(), high-low > 48 else { return nil }
        rgb = bytes
    }

    init?(face:CGImage) {
        let scale = CGFloat(face.width)/404
        guard abs(CGFloat(face.height)/scale-558) < 12 else { return nil }
        self.init(face,center:CGPoint(x:196*scale,y:162*scale),width:122*scale)
    }

    func distance(to other:Self) -> Double {
        var difference = 0
        for i in rgb.indices { difference += abs(Int(rgb[i])-Int(other.rgb[i])) }
        return Double(difference)/Double(rgb.count)
    }

    static func match(_ choices:[String:Self],frame:CGImage,x:CGFloat,ribbon:CGFloat,pitch:CGFloat) -> String? {
        let step = pitch*CGFloat(frame.width)
        let center = CGPoint(x:x*CGFloat(frame.width),y:ribbon*CGFloat(frame.height)-step*0.33)
        var scores = [String:Double]()
        for dy in [-0.035,0,0.035] {
            for dx in [-0.025,0,0.025] {
                let point = CGPoint(x:center.x+step*dx,y:center.y+step*dy)
                guard let patch = Self(frame,center:point,width:step*0.32) else { continue }
                for (id,sample) in choices {
                    scores[id] = min(scores[id] ?? .infinity,sample.distance(to:patch))
                }
            }
        }
        let sorted = scores.sorted { $0.value < $1.value }
        guard let best = sorted.first, best.value <= 20,
              sorted.count == 1 || sorted[1].value-best.value >= 8 else { return nil }
        return best.key
    }
}

/// Only request official faces for a very short text-derived shortlist.
/// Reuse the normal image cache. The OCR worker never waits for the CDN.
/// A late response only warms the cache, never updates a different offer.
final class ArenaDraftArt: @unchecked Sendable {
    private let lock = NSLock()
    private var samples = [String:ArenaArtSample]()
    private var pending = Set<String>()
    private var retry = [String:Date]()

    func resolve(_ ids:[String],frame:CGImage,x:CGFloat,ribbon:CGFloat,pitch:CGFloat) -> String? {
        guard (1...2).contains(ids.count) else { return nil }
        let available = lock.withLock {
            var found = [String:ArenaArtSample]()
            for id in ids {
                if let sample = samples[id] { found[id] = sample; continue }
                guard pending.count < 2, !pending.contains(id), (retry[id] ?? .distantPast) <= Date() else { continue }
                pending.insert(id)
                Task { @MainActor [weak self] in
                    var sample:ArenaArtSample?
                    if let url = OfficialArt.url(id,face:true), let face = await BGCardFaces.shared.load(url) {
                        sample = ArenaArtSample(face:face)
                    }
                    self?.finish(id,sample)
                }
            }
            return found
        }
        guard available.count == ids.count else { return nil }
        return ArenaArtSample.match(available,frame:frame,x:x,ribbon:ribbon,pitch:pitch)
    }

    private func finish(_ id:String,_ sample:ArenaArtSample?) {
        lock.withLock {
            pending.remove(id)
            samples[id] = sample
            retry[id] = sample == nil ? Date().addingTimeInterval(60) : nil
        }
    }
}
