import AppKit
import Vision

struct LadderReading: Codable, Equatable {
    var format: String
    var rank: String?
    var stars: Int? = nil
    static func label(_ rank: String, stars:Int?) -> String {
        guard let stars, (0...3).contains(stars) else {
            if ["Bronze","Silver","Gold","Platinum","Diamond"].contains(where:{ rank.hasPrefix($0+" ") }) { return rank + " · ?★" }
            return rank
        }
        return rank + " · " + String(stars) + "★"
    }
    var text:String {
        guard let rank else { return format }
        return format + " · " + Self.label(rank,stars:stars)
    }
    var localized:String {
        let words = ["Standard":"标准","Wild":"狂野","Twist":"幻变","Casual":"休闲","Unranked":"非天梯",
                     "Bronze":"青铜","Silver":"白银","Gold":"黄金","Platinum":"白金","Diamond":"钻石","Legend":"传说"]
        return text.split(separator:" ").map { words[String($0)] ?? String($0) }.joined(separator:" ")
    }
}

/// Locate the chest first. All other regions are relative to it, independent of
/// window origin, title bar, Retina scale, and the player's selected deck.
enum LobbyVision {
    // Quantized luminance samples from the supplied lobby reference (10 x 10).
    static let chest = [2,9,6,4,5,5,5,7,6,3,2,11,2,9,11,11,8,11,10,3,5,7,4,5,8,9,5,3,6,4,6,5,3,3,5,5,3,3,5,5,7,4,2,2,8,11,1,1,4,5,3,2,2,3,4,4,3,3,3,3,5,5,2,3,4,4,3,4,4,3,2,2,2,4,4,3,3,1,3,2,2,4,2,1,4,3,2,3,3,3,3,2,4,1,2,1,2,4,3,3]
    static let standard = [5,4,12,10,9,9,9,10,12,4,8,10,12,13,14,14,13,14,13,10,9,12,7,14,7,7,14,7,14,12,9,12,14,14,14,7,6,14,7,13,8,12,7,7,7,12,7,14,14,12,8,11,13,7,7,7,7,14,14,11,8,11,7,7,7,7,7,14,14,12,7,10,7,12,7,7,7,7,13,11,7,8,12,7,12,12,6,7,12,10,12,11,7,10,11,12,12,11,8,6]

    static let wild = [6,12,11,11,10,11,10,10,11,14,10,11,10,11,11,11,11,10,11,11,10,10,11,11,11,8,11,11,11,11,11,4,3,6,9,8,5,8,14,7,10,1,2,2,2,3,2,7,1,4,11,3,8,7,3,1,9,10,1,3,10,2,6,5,2,5,2,1,2,11,9,11,10,9,10,11,10,9,2,9,2,10,9,11,11,11,11,11,10,10,1,4,3,10,10,10,10,9,3,5]

    static func read(_ image: CGImage, debug: Bool = false) -> LadderReading? {
        let w = image.width, h = image.height
        guard w >= 320, h >= 440, w < 16000, h < 10000 else { return nil }
        let width = w/3, height = h/3
        guard let small = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width,
            space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0) else { return nil }
        small.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
        let pixels = small.data!.assumingMemoryBound(to:UInt8.self)
        func locate(_ samples:[Int],_ dx:Double,_ dy:Double,_ xs:ClosedRange<Int>,_ ys:ClosedRange<Int>,_ scales:[Double]) -> (score:Double,x:Int,y:Int,scale:Double) {
            let mean = Double(samples.reduce(0,+))/100
            let weights = samples.map { Int((Double($0)-mean)*100) }
            let energy = Double(weights.reduce(0){ $0+$1*$1 })
            var best = (0.0,0,0,0.0)
            for scale in scales {
                let offsets = (0..<100).map { i -> Int in
                    let ox = Int(((Double(i%10)-4.5)*dx*scale/3).rounded())
                    let oy = Int(((Double(i/10)-4.5)*dy*scale/3).rounded())
                    return oy*width+ox
                }
                for y in ys where y > Int(dy*scale*1.6) && y < height-Int(dy*scale*1.6) {
                    for x in xs where x > Int(dx*scale*1.6) && x < width-Int(dx*scale*1.6) {
                        let pos = y*width+x
                        var sum = 0, square = 0, dot = 0
                        for i in 0..<100 {
                            let v = Int(pixels[pos+offsets[i]])
                            sum += v; square += v*v; dot += v*weights[i]
                        }
                        let variance = square-sum*sum/100
                        if variance < 25000 { continue }
                        let score = Double(dot)/sqrt(energy*Double(variance))
                        if score > best.0 { best = (score,x,y,scale) }
                    }
                }
            }
            return best
        }
        let cropped = w < h
        let cx = cropped ? width*71/100 : width/2 + height*47/100
        guard cx-height/15 > 0 else { return nil }
        let xs = (cx-height/15)...(cx+height/15)
        let shape = locate(chest,20.4,16.8,xs,(height*15/100)...(height*28/100),(0...10).map { Double(h)/(1500+Double($0)*48) })
        if debug { print("chest",shape) }
        guard shape.score > 0.78 else { return nil }
        let x = Double(shape.x*3+1), y = Double(shape.y*3+1)
        let s = cropped ? shape.scale : (x - Double(w)/2)/834
        let mx = Int((x-123*s)/3), my = Int((y-216*s)/3)
        let mode = locate(standard,8.4,8.4,(mx-5)...(mx+5),(my-5)...(my+5),[0.94*s,s,1.06*s])
        let wildMode = locate(wild,8.4,8.4,(mx-5)...(mx+5),(my-5)...(my+5),[0.94*s,s,1.06*s])
        func crop(_ a:Double,_ b:Double,_ width:Double,_ height:Double) -> CGImage? {
            image.cropping(to:CGRect(x:x+a*s,y:y+b*s,width:width*s,height:height*s).integral)
        }
        let title = crop(-1450,-278,450,90).map { text($0, numeric:false).lowercased() } ?? ""
        if debug { print("mode",mode,"wild",wildMode.score,"title",title,"scale",s) }
        let format: String
        if title.contains("狂野") || title.contains("wild") { format = "Wild" }
        else if title.contains("幻变") || title.contains("幻變") || title.contains("twist") { format = "Twist" }
        else if title.contains("休闲") || title.contains("休閒") || title.contains("casual") { return .init(format:"Casual",rank:"Unranked") }
        else if wildMode.score >= 0.70 && wildMode.score > mode.score && !title.contains("标准") && !title.contains("standard") { format = "Wild" }
        else if mode.score >= 0.66 || title.contains("标准") || title.contains("標準") || title.contains("standard") { format = "Standard" }
        else { return nil }
        let badge = crop(-383,-82,200,224)
        let league = badge.flatMap { rank($0,debug:debug) }
        guard let league, !league.hasPrefix("Legend") else { return .init(format:format,rank:league) }
        // Three sockets above the portrait, never the star multiplier below it.
        let centers = [(-324.0,-116.0),(-277.0,-138.0),(-230.0,-116.0)]
        let sockets = centers.map { dx,dy in crop(dx-9,dy-9,18,18).flatMap(star) }
        if debug { print("stars",sockets) }
        return .init(format:format,rank:league,stars:starCount(sockets))
    }

    static func starCount(_ sockets:[Bool?]) -> Int? {
        guard sockets.count == 3, sockets.allSatisfy({ $0 != nil }) else { return nil }
        return sockets.filter { $0 == true }.count
    }

    static func star(_ image:CGImage) -> Bool? {
        guard let ctx = CGContext(data:nil,width:16,height:16,bitsPerComponent:8,bytesPerRow:64,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(image,in:CGRect(x:0,y:0,width:16,height:16))
        let p = ctx.data!.assumingMemoryBound(to:UInt8.self)
        var lit = 0, empty = 0
        for i in stride(from:0,to:1024,by:4) {
            let r = Int(p[i]), g = Int(p[i+1]), b = Int(p[i+2])
            if r > 170 && g > 90 && r >= g-12 && g-b > 26 { lit += 1 }
            if (18...110).contains(r) && g < 76 && b < 67 && r >= g && r-g < 49 { empty += 1 }
        }
        if lit >= 100 { return true }
        if empty >= 164 && lit < 16 { return false }
        return nil
    }

    static func text(_ image:CGImage,numeric:Bool) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = numeric ? ["en-US"] : ["zh-Hans","en-US"]
        request.usesLanguageCorrection = false
        request.recognitionLevel = .accurate
        try? VNImageRequestHandler(cgImage:image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined()
    }

    static func rank(_ badge:CGImage,debug:Bool) -> String? {
        guard let ctx = CGContext(data:nil,width:200,height:224,bitsPerComponent:8,bytesPerRow:800,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.draw(badge,in:CGRect(x:0,y:0,width:200,height:224))
        let p = ctx.data!.assumingMemoryBound(to:UInt8.self)
        var blue = 0, cyan = 0, gold = 0, bronze = 0, silver = 0, orange = 0
        for y in 12..<208 {
            for x in 6..<194 {
                let i = (y*200+x)*4, r = Int(p[i]), g = Int(p[i+1]), b = Int(p[i+2])
                if x > 45 && x < 155 && y > 50 && y < 150 {
                    if r > 205 && g > 80 && g < 200 && b < 80 { orange += 1 }
                    continue
                }
                // The blue star-bonus ribbon behind a bronze shield is not part of its metal rim.
                if y > 167 && x > 20 && x < 180 { continue }
                if b > 140 && b-r > 55 && b-g > 19 { blue += 1 }
                if g > 145 && g-r > 48 && g > b-19 { cyan += 1 }
                if r > 195 && g > 142 && g-b > 57 { gold += 1 }
                if r > 95 && (31...91).contains(r-g) && g > 51 && (11...51).contains(g-b) && b > 30 { bronze += 1 }
                if b > 144 && abs(r-b) < 34 && abs(g-b) < 23 { silver += 1 }
            }
        }
        if debug { print("palette",blue,cyan,gold,bronze,silver,orange) }
        let tier:String
        if orange > 2400 { tier = "Legend" }
        else if blue > 1700 && blue > cyan { tier = "Diamond" }
        else if cyan > 1700 { tier = "Platinum" }
        else if gold > 1800 { tier = "Gold" }
        else if bronze > 2000 { tier = "Bronze" }
        else if silver > 3100 { tier = "Silver" }
        else { return nil }
        let legend = tier == "Legend"
        let half = legend ? 80 : 43
        var white = Set<Int>()
        for y in 144..<202 {
            for x in (100-half)..<(100+half) {
                let i = (y*200+x)*4
                if min(p[i],p[i+1],p[i+2]) > 211 { white.insert(i/4) }
            }
        }
        var digits = [Int]()
        while let first = white.popFirst() {
            var component = [first], i = 0
            while i < component.count {
                let a = component[i]
                for d in [-201,-200,-199,-1,1,199,200,201] where white.remove(a+d) != nil { component.append(a+d) }
                i += 1
            }
            let rows = component.map { $0/200 }
            let height = rows.max()! - rows.min()!
            guard height >= (legend ? 12 : 26), component.count >= (legend ? 60 : 170), height < 54 else { continue }
            digits += component
        }
        guard !digits.isEmpty else { return nil }
        // Keep narrow glyphs close together for Vision. Two-digit ranks need
        // more horizontal room so neither side of the zero is clipped.
        let columns = digits.map { $0%200 }
        let wide = !legend && columns.max()! - columns.min()! > 42
        let stride = wide ? 810 : 540
        guard let mask = CGContext(data:nil,width:stride,height:240,bitsPerComponent:8,bytesPerRow:stride,
            space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0) else { return nil }
        mask.setFillColor(gray:1,alpha:1)
        mask.fill(CGRect(x:0,y:0,width:stride,height:240))
        let ink = mask.data!.assumingMemoryBound(to:UInt8.self)
        let copies = legend ? [270] : (wide ? [140,405,670] : [100,270,440])
        for a in digits {
            let y = 120+(a/200-173)*3, x = (a%200-100)*3
            for c in copies where c+x >= 0 && c+x+2 < stride {
                for k in 0..<9 { ink[(y+k/3)*stride+c+x+k%3] = 0 }
            }
        }
        guard let cg = mask.makeImage() else { return nil }
        let result = text(cg,numeric:true).filter { !$0.isWhitespace }
        if debug { print("digit",result) }
        let raw: String
        if legend { raw = result }
        else {
            guard result.count == (wide ? 6 : 3) else { return nil }
            let a = result.count/3
            let values = [0,a,2*a].map { String(result.dropFirst($0).prefix(a)) }
            guard let repeated = values.first(where:{ v in values.filter { $0 == v }.count >= 2 }) else { return nil }
            raw = repeated
        }
        guard let n = Int(raw), n > 0, legend || n <= 10 else { return nil }
        return tier + (legend ? " #" : " ") + String(n)
    }
}
