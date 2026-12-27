import Vision
import AppKit

enum ArenaStage:String { case idle, hero, legendary, pick, redraft, package, discard }
struct ArenaScan:Equatable {
    var stage = ArenaStage.idle
    var progress:Int?
    var editingCount:Int?
    var anchors = [CGPoint]()
    var ids = [String?]()
    var spacing:CGFloat = 0
    var heading = CGPoint.zero
    var isRewards = false
    var leftSelection = false
    var isReady = false
    var deckCount:Int?
    var deckRows = [String]()
}

struct ArenaVision {
    struct Line {
        let text:String
        let box:CGRect
        var name:String { ArenaVision.normalize(text) }
    }
    static func normalize(_ text:String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    static let heroes:[RefCard] = {
        for root in FSResources.roots {
            if let bytes = try? Data(contentsOf:root.appendingPathComponent("ReferenceLibrary/arena_heroes.json")),
               let heroes = try? JSONDecoder().decode([RefCard].self,from:bytes) { return heroes }
        }
        return []
    }()
    let names:[String:String]
    private struct DraftLabel {
        let id:String
        let title:[Character]
        let rules:String
        let cost:Int?
    }
    private let preferred:[Int:[DraftLabel]]
    private let fallback:[Int:[DraftLabel]]
    private let art:ArenaDraftArt?
    private let byLength:[Int:[String:String]]
    private let byEnding:[String:[String:String]]

    init(catalog:[String:RefCard],members:Set<String> = [],
         supplemental:[String:ArenaOfficialCard] = [:],art:ArenaDraftArt? = nil) {
        self.art = art
        // Package membership is recognition evidence only. It must not change
        // the collectible pool, the draft ledger, or any statistics.
        let team = members.union(ArenaOpening.hunter.values.flatMap { $0 })
        var index = [String:String]()
        for card in catalog.values.sorted(by:{$0.id < $1.id}) where card.type.uppercased() != "ENCHANTMENT" {
            for label in [card.name,card.nameEN].compactMap({$0}) {
                let key = Self.normalize(label)
                guard !key.isEmpty else { continue }
                if let previous = index[key], !team.contains(card.id),
                   !card.isArena || team.contains(previous) { continue }
                index[key] = card.id
            }
        }
        names = index
        var lengths = [Int:[String:String]](), endings = [String:[String:String]]()
        for (key,id) in index where key.count >= 3 {
            lengths[key.count,default:[:]][key] = id
            endings[String(key.suffix(3)),default:[:]][key] = id
        }
        byLength = lengths
        byEnding = endings
        var primary = [Int:[DraftLabel]](), rest = [Int:[DraftLabel]]()
        func add(_ id:String,_ title:String,_ text:String?,_ cost:Int?,_ priority:Bool) {
            guard title.count >= 3, !title.allSatisfy(\.isASCII) else { return }
            let label = DraftLabel(id:id,title:Array(title),rules:Self.normalize(refPlainText(text)),cost:cost)
            if priority { primary[title.count,default:[]].append(label) }
            else { rest[title.count,default:[]].append(label) }
        }
        let types = Set(["MINION","SPELL","LOCATION","WEAPON","HERO"])
        for card in catalog.values where types.contains(card.type.uppercased()) {
            let title = Self.normalize(card.name)
            guard index[title] == card.id else { continue }
            add(card.id,title,card.text,card.cost,card.isArena || team.contains(card.id))
        }
        // A newer Chinese feed can include playable cards missing from the
        // reference snapshot. Never let its tokens replace a collectible ID.
        for card in supplemental.values where catalog[card.id] == nil &&
            types.contains(card.type?.uppercased() ?? "") && !card.id.hasPrefix("BG") {
            let title = Self.normalize(card.name)
            guard index[title] == nil, card.cost != nil else { continue }
            add(card.id,title,card.text,card.cost,team.contains(card.id))
        }
        preferred = primary
        fallback = rest
    }

    // Compare only text and art belonging to this slot. A cost is a veto
    // for a fuzzy result, never sufficient evidence to infer a card.
    private func draftCard(_ label:Line, lines:[Line], x:CGFloat, pitch:CGFloat, aspect:CGFloat, frame:CGImage?) -> String? {
        let key = label.name
        if let exact = names[key] { return exact }
        let title = Array(key.drop(while: { $0.isNumber }))
        guard title.count >= 3, !title.allSatisfy(\.isASCII) else { return lookup(key) }
        if let exact = names[String(title)] { return exact }
        let height = pitch*aspect
        let costs = Set(lines.compactMap { row -> Int? in
            guard abs(row.box.midX-(x-pitch*0.32)) < pitch*0.10,
                  (0.41...0.66).contains((label.box.midY-row.box.midY)/height),
                  let cost = Int(row.text), (0...30).contains(cost) else { return nil }
            return cost
        })
        let mana = costs.count == 1 ? costs.first : nil
        let text = lines.filter {
            abs($0.box.midX-x) < pitch*0.35 &&
            (0.13...0.46).contains(($0.box.midY-label.box.midY)/height)
        }.sorted { $0.box.midY < $1.box.midY }.map(\.name)
        let body = text.joined()
        var shortlist = [String]()
        var conflict = false
        for pool in [preferred,fallback] {
            guard let candidates = pool[title.count] else { continue }
            var matches = [String]()
            for card in candidates {
                var differences = 0
                let limit = min(3,max(1,title.count-4))
                for i in title.indices where title[i] != card.title[i] {
                    differences += 1
                    if differences > limit { break }
                }
                guard differences <= limit else { continue }
                if let mana, let cost = card.cost, mana != cost { conflict = true; continue }
                shortlist.append(card.id)
                guard card.rules.count >= 6 else { continue }
                let sameRules = card.rules.count < 10 ? body == card.rules :
                    body.contains(card.rules) || text.contains(where:{ $0.count >= 9 && card.rules.contains($0) })
                if sameRules { matches.append(card.id) }
            }
            if matches.count == 1 { return matches[0] }
            if matches.count > 1 {
                guard let frame else { return nil }
                return art?.resolve(matches,frame:frame,x:x,ribbon:label.box.midY,pitch:pitch)
            }
        }
        if !conflict, let match = lookup(key) { return match }
        guard let frame else { return nil }
        return art?.resolve(shortlist,frame:frame,x:x,ribbon:label.box.midY,pitch:pitch)
    }
    func lookup(_ key:String) -> String? {
        if let exact = names[key] { return exact }
        // Vision often includes the mana-cost digit and drops the leading characters of
        // a long card name: "3 ：蜿变幼龙" -> "3蜿变幼龙" (先觉蜿变幼龙). Strip leading
        // digits, then allow a unique suffix match for this shortened name.
        var stripped = key
        while let f = stripped.first, f.isNumber { stripped.removeFirst() }
        if let exact = names[stripped] { return exact }
        if stripped.count >= 3 {
            let suffix = (byEnding[String(stripped.suffix(3))] ?? [:]).lazy.filter { $0.key.hasSuffix(stripped) }.prefix(2).map(\.value)
            if suffix.count == 1 { return suffix.first }
        }
        if stripped.count >= 4 {
            let fuzzy = (byLength[stripped.count] ?? [:]).lazy.filter { k,_ in
                k.count == stripped.count && zip(k,stripped).filter { $0 != $1 }.count == 1
            }.prefix(2).map(\.value)
            if fuzzy.count == 1 { return fuzzy.first }   // 蒸汔守卫 → 蒸汽守卫 TTN_468
        }
        // Some long model names survive OCR only up to the model code.
        if stripped.first?.isASCII == true, let digit = stripped.firstIndex(where: \.isNumber),
           stripped.distance(from:stripped.startIndex,to:digit) >= 2 {
            let digits = stripped[digit...].prefix(while: \.isNumber)
            if digits.count >= 3 {
                let code = stripped[..<digit] + digits
                let models = Set(names.compactMap { name,id in
                    name.prefix(while: \.isLetter) == stripped[..<digit] && name.hasPrefix(code) &&
                    name.dropFirst(code.count).first?.isNumber != true ? id : nil
                })
                if models.count == 1 { return models.first }
            }
        }
        guard key.count >= 9 else { return nil }
        let matches = (byLength[key.count] ?? [:]).lazy.filter { k,_ in
            k.count == key.count && zip(k,key).filter { $0 != $1 }.count == 1
        }.prefix(2).map(\.value)
        return matches.count == 1 ? matches.first : nil
    }

    func read(_ cg:CGImage,contentTop:CGFloat = 0,redrafting:Bool = false,verifyOpening:Bool = true) -> ArenaScan {
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["zh-Hans","en-US"]
        request.usesLanguageCorrection = false
        request.recognitionLevel = .accurate
        do { try VNImageRequestHandler(cgImage:cg).perform([request]) } catch { return ArenaScan() }
        let lines = (request.results ?? []).compactMap { o -> Line? in
            guard let t = o.topCandidates(1).first else { return nil }
            let b = o.boundingBox
            return Line(text:t.string,box:.init(x:b.minX,y:1-b.maxY,width:b.width,height:b.height))
        }
        var scan = classify(lines,aspect:CGFloat(cg.width)/CGFloat(cg.height),contentTop:contentTop,redrafting:redrafting,verifyOpening:verifyOpening,frame:cg)
        if scan.stage == .legendary {
            let pitch = scan.spacing*CGFloat(cg.width)
            for i in scan.anchors.indices {
                if let x = gemCenter(cg,anchor:scan.anchors[i],pitch:pitch) {
                    scan.anchors[i].x = x
                }
            }
        }
        return scan
    }

    /// The orange rarity gem is centered on the card, even when the name
    /// ribbon is asymmetric. Only refine the estimate inside a small patch.
    private func gemCenter(_ image:CGImage,anchor:CGPoint,pitch:CGFloat) -> CGFloat? {
        let side = pitch*0.16
        let width = CGFloat(image.width)
        let box = CGRect(x:anchor.x*width-side/2,
                         y:anchor.y*CGFloat(image.height)-pitch*0.615-side/2,
                         width:side,height:side).integral
        let n = 48
        guard let crop = image.cropping(to:box),
              let ctx = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,
                                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),
              let bytes = ctx.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
        ctx.draw(crop,in:CGRect(x:0,y:0,width:n,height:n))
        var columns = [Int](repeating:0,count:n)
        for y in 0..<n {
            for x in 0..<n {
                let p = (y*n+x)*4
                let r = Int(bytes[p]), g = Int(bytes[p+1]), b = Int(bytes[p+2])
                if r > 160 && g > 45 && r-g > 48 && g-b > 34 && b < 95 { columns[x] += 1 }
            }
        }
        let solid = columns.indices.filter { columns[$0] >= 6 }
        guard let lo = solid.first, let hi = solid.last, (6...24).contains(hi-lo),
              solid.count*2 > hi-lo else { return nil }
        let center = box.minX + box.width*CGFloat(lo+hi+1)/CGFloat(2*n)
        return abs(center-anchor.x*width) < pitch*0.055 ? center/width : nil
    }
    private static let heroClasses = [
        "战士":"Warrior","萨满祭司":"Shaman","萨满":"Shaman","潜行者":"Rogue","盗贼":"Rogue",
        "圣骑士":"Paladin","猎人":"Hunter","德鲁伊":"Druid","术士":"Warlock","法师":"Mage",
        "牧师":"Priest","恶魔猎手":"Demon Hunter","死亡骑士":"Death Knight"
    ]
    private static let labels:[String:String] = {
        var map = heroClasses
        for name in heroClasses.values { map[normalize(name)] = name }
        return map
    }()

    static func className(_ raw:String) -> String? {
        labels[normalize(raw)]
    }

    // The class ribbons stay aligned even when the selected hero skin changes.
    // Measure the fan from the heading to the ribbons, independent of window chrome.
    private func heroScan(_ heading:Line, lines:[Line], aspect:CGFloat) -> ArenaScan {
        let title = heading.box
        let labels = lines.filter {
            Self.labels[$0.name] != nil && $0.box.midY > title.midY + 0.08
        }
        guard let row = labels.max(by: { a,b in
            func count(_ l:Line) -> Int { labels.filter { abs($0.box.midY-l.box.midY) < 0.025 }.count }
            return count(a) < count(b)
        }) else { return ArenaScan() }
        let pitch = (row.box.midY-title.midY)/aspect/1.05
        guard pitch > 0.08 && pitch < 0.34 else { return ArenaScan() }
        var scan = ArenaScan(stage:.hero)
        scan.heading = CGPoint(x:title.midX,y:title.midY)
        scan.spacing = pitch
        let y = row.box.midY + pitch*aspect*0.41
        for slot in -1...1 {
            let x = title.midX + CGFloat(slot)*pitch
            let matches = labels.filter { abs($0.box.midX-x) < pitch*0.30 && abs($0.box.midY-row.box.midY) < 0.025 }
            let label = matches.count == 1 ? matches.first : nil
            scan.anchors.append(CGPoint(x:label?.box.midX ?? x,y:y))
            scan.ids.append(label.flatMap { Self.labels[$0.name] })
        }
        return scan.ids.compactMap({$0}).count >= 2 ? scan : ArenaScan()
    }
    /// The three legendary group cards sit on a common baseline. Title height
    /// varies with OCR, so measure the row from the card name ribbons instead.
    private func legendaryScan(_ heading:Line, lines:[Line], aspect:CGFloat) -> ArenaScan {
        let title = heading.box
        let chinese = heading.name.contains("传说") || heading.name.contains("傳說")
        let pitch = chinese ? title.width * 8.63 / CGFloat(heading.name.count) : title.height * 8.5 / aspect
        guard pitch > 0.06, pitch < 0.4 else { return ArenaScan() }
        let center = title.midX + (chinese ? pitch*0.014 : 0)
        let rowY = title.midY + 0.91*pitch*aspect
        var scan = ArenaScan(stage:.legendary,spacing:pitch,heading:CGPoint(x:center,y:title.midY))
        var ribbons = [CGPoint]()
        for slot in -1...1 {
            let x = center + CGFloat(slot)*pitch
            // Vision can split a long name around punctuation. Match the whole
            // ribbon before considering any card ID, never a shorter prefix.
            let words = lines.filter {
                abs($0.box.midX-x) < pitch*0.40 &&
                abs($0.box.midY-rowY) < pitch*aspect*0.115 &&
                $0.name.contains(where:\.isLetter)
            }.sorted { $0.box.minX < $1.box.minX }
            let id = lookup(words.map(\.name).joined())
            scan.ids.append(id)
            if id != nil {
                let box = words.reduce(CGRect.null) { $0.union($1.box) }
                if abs(box.midX-x) < pitch*0.10 { ribbons.append(CGPoint(x:box.midX-CGFloat(slot)*pitch,y:box.midY)) }
            }
        }
        let midX = ribbons.isEmpty ? center : ribbons.map(\.x).reduce(0,+)/CGFloat(ribbons.count)
        let midY = ribbons.isEmpty ? rowY : ribbons.map(\.y).sorted()[ribbons.count/2]
        // Card bottoms are 0.59 pitches below their ribbons. Leave a small
        // gap above the one-row panel, whose half-height is 0.08 pitches.
        let y = midY + pitch*aspect*0.72
        for slot in -1...1 {
            scan.anchors.append(CGPoint(x:midX+CGFloat(slot)*pitch,y:y))
        }
        return scan
    }

    // Read only the game deck on the right. A fraction in prompt or card
    // text cannot confirm a choice. A partial row list is not a deck snapshot.
    private func openingDeck(_ lines:[Line],aspect:CGFloat,contentTop:CGFloat,readRows:Bool,scan:inout ArenaScan) {
        let field = min(1-contentTop,aspect*0.75)
        let center = 0.5 + field*0.485/aspect
        let right = lines.filter { abs($0.box.midX-center) < field*0.145/aspect }
        let counts = Set(right.compactMap { line -> Int? in
            guard line.box.midY > 0.79 else { return nil }
            let t = line.text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
            guard t.hasSuffix("/30"), let n = Int(t.dropLast(3)), (0...30).contains(n) else { return nil }
            return n
        })
        if counts.count == 1 { scan.deckCount = counts.first }
        guard readRows, let count = scan.deckCount, (4...9).contains(count) else { return }
        let rows = right.filter { (0.08...0.36).contains($0.box.midY) && $0.name.contains(where:\.isLetter) }
        scan.deckRows = rows.sorted { $0.box.midY < $1.box.midY }.compactMap { lookup($0.name) }
    }

    func classify(_ lines:[Line],aspect:CGFloat,contentTop:CGFloat = 0,redrafting:Bool = false,verifyOpening:Bool = true,frame:CGImage? = nil) -> ArenaScan {
        var result = ArenaScan()
        let top = lines.filter { $0.box.midY < 0.55 }
        func find(_ keys:[String]) -> Line? {
            top.first { line in keys.contains { line.name.contains($0) } }
        }
        // Ignore progress fractions and other background labels on rewards.
        if find(["你已离线","重新连接","disconnected"]) != nil { return ArenaScan(leftSelection:true) }
        if find(["做好准备","当前奖励等级","當前獎勵等級","currentrewardlevel","getready"]) != nil {
            return ArenaScan(leftSelection:true,isReady:true)
        }
        if find(["最佳奖励","最佳獎勵","bestrewards","toprewards"]) != nil { return ArenaScan(isRewards:true) }
        if let h = find(["选择英雄","选择一位英雄","选择你的英雄","选择一个英雄","chooseahero","chooseyourhero","choosehero","pickahero"]) {
            return heroScan(h,lines:lines,aspect:aspect)
        }
        if let h = find(["includedcards","包含的卡牌","包含卡牌","附带卡牌","包含以下卡牌","包含的牌","配套卡牌"]) {
            result.stage = .package
            let b = h.box
            // The package list is centered on the board. Shadow, animation
            // and hover change the OCR bounding box, not the three slots.
            let field = min(1-contentTop,aspect*0.75)
            let full = abs(b.midX-0.5) < 0.045 && abs(b.midY-(0.5+contentTop/2-field*0.255)) < 0.045
            let pitch = full ? field*0.0464 : (h.name.first?.isASCII == true ? b.width*aspect*0.265 : b.height*2.12)
            let x = full ? 0.5+field*0.299/aspect : b.midX+pitch/aspect*6.38
            let y = full ? (1+contentTop)/2-field*0.198 : b.midY+pitch*1.31
            result.spacing = pitch
            for slot in 0..<3 {
                let cy = y + CGFloat(slot)*pitch
                let row = lines.filter {
                    abs($0.box.midY-b.midY-pitch*(1.30+CGFloat(slot))) < pitch*0.46 && abs($0.box.midX-b.midX) < pitch/aspect*1.85 &&
                    $0.name.contains(where:\.isLetter)
                }.sorted { $0.box.minX < $1.box.minX }
                result.anchors.append(.init(x:x,y:cy))
                result.ids.append(row.isEmpty ? nil : lookup(row.map(\.name).joined()))
            }
            return result
        }
        if find(["iscard5cards","edityourdeck","移除5张","弃掉5张","弃置5张","删除5张","编辑你的套牌","编辑套牌","移除五张","弃掉五张"]) != nil {
            result.stage = .discard
            // Editing progress is transient. Only a deck snapshot confirms the actual cuts.
            let counts = Set(lines.compactMap { line -> Int? in
                guard line.box.midY > 0.78, line.box.midX > 0.5 else { return nil }
                let text = line.text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
                guard text.hasSuffix("/30"), let n = Int(text.dropLast(3)), (30...35).contains(n) else { return nil }
                return n
            })
            if counts.count == 1 { result.editingCount = counts.first }
            return result
        }
        if let h = find(["传说团队","傳說團隊","legendarygroup","legendaryteam","legendarypackage"]) {
            var legend = legendaryScan(h,lines:lines,aspect:aspect)
            openingDeck(lines,aspect:aspect,contentTop:contentTop,readRows:false,scan:&legend)
            return legend
        }
        let redraftKeys = ["draftanewcard","补选","重新选牌","选取新卡牌","选择新卡牌","选择一张新","选择新的卡牌"]
        let redraftLines = top.filter { l in
            redraftKeys.contains { l.name.contains($0) } || l.text.contains("/5")
        }
        // The small top strip "选择新卡牌" and the big heading both match the dictionary.
        // Picking whichever came first made the geometry depend on OCR order: the small
        // strip gave a tiny gap → no card-name candidates → anchors fell back to 0.30
        // (on top of the card). Prefer the largest heading (fallback: longest text).
        let redraft = redraftLines.max { a,b in
            if a.name.count != b.name.count { return a.name.count < b.name.count }
            return a.box.height < b.box.height
        }
        let pickHeading = find(["chooseacard","挑选一张牌","选择一张卡牌","选择一张牌","选择卡牌","选择一张卡","挑选卡牌","选取一张牌","为你的套牌选择","为你的套牌选取"])
        guard let h = redraft ?? pickHeading else { return result }
        result.stage = redraft != nil || redrafting ? .redraft : .pick
        if result.stage == .pick { openingDeck(lines,aspect:aspect,contentTop:contentTop,readRows:verifyOpening,scan:&result) }
        if redraft != nil {
            if let slashLine = redraftLines.first(where: { $0.text.contains("/") }),
               let slash = slashLine.text.firstIndex(of:"/") {
                result.progress = slashLine.text[..<slash].last(where:\.isNumber)?.wholeNumberValue
            }
        } else if let slash = h.text.firstIndex(of:"/") {
            result.progress = h.text[..<slash].last(where:\.isNumber)?.wholeNumberValue
        }
        let b = h.box
        result.heading = CGPoint(x:b.midX,y:b.midY)
        let field = min(1-contentTop,aspect*0.75)
        let boardX = 0.5-field*0.164/aspect
        // In a full game window the three slots share one board coordinate
        // system. The title and card-name bounding boxes jitter independently.
        // Keep the relative fallback below for cropped images.
        let boardPick = result.stage == .pick && abs(b.midX-boardX) < 0.045 &&
            abs(b.midY-((1+contentTop)/2-field*0.34)) < 0.06
        if result.stage == .redraft || boardPick {
            // The ribbon and the panels are fixed in the board viewport. The
            // heading can include the progress suffix or split into three boxes.
            let center = CGPoint(x:boardPick ? boardX : 0.5-field*0.17/aspect,y:(1+contentTop)/2)
            let pitch = field*(boardPick ? 0.26 : 0.2645)/aspect
            let ribbon = center.y-field*0.118
            result.spacing = pitch
            for index in -1...1 {
                let x = center.x + CGFloat(index)*pitch
                let y = boardPick ? 0.5+field*0.1 : center.y+field*0.099
                result.anchors.append(CGPoint(x:x,y:y))
                let candidates = lines.filter {
                    abs($0.box.midX-x) < pitch*0.32 && abs($0.box.midY-ribbon) < pitch*aspect*0.14
                }.sorted { abs($0.box.midY-ribbon) < abs($1.box.midY-ribbon) }
                result.ids.append(candidates.lazy.compactMap { draftCard($0,lines:lines,x:x,pitch:pitch,aspect:aspect,frame:frame) }.first)
            }
            return result
        }
        let english = h.name.first?.isASCII == true
        // Chinese full-width draft prompts retain a fixed glyph advance. Vision
        // includes a varying amount of shadow in their height, moving the old
        // anchors over the hero portrait and sometimes matching rules text.
        if h.name.hasPrefix("为你的套牌") && h.name.count >= 9 {
            let pitch = b.width * 8.45 / CGFloat(h.name.count)
            let center = b.midX
            if (0.06...0.36).contains(pitch) {
                result.spacing = pitch
                let rowY = b.midY+pitch*aspect*0.89
                var names = [CGFloat]()
                for i in -1...1 {
                    let x = center + CGFloat(i)*pitch
                    let candidates = lines.filter {
                        abs($0.box.midX-x) < pitch*0.32 &&
                        (0.70...1.01).contains(($0.box.midY-b.midY)/(pitch*aspect))
                    }.sorted { abs($0.box.midY-rowY) < abs($1.box.midY-rowY) }
                    let match = candidates.lazy.compactMap { line in draftCard(line,lines:lines,x:x,pitch:pitch,aspect:aspect,frame:frame).map { ($0,line.box.midY) } }.first
                    result.ids.append(match?.0)
                    if let match { names.append(match.1) }
                }
                let baseline = names.isEmpty ? rowY : names.sorted()[names.count/2]
                let y = min(0.94,baseline+pitch*aspect*0.80)
                result.anchors = (-1...1).map { CGPoint(x:center+CGFloat($0)*pitch,y:y) }
                return result
            }
        }
        let gap = english ? b.width*1.65 : b.height*12.5/aspect
        result.spacing = gap
        let y = min(0.94,b.midY+gap*aspect*1.60)
        for i in -1...1 {
            let x = b.midX + CGFloat(i)*gap
            let xTol = gap * 0.30
            let candidates = lines.filter {
                let offset = ($0.box.midY-b.midY)/(gap*aspect)
                return abs($0.box.midX-x) < xTol && offset > 0.51 && offset < 1.28 && $0.name.count >= 2
            }.sorted { u,v in
                func score(_ l: ArenaVision.Line) -> CGFloat {
                    let offset = (l.box.midY-b.midY)/(gap*aspect)
                    return abs(l.box.midX-x)/xTol + abs(offset-0.83)
                }
                return score(u) < score(v)
            }
            result.ids.append(candidates.lazy.compactMap { draftCard($0,lines:lines,x:x,pitch:gap,aspect:aspect,frame:frame) }.first)
            result.anchors.append(CGPoint(x:x,y:y))
        }
        return result
    }
}
