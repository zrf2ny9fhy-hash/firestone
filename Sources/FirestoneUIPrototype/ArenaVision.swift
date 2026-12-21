import Vision
import AppKit

enum ArenaStage:String { case idle, hero, pick, redraft, package, discard }
struct ArenaScan:Equatable {
    var stage = ArenaStage.idle
    var progress:Int?
    var anchors = [CGPoint]()
    var ids = [String?]()
    var spacing:CGFloat = 0
    var heading = CGPoint.zero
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
    init(catalog:[String:RefCard]) {
        var index = [String:String]()
        for card in catalog.values.sorted(by:{$0.id < $1.id}) where card.type.uppercased() != "ENCHANTMENT" {
            for label in [card.name,card.nameEN].compactMap({$0}) {
                let key = Self.normalize(label)
                if index[key] == nil || card.isArena { index[key] = card.id }
            }
        }
        names = index
    }
    func lookup(_ key:String) -> String? {
        if let exact = names[key] { return exact }
        guard key.count >= 9 else { return nil }
        let matches = names.lazy.filter { k,_ in
            k.count == key.count && zip(k,key).filter { $0 != $1 }.count == 1
        }.prefix(2).map(\.value)
        return matches.count == 1 ? matches.first : nil
    }

    func read(_ cg:CGImage) -> ArenaScan {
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
        return classify(lines,aspect:CGFloat(cg.width)/CGFloat(cg.height))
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
    func classify(_ lines:[Line],aspect:CGFloat) -> ArenaScan {
        var result = ArenaScan()
        let top = lines.filter { $0.box.midY < 0.55 }
        func find(_ keys:[String]) -> Line? {
            top.first { line in keys.contains { line.name.contains($0) } }
        }
        if let h = find(["选择英雄","选择一位英雄","选择你的英雄","选择一个英雄","chooseahero","chooseyourhero","choosehero","pickahero"]) {
            return heroScan(h,lines:lines,aspect:aspect)
        }
        if let h = find(["includedcards","包含的卡牌","包含卡牌","附带卡牌","包含以下卡牌","包含的牌","配套卡牌"]) {
            result.stage = .package
            let b = h.box
            let pitch = h.name.first?.isASCII == true ? b.width*aspect*0.265 : b.height*2.12
            let rows = lines.filter { l in
                l.box.midY > b.midY+pitch && l.box.midY < b.midY+pitch*6.9 &&
                abs(l.box.midX-b.midX) < pitch/aspect*1.85 && l.name.count >= 2 &&
                l.name.contains(where:\.isLetter)
            }.sorted { $0.box.midY < $1.box.midY }
            result.spacing = pitch
            for row in rows {
                if let last = result.anchors.last, row.box.midY-last.y < pitch*0.58 { continue }
                result.anchors.append(CGPoint(x:b.midX+pitch/aspect*6.38,y:row.box.midY))
                result.ids.append(lookup(row.name))
            }
            return result
        }
        if find(["iscard5cards","edityourdeck","移除5张","弃掉5张","弃置5张","删除5张","编辑你的套牌","编辑套牌","移除五张","弃掉五张"]) != nil {
            result.stage = .discard
            return result
        }
        let redraft = find(["draftanewcard","补选","重新选牌","选取新卡牌","选择新卡牌","选择一张新","选择新的卡牌","为你的套牌选择","为你的套牌选取"])
            ?? top.first { $0.text.contains("/5") && $0.box.midY < 0.36 }
        guard let h = redraft ?? find(["chooseacard","挑选一张牌","选择一张卡牌","选择一张牌","选择卡牌","选择一张卡","挑选卡牌","选取一张牌"]) else { return result }
        result.stage = redraft == nil ? .pick : .redraft
        if let slash = h.text.firstIndex(of:"/") { result.progress = h.text[..<slash].last(where:\.isNumber)?.wholeNumberValue }
        let b = h.box
        result.heading = CGPoint(x:b.midX,y:b.midY)
        let english = h.name.first?.isASCII == true
        let gap = english ? b.width*(redraft == nil ? 1.65 : 0.593) : b.height*(redraft == nil ? 12.5 : 10)/aspect
        result.spacing = gap
        let y = min(0.94,b.midY+gap*aspect*(redraft == nil ? 1.60 : 1.595))
        for i in -1...1 {
            let x = b.midX + CGFloat(i)*gap - (redraft == nil ? 0 : gap*0.06)
            let candidates = lines.filter {
                let offset = ($0.box.midY-b.midY)/(gap*aspect)
                return abs($0.box.midX-x) < gap*0.30 && offset > 0.51 && offset < 1.28 && $0.name.count >= 2
            }.sorted { abs(($0.box.midY-b.midY)/(gap*aspect)-0.83) < abs(($1.box.midY-b.midY)/(gap*aspect)-0.83) }
            result.ids.append(candidates.lazy.compactMap { lookup($0.name) }.first)
            result.anchors.append(CGPoint(x:x,y:y))
        }
        return result
    }
}
