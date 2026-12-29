import Foundation
import CoreGraphics
import Vision

/// Retrospective review only. The two later frames, measurements and suggestion
/// live in the review session, never in the sample or the exported manifest.
struct StreamSuggestion {
    let action: String?
    let detail: String
    let measurements: String

    struct Gold: Equatable {
        let amount: Int
        let cap: Int
        var text: String { "\(amount)/\(cap)" }

        static func parse(_ text: String) -> Gold? {
            let parts = text.split(separator:"/",omittingEmptySubsequences:false)
            guard parts.count == 2, (1...2).contains(parts[0].count), (1...2).contains(parts[1].count),
                  let amount = Int(parts[0]), (0...60).contains(amount),
                  let cap = Int(parts[1]), (1...30).contains(cap) else { return nil }
            let value = Gold(amount:amount,cap:cap)
            return value.text == text ? value : nil
        }
    }

    struct Change {
        let shop, board, hand, power, upgrade: Double

        static func measure(_ a: CGImage, _ b: CGImage) throws -> Self {
            try Self(shop:Region.shop.difference(a,b),board:Region.board.difference(a,b),
                     hand:Region.hand.difference(a,b),power:Region.power.difference(a,b),
                     upgrade:Region.upgrade.difference(a,b))
        }

        var stable: Bool {
            max(shop,board,hand) < 0.05 && max(power,upgrade) < 0.08
        }

        var text: String {
            func percent(_ ratio: Double) -> String { "\(Int((ratio*100).rounded()))%" }
            return "商店 \(percent(shop))  ·  场上 \(percent(board))  ·  手牌 \(percent(hand))"
        }
    }

    static func classify(before: Gold?, after: Gold?, change c: Change) -> StreamSuggestion {
        let gold = "金币 \(before?.text ?? "?") → \(after?.text ?? "?")"
        func result(_ reason: String, _ action: String? = nil) -> Self {
            Self(action:action, detail:reason, measurements:gold + "    " + c.text)
        }
        guard let before, let after else { return result("金币读数不完整，请检查遮挡和画面位置。") }
        guard before.cap == after.cap else { return result("金币上限变化，请检查是否跨回合。") }
        guard c.power < 0.18, c.upgrade < 0.18 else {
            return result("技能或升级区域有变化，请核对是否有其他操作。")
        }
        // Leave a gap between stable and changed. A price alone is ambiguous
        // (spells, discounts, passive effects and multiple actions between frames).
        switch after.amount - before.amount {
        case -3 where c.shop >= 0.14 && c.hand >= 0.12 && c.board < 0.08:
            return result("核对商店是否少了一张牌，且该牌进入手牌。","购买")
        case -1 where c.shop >= 0.25 && c.board < 0.08 && c.hand < 0.08:
            return result("核对商店是否换了一批牌。","刷新")
        case 1 where c.board >= 0.10 && c.shop < 0.08 && c.hand < 0.08:
            return result("核对场上是否少了一个随从，并排除自动收益。","出售")
        case 0:
            return result("金币未变，请核对免费操作、拖动或连招。")
        default:
            return result("画面变化与单次常规操作不吻合，请手动核对。")
        }
    }

    private enum Region {
        case shop, board, hand, power, upgrade, gold

        // Top-left origin on a 2260 × 1271 uncropped player, scaled to the preview.
        var rect: CGRect {
            switch self {
            case .shop: return CGRect(x:570,y:358,width:1120,height:192)
            case .board: return CGRect(x:570,y:611,width:1120,height:155)
            case .hand: return CGRect(x:812,y:1118,width:539,height:125)
            case .power: return CGRect(x:1301,y:911,width:78,height:65)
            case .upgrade: return CGRect(x:907,y:111,width:52,height:68)
            case .gold: return CGRect(x:1420,y:1148,width:124,height:62)
            }
        }

        func render(_ image: CGImage, width: Int, height: Int) throws -> CGContext {
            try Task.checkCancellation()
            let scale = CGAffineTransform(scaleX:CGFloat(image.width)/2260,y:CGFloat(image.height)/1271)
            guard let cropped = image.cropping(to:rect.applying(scale).integral),
                  let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,
                    bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
            else { throw StreamSamples.Problem("无法读取画面区域，请手动标注。") }
            context.interpolationQuality = .medium
            context.draw(cropped,in:CGRect(x:0,y:0,width:width,height:height))
            return context
        }

        // Estimate the area occupied by detailed artwork. A flash of flat
        // colour can change most pixels without adding a card to the board.
        func texture(_ image: CGImage) throws -> Double {
            let height = 48
            let width = max(1,Int((rect.width / rect.height * 8).rounded())) * 6
            let context = try render(image,width:width,height:height)
            return try withExtendedLifetime(context) {
                guard let p = context.data?.assumingMemoryBound(to:UInt8.self)
                else { throw StreamSamples.Problem("无法检查手牌和场上变化。") }
                var textured = 0
                for y in stride(from:0,to:height,by:6) {
                    for x in stride(from:0,to:width,by:6) {
                        var low = 255, high = 0
                        for row in y..<y+6 {
                            for column in x..<x+6 {
                                let i = (row * width + column) * 4
                                let luma = (Int(p[i]) + 2*Int(p[i+1]) + Int(p[i+2])) / 4
                                low = min(low,luma)
                                high = max(high,luma)
                            }
                        }
                        if high - low > 44 { textured += 1 }
                    }
                }
                return Double(textured * 36) / Double(width * height)
            }
        }

        func difference(_ before: CGImage, _ after: CGImage) throws -> Double {
            let height = 24
            let width = Int((rect.width / rect.height * CGFloat(height)).rounded())
            let a = try render(before,width:width,height:height)
            let b = try render(after,width:width,height:height)
            return try withExtendedLifetime((a,b)) {
                guard let p = a.data?.assumingMemoryBound(to:UInt8.self),
                      let q = b.data?.assumingMemoryBound(to:UInt8.self)
                else { throw StreamSamples.Problem("无法比较画面。") }
                var changed = 0
                for i in stride(from:0,to:width*height*4,by:4) {
                    for j in i...i+2 where abs(Int(p[j])-Int(q[j])) > 44 { changed += 1 }
                }
                return Double(changed) / Double(width*height*3)
            }
        }
    }

    private static func readNumber(_ region: Region, in image: CGImage) throws -> String? {
        let context = try region.render(image,width:Int(region.rect.width)*3,height:Int(region.rect.height)*3)
        guard let bytes = context.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        for i in stride(from:0,to:context.bytesPerRow*context.height,by:4) {
            let value: UInt8 = min(bytes[i],bytes[i+1],bytes[i+2]) > 146 ? 0 : 255
            bytes[i] = value
            bytes[i+1] = value
            bytes[i+2] = value
        }
        guard let bitmap = context.makeImage() else { return nil }
        // Vision's line recognizer often skips a lone digit on the button.
        // Use the character recognizer there first, keeping the same confidence floor.
        let modes: [VNRequestTextRecognitionLevel] = region == .upgrade ? [.fast,.accurate] : [.accurate]
        for mode in modes {
            let request = VNRecognizeTextRequest()
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            request.recognitionLevel = mode
            request.preferBackgroundProcessing = true
            try Task.checkCancellation()
            do { try VNImageRequestHandler(cgImage:bitmap).perform([request]) }
            catch { throw StreamSamples.Problem("系统文字识别暂不可用，请手动标注。") }
            try Task.checkCancellation()
            guard let results = request.results, results.count == 1,
                  let candidate = results.first?.topCandidates(1).first,
                  candidate.confidence >= 0.6 else { continue }
            return candidate.string
        }
        return nil
    }

    private static func readGold(_ image: CGImage) throws -> Gold? {
        try readNumber(.gold,in:image).flatMap(Gold.parse)
    }

    private static func upgradeCost(_ image: CGImage) throws -> Int? {
        guard let text = try readNumber(.upgrade,in:image), let n = Int(text),
              (1...30).contains(n), String(n) == text else { return nil }
        return n
    }

    // Split the shop into seven equal image bands, independent of card count.
    // Ice should enclose artwork, not just tint a card or span the screen as a banner.
    private struct Shop {
        enum State { case clear, frozen, uncertain }
        let state: State
        let pixels: [UInt8]
        let ice: [Bool]

        init(_ image: CGImage) throws {
            let width = 224, height = 40
            let context = try Region.shop.render(image,width:width,height:height)
            guard let bytes = context.data?.assumingMemoryBound(to:UInt8.self)
            else { throw StreamSamples.Problem("无法检查商店画面。") }
            pixels = withExtendedLifetime(context) {
                Array(UnsafeBufferPointer(start:bytes,count:width*height*4))
            }
            var mask = [Bool](repeating:false,count:width*height)
            var rims = [Int](repeating:0,count:7)
            var coverage = 0
            for x in 0..<width {
                var upper = 0, lower = 0, middle = 0
                for y in 0..<height {
                    let offset = y*width+x, i = offset*4
                    guard pixels[i+1] > 183, pixels[i+2] > 222,
                          Int(pixels[i+2])-Int(pixels[i]) > 42 else { continue }
                    mask[offset] = true
                    coverage += 1
                    if y < 14 { upper += 1 }
                    else if y >= 26 { lower += 1 }
                    else { middle += 1 }
                }
                if upper >= 2, lower >= 2, middle <= 3 { rims[x*7/width] += 1 }
            }
            ice = mask
            let ratio = Double(coverage) / Double(width*height)
            let count = rims.filter { $0 >= 6 }.count
            if count >= 4, (0.075...0.45).contains(ratio) { state = .frozen }
            else if count <= 1, ratio < 0.055 { state = .clear }
            else { state = .uncertain }
        }

        // Check that the card art stayed in place outside the possible ice.
        func sameContents(as other: Self) -> Bool {
            var visible = 0, different = 0
            for n in ice.indices where !ice[n] && !other.ice[n] {
                visible += 1
                for j in n*4...n*4+2 where abs(Int(pixels[j])-Int(other.pixels[j])) > 44 {
                    different += 1
                }
            }
            return visible > ice.count/2 && Double(different) / Double(3*visible) < 0.10
        }
    }

    private static func checkIce(before: CGImage, after: CGImage, settled: CGImage?,
                                 change: Change, gold: Gold, end: Gold,
                                 measurements: String) throws -> Self? {
        let old = try Shop(before)
        let new = try Shop(after)
        guard (old.state == .clear && new.state == .frozen) ||
              (old.state == .frozen && new.state == .clear) else { return nil }

        func result(_ detail: String, _ action: String? = nil) -> Self {
            Self(action:action,detail:detail,measurements:measurements)
        }
        guard gold == end, max(change.board,change.hand) < 0.08,
              max(change.power,change.upgrade) < 0.12, old.sameContents(as:new) else {
            return result("冰层和其他区域同时变化，请核对是否有多步操作。")
        }
        guard let settled, settled.width == after.width, settled.height == after.height else {
            return result("需要第 5 帧确认冰层变化是否持续。")
        }
        let last = try Shop(settled)
        let drift = try Change.measure(after,settled)
        guard new.state == last.state, new.sameContents(as:last), old.sameContents(as:last),
              max(drift.board,drift.hand) < 0.05, max(drift.power,drift.upgrade) < 0.08,
              try readGold(settled) == end else {
            return result("冰层或局面未保持，请排除闪光、切换回合和连招。")
        }
        return new.state == .frozen
            ? result("多处卡牌边缘出现冰层，牌面保持。请核对是否主动冻结。","冻结")
            : result("多处冰层消失，牌面保持。请排除回合切换或自动解冻。","解冻")
    }

    static func analyze(before: CGImage, after: CGImage, settled: CGImage? = nil) throws -> StreamSuggestion {
        try Task.checkCancellation()
        guard before.width == after.width, before.height == after.height,
              before.width >= 1280, before.height >= 720,
              abs(Double(before.width)/Double(before.height)-16.0/9) < 0.01 else {
            return Self(action:nil,detail:"需要两张同尺寸、至少 720p 的 16∶9 完整画面。",measurements:"")
        }
        let change = try Change.measure(before,after)
        let start = try readGold(before)
        let end = try readGold(after)
        let initial = classify(before:start,after:end,change:change)
        if change.shop >= 0.045, let start, let end,
           let ice = try checkIce(before:before,after:after,settled:settled,change:change,
                                  gold:start,end:end,measurements:initial.measurements) {
            return ice
        }
        // Four frames still suffice for buying, selling and rolling. Reject a
        // transient fourth frame if the original HUD then returns, even if the
        // JPEG digest changed because of a timer or a moving cursor elsewhere.
        if initial.action != nil, let settled, after.width == settled.width, after.height == settled.height,
           try Change.measure(before,settled).stable, try readGold(settled) == start {
            return Self(action:nil,detail:"第 5 帧恢复原局面和金币，请核对动画或连招。",measurements:initial.measurements)
        }
        guard let start, let end, start.cap == end.cap, change.power < 0.12,
              initial.action == nil, change.shop < 0.08 else { return initial }

        let spent = start.amount - end.amount
        let play = spent == 0 && change.upgrade < 0.12 && change.board >= 0.08 && change.hand >= 0.10
        let level = spent > 0 && change.upgrade >= 0.04 && max(change.board,change.hand) < 0.08
        guard play || level else { return initial }

        func review(_ detail: String, _ action: String? = nil) -> Self {
            Self(action:action,detail:detail,measurements:initial.measurements)
        }

        // Do not infer a new action between frames 4 and 5. The fifth frame
        // only rejects transient changes, including a drag that snaps back.
        guard let settled, after.width == settled.width, after.height == settled.height else {
            return review("需要同批第 5 帧核对结果，请手动判断或跳过。")
        }
        guard try Change.measure(after,settled).stable, try readGold(settled) == end else {
            return review("第 5 帧变化较大或金币不明，请排除拖动、动画和连招。")
        }
        if play {
            let board = try Region.board.texture(before)
            let hand = try Region.hand.texture(before)
            for frame in [after,settled] {
                guard try Region.board.texture(frame) - board >= 0.04,
                      try hand - Region.hand.texture(frame) >= 0.04 else {
                    return review("手牌与场上的变化方向不明确，请核对拖动或自动触发。")
                }
            }
            return review("第 5 帧仍稳定。请核对手牌是否减少、场上是否新增随从。","打出")
        }
        guard let cost = try upgradeCost(before), cost == spent,
              let next = try upgradeCost(after), next != cost,
              try upgradeCost(settled) == next else {
            return review("升级费用与金币或后续画面不吻合，请手动核对。")
        }
        return review("花费 \(spent) 金，升级费用从 \(cost) 变为 \(next)。请核对酒馆是否升星。","升级")
    }
}
