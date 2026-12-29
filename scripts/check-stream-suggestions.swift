import Foundation
import CoreGraphics
import CoreText
import ImageIO

// Offline only. The HUD coordinates are specified relative to the top-left.
// Convert them to Quartz's default coordinates so the CoreText glyphs stay upright.
enum Zone: CaseIterable {
    case shop, board, hand, power, upgrade, gold
    var rect: CGRect {
        let r: CGRect
        switch self {
        case .shop:    r = CGRect(x:570, y:358,  width:1120, height:192)
        case .board:   r = CGRect(x:570, y:611,  width:1120, height:155)
        case .hand:    r = CGRect(x:812, y:1118, width:539,  height:125)
        case .power:   r = CGRect(x:1301,y:911,  width:78,   height:65)
        case .upgrade: r = CGRect(x:907, y:111,  width:52,   height:68)
        case .gold:    r = CGRect(x:1420,y:1148, width:124,  height:62)
        }
        return CGRect(x:r.minX,y:1271-r.maxY,width:r.width,height:r.height)
    }
    var slots: Int {
        switch self {
        case .shop: return 6
        case .board: return 5
        case .hand: return 4
        default: return 1
        }
    }
}

func hud(_ width:Int, _ gold:String?, _ changes:Set<Zone> = []) -> CGImage {
    let h = width*9/16
    let c = CGContext(data:nil,width:width,height:h,bitsPerComponent:8,bytesPerRow:0,
                      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.scaleBy(x:CGFloat(width)/2260,y:CGFloat(h)/1271)
    c.setFillColor(red:0.26,green:0.15,blue:0.19,alpha:1)
    c.fill(CGRect(x:0,y:0,width:2260,height:1271))
    for z in Zone.allCases where z != .gold {
        let r = z.rect, step = r.width/CGFloat(z.slots)
        for i in 0..<z.slots {
            let cell = CGRect(x:r.minX+CGFloat(i)*step,y:r.minY,width:step,height:r.height).insetBy(dx:3,dy:3)
            let changed = changes.contains(z)
            if changed {
                c.setFillColor(red:0.88,green:0.55+0.04*CGFloat(i),blue:0.11,alpha:1)
            } else {
                c.setFillColor(red:0.08,green:0.21+0.02*CGFloat(i),blue:0.67,alpha:1)
            }
            c.fill(cell)
            c.setFillColor(red:changed ? 0.2 : 0.7,green:0.32,blue:changed ? 0.7 : 0.15,alpha:1)
            c.fillEllipse(in:cell.insetBy(dx:0.27*step,dy:r.height*0.24))
        }
    }
    let r = Zone.gold.rect
    c.setFillColor(red:0.075,green:0.065,blue:0.105,alpha:1)
    c.fill(r)
    if let gold {
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString,36,nil)
        let str = NSAttributedString(string:gold,attributes:[
            NSAttributedString.Key(kCTFontAttributeName as String):font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:1,alpha:1)
        ])
        let line = CTLineCreateWithAttributedString(str)
        let bounds = CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
        c.textMatrix = .identity
        c.textPosition = CGPoint(x:r.midX-bounds.midX,y:r.midY-bounds.midY)
        CTLineDraw(line,c)
    } else {
        c.setFillColor(gray:0.91,alpha:1)
        c.fill(r)
    }
    let bytes = NSMutableData()
    let dest = CGImageDestinationCreateWithData(bytes,"public.jpeg" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,c.makeImage()!,[kCGImageDestinationLossyCompressionQuality:0.88] as CFDictionary)
    precondition(CGImageDestinationFinalize(dest))
    let source = CGImageSourceCreateWithData(bytes as CFData,nil)!
    return CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary)!
}

@main struct CheckSuggestions {
    static func main() throws {
        let cases: [(String,String?,Set<Zone>,String?)] = [
            ("buy","6/10",[.shop,.hand],"购买"),
            ("refresh","8/10",[.shop],"刷新"),
            ("sell","10/10",[.board],"出售"),
            ("unchanged","9/10",[],nil),
            ("obscured",nil,[.shop,.hand],nil),
            ("skill","8/10",[.power,.shop],nil),
            ("gold-only","6/10",[],nil),
            ("capacity","6/11",[.shop,.hand],nil),
            ("upgrade","8/10",[.upgrade,.shop],nil),
            ("board-only","9/10",[.board],nil)
        ]
        var passed = 0, total = 0
        for width in [1280,1440] {
            let before = hud(width,"9/10")
            for (name,gold,changes,expected) in cases {
                total += 1
                do {
                    let out = try StreamSuggestion.analyze(before:before,after:hud(width,gold,changes))
                    let ok = out.action == expected && out.measurements.contains("9/10 → " + (gold ?? "?"))
                    if ok { passed += 1 }
                    print(ok ? "PASS" : "FAIL",width,name,"expected",expected ?? "nil","got",out.action ?? "nil",out.detail)
                } catch {
                    print("FAIL",width,name,"threw",error)
                }
            }
        }
        let reference = hud(1280,"9/10")
        for width in [640,1440] {
            total += 1
            let frame = hud(width,"8/10",[.shop])
            let out = try StreamSuggestion.analyze(before:width == 640 ? hud(width,"9/10") : reference,after:frame)
            if out.action == nil && out.measurements.isEmpty { passed += 1 }
        }
        print("HUD",passed,"/",total)
        exit(passed == total ? 0 : 1)
    }
}
