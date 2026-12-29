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

struct RecruitHUD {
    var board = 3
    var hand = 2
    var fee = "4"
    var goldButton = false
    var power = false
    var tint = false

    func draw(_ c: CGContext, _ zone: Zone) {
        let r = zone.rect
        if zone == .upgrade {
            if goldButton { c.setFillColor(red:0.54,green:0.32,blue:0.04,alpha:1) }
            else { c.setFillColor(red:0.13,green:0.04,blue:0.28,alpha:1) }
            c.fill(r)
            digits(c,fee,r)
            return
        }
        let count = zone == .board ? board : hand
        let step = r.width/CGFloat(zone.slots)
        c.setFillColor(gray:0.32,alpha:1)
        c.fill(r)
        for i in 0..<count {
            // Board slot 4 and hand slot 2 show the same patterned card.
            let id = zone == .board ? i : (i == 1 ? 3 : 4)
            let frame = CGRect(x:r.minX+CGFloat(i)*step,y:r.minY,width:step,height:r.height).insetBy(dx:4,dy:4)
            c.saveGState()
            c.translateBy(x:frame.minX,y:frame.minY)
            c.scaleBy(x:frame.width/100,y:frame.height/100)
            c.setFillColor(red:tint ? 0.92 : 0.06,green:0.12,blue:tint ? 0.18 : 0.85,alpha:1)
            c.fill(CGRect(x:0,y:0,width:100,height:100))
            c.setFillColor(red:1,green:0.8,blue:0.08,alpha:1)
            for j in 0..<5 {
                c.fill(CGRect(x:4+20*j,y:5,width:9,height:90))
            }
            c.setFillColor(red:0.06,green:0.93,blue:0.72,alpha:1)
            c.fillEllipse(in:CGRect(x:12+id*8,y:28,width:44,height:44))
            c.setFillColor(gray:0.07,alpha:1)
            c.fill(CGRect(x:27+id*8,y:36,width:12,height:28))
            c.restoreGState()
        }
    }
}

func digits(_ c:CGContext, _ text:String, _ r:CGRect) {
    let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString,36,nil)
    let str = NSAttributedString(string:text,attributes:[
        NSAttributedString.Key(kCTFontAttributeName as String):font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:1,alpha:1)
    ])
    let line = CTLineCreateWithAttributedString(str)
    let bounds = CTLineGetBoundsWithOptions(line,.useGlyphPathBounds)
    c.textMatrix = .identity
    c.textPosition = CGPoint(x:r.midX-bounds.midX,y:r.midY-bounds.midY)
    CTLineDraw(line,c)
}

enum ShopIce {
    case clear, frozen, single, blue, solidShop, solidScreen

    func draw(_ c:CGContext) {
        guard self != .clear else { return }
        let r = Zone.shop.rect
        c.saveGState()
        defer { c.restoreGState() }
        c.setFillColor(red:0.21,green:0.94,blue:1,alpha:1)
        if self == .solidScreen { c.fill(CGRect(x:0,y:0,width:2260,height:1271)); return }
        if self == .solidShop { c.fill(r); return }
        // Six hollow cyan rims cover about 23% of the row. The underlying
        // orange/purple card art stays visible in the middle of every slot.
        let step = r.width/CGFloat(Zone.shop.slots)
        c.setStrokeColor(red:0.21,green:0.94,blue:1,alpha:1)
        c.setLineWidth(17)
        for i in 0..<Zone.shop.slots {
            if self == .single && i != 2 { continue }
            let slot = CGRect(x:r.minX+CGFloat(i)*step,y:r.minY,width:step,height:r.height)
            if self == .blue {
                c.setFillColor(red:0.09,green:0.45,blue:0.98,alpha:1)
                c.fillEllipse(in:slot.insetBy(dx:42,dy:39))
            } else {
                c.strokeEllipse(in:slot.insetBy(dx:18,dy:14))
            }
        }
    }
}

func hud(_ width:Int, _ gold:String?, _ changes:Set<Zone> = [],
         recruit:RecruitHUD? = nil, settled:Bool = false, ice:ShopIce = .clear) -> CGImage {
    let h = width*9/16
    let c = CGContext(data:nil,width:width,height:h,bitsPerComponent:8,bytesPerRow:0,
                      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.scaleBy(x:CGFloat(width)/2260,y:CGFloat(h)/1271)
    c.setFillColor(red:0.26,green:0.15,blue:0.19,alpha:1)
    c.fill(CGRect(x:0,y:0,width:2260,height:1271))
    if settled {
        c.setFillColor(gray:0.83,alpha:1)
        c.fill(CGRect(x:60,y:80,width:40,height:36))
    }
    for z in Zone.allCases where z != .gold {
        if let recruit, z == .board || z == .hand || z == .upgrade {
            recruit.draw(c,z)
            continue
        }
        let r = z.rect, step = r.width/CGFloat(z.slots)
        for i in 0..<z.slots {
            let cell = CGRect(x:r.minX+CGFloat(i)*step,y:r.minY,width:step,height:r.height).insetBy(dx:3,dy:3)
            let changed = changes.contains(z) || (z == .power && recruit?.power == true)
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
        digits(c,gold,r)
    } else {
        c.setFillColor(gray:0.91,alpha:1)
        c.fill(r)
    }
    ice.draw(c)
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
            for (name,gold,changes,expected) in cases where expected != nil {
                let after = hud(width,gold,changes)
                let returned = hud(width,"9/10",settled:true)
                let kept = hud(width,gold,changes,settled:true)
                let reverted = try StreamSuggestion.analyze(before:before,after:after,settled:returned)
                let confirmed = try StreamSuggestion.analyze(before:before,after:after,settled:kept)
                let ok = reverted.action == nil && confirmed.action == expected
                total += 1
                if ok { passed += 1 }
                print(ok ? "PASS" : "FAIL",width,name,"reverted and steady")
            }
            // Each tuple describes frame 3, frame 4, optional frame 5, then
            // the gold and other zone changes shared by frames 4 and 5.
            let iceCases: [(String,ShopIce,ShopIce,ShopIce?,String,Set<Zone>,String?)] = [
                ("freeze-stable",.clear,.frozen,.frozen,"9/10",[],"冻结"),
                ("thaw-stable",.frozen,.clear,.clear,"9/10",[],"解冻"),
                ("freeze-single",.clear,.single,.single,"9/10",[],nil),
                ("freeze-blue",.clear,.blue,.blue,"9/10",[],nil),
                ("freeze-cyan-shop",.clear,.solidShop,.solidShop,"9/10",[],nil),
                ("freeze-cyan-screen",.clear,.solidScreen,.solidScreen,"9/10",[],nil),
                ("freeze-flash",.clear,.frozen,.clear,"9/10",[],nil),
                ("thaw-flash",.frozen,.clear,.frozen,"9/10",[],nil),
                ("freeze-late",.clear,.clear,.frozen,"9/10",[],nil),
                ("freeze-gold",.clear,.frozen,.frozen,"8/10",[],nil),
                ("freeze-skill",.clear,.frozen,.frozen,"9/10",[.power],nil),
                ("freeze-reroll",.clear,.frozen,.frozen,"9/10",[.shop],nil),
                ("thaw-reroll",.frozen,.clear,.clear,"9/10",[.shop],nil),
                ("freeze-no-fifth",.clear,.frozen,nil,"9/10",[],nil),
                ("thaw-no-fifth",.frozen,.clear,nil,"9/10",[],nil),
                ("freeze-existing",.frozen,.frozen,.frozen,"9/10",[],nil)
            ]
            let frozen = hud(width,"9/10",ice:.frozen)
            for (name,initial,change,fifth,gold,changes,expected) in iceCases {
                total += 1
                let start = initial == .frozen ? frozen : before
                let after = hud(width,gold,changes,ice:change)
                let last = fifth.map { hud(width,gold,changes,settled:true,ice:$0) }
                do {
                    let out = try StreamSuggestion.analyze(before:start,after:after,settled:last)
                    let ok = out.action == expected
                    if ok { passed += 1 }
                    print(ok ? "PASS" : "FAIL",width,name,"expected",expected ?? "nil","got",out.action ?? "nil",out.detail)
                } catch {
                    print("FAIL",width,name,"threw",error)
                }
            }
            let base = RecruitHUD()
            let played = RecruitHUD(board:4,hand:1)
            let upgraded = RecruitHUD(fee:"7",goldButton:true)
            let origin = hud(width,"9/10",recruit:base)
            enum Fifth { case stable, absent, reverted, otherSize, spentAgain, hidden, newPrice }
            let stability: [(String,String,RecruitHUD,Fifth,String?)] = [
                ("play-stable","9/10",played,.stable,"打出"),
                ("play-no-fifth","9/10",played,.absent,nil),
                ("play-drag-return","9/10",played,.reverted,nil),
                ("play-reversed","9/10",RecruitHUD(board:2,hand:3),.stable,nil),
                ("play-fifth-spend","9/10",played,.spentAgain,nil),
                ("play-small-fifth","9/10",played,.otherSize,nil),
                ("play-skill","9/10",RecruitHUD(board:4,hand:1,power:true),.stable,nil),
                ("play-board-only","9/10",RecruitHUD(board:4),.stable,nil),
                ("play-hand-only","9/10",RecruitHUD(hand:1),.stable,nil),
                ("play-tint-only","9/10",RecruitHUD(tint:true),.stable,nil),
                ("upgrade-stable","5/10",upgraded,.stable,"升级"),
                ("upgrade-no-fifth","5/10",upgraded,.absent,nil),
                ("upgrade-revert","5/10",upgraded,.reverted,nil),
                ("upgrade-skill","5/10",RecruitHUD(fee:"7",goldButton:true,power:true),.stable,nil),
                ("upgrade-wrong-cost","7/10",upgraded,.stable,nil),
                ("upgrade-tint-only","9/10",RecruitHUD(goldButton:true),.stable,nil),
                ("upgrade-hidden-gold","5/10",upgraded,.hidden,nil),
                ("upgrade-fifth-price","5/10",upgraded,.newPrice,nil),
                ("upgrade-plain","5/10",RecruitHUD(fee:"7"),.stable,"升级"),
                ("upgrade-same-fee","5/10",RecruitHUD(goldButton:true),.stable,nil)
            ]
            for (name,gold,scene,fifth,expected) in stability {
                total += 1
                let last: CGImage?
                switch fifth {
                case .stable: last = hud(width,gold,recruit:scene,settled:true)
                case .absent: last = nil
                case .otherSize: last = hud(640,gold,recruit:scene,settled:true)
                case .spentAgain: last = hud(width,"8/10",recruit:scene,settled:true)
                case .hidden: last = hud(width,nil,recruit:scene,settled:true)
                case .newPrice: last = hud(width,gold,recruit:RecruitHUD(fee:"8",goldButton:true),settled:true)
                case .reverted: last = hud(width,"9/10",recruit:base,settled:true)
                }
                do {
                    let out = try StreamSuggestion.analyze(before:origin,after:hud(width,gold,recruit:scene),settled:last)
                    let ok = out.action == expected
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
