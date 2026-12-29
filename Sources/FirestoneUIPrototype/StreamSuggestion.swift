import Foundation
import CoreGraphics
import Vision

/// Retrospective review only. The following frame, measurements and suggestion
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
            return result("金币没有净变化，请手动核对免费操作、拖动或连招。")
        default:
            return result("画面变化与单次常规买卖或刷新不吻合，请手动核对。")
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

    private static func readGold(_ image: CGImage) throws -> Gold? {
        let context = try Region.gold.render(image,width:372,height:186)
        guard let bytes = context.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        for i in stride(from:0,to:context.bytesPerRow*context.height,by:4) {
            let value: UInt8 = min(bytes[i],bytes[i+1],bytes[i+2]) > 146 ? 0 : 255
            bytes[i] = value
            bytes[i+1] = value
            bytes[i+2] = value
        }
        guard let bitmap = context.makeImage() else { return nil }
        let request = VNRecognizeTextRequest()
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.recognitionLevel = .accurate
        request.preferBackgroundProcessing = true
        try Task.checkCancellation()
        do { try VNImageRequestHandler(cgImage:bitmap).perform([request]) }
        catch { throw StreamSamples.Problem("系统文字识别暂不可用，请手动标注。") }
        try Task.checkCancellation()
        guard let results = request.results, results.count == 1,
              let candidate = results.first?.topCandidates(1).first,
              candidate.confidence >= 0.6 else { return nil }
        return Gold.parse(candidate.string)
    }

    static func analyze(before: CGImage, after: CGImage) throws -> StreamSuggestion {
        try Task.checkCancellation()
        guard before.width == after.width, before.height == after.height,
              before.width >= 1280, before.height >= 720,
              abs(Double(before.width)/Double(before.height)-16.0/9) < 0.01 else {
            return Self(action:nil,detail:"需要两张同尺寸、至少 720p 的 16∶9 完整画面。",measurements:"")
        }
        let change = try Change(shop:Region.shop.difference(before,after),
                                board:Region.board.difference(before,after),
                                hand:Region.hand.difference(before,after),
                                power:Region.power.difference(before,after),
                                upgrade:Region.upgrade.difference(before,after))
        return try classify(before:readGold(before),after:readGold(after),change:change)
    }
}
