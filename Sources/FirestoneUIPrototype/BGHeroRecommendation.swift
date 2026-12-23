import SwiftUI

// Use one tier scale for the entire population, never just the offers on screen.
struct BGHeroScale {
  let mean, deviation: Double
  init(_ stats: [BGImport.Stat]) {
    let values = stats.compactMap(\.average).filter { (1...8).contains($0) }
    let divisor = Double(max(1, values.count))
    let center = values.reduce(0,+) / divisor
    mean = center
    deviation = sqrt(values.reduce(0) { $0 + ($1-center)*($1-center) } / divisor)
  }
  func grade(_ row: BGImport.Stat?) -> String {
    if let tier = row?.tier?.uppercased(), !tier.isEmpty { return tier }
    guard let avg = row?.average, (1...8).contains(avg), deviation > 0 else { return "–" }
    switch (avg-mean)/deviation {
    case ..<(-3): return "S"
    case ..<(-1.5): return "A"
    case ..<0: return "B"
    case ..<1: return "C"
    case ..<2: return "D"
    default: return "E"
    }
  }
  static func color(_ tier:String) -> Color {
    let hex: [String:UInt32] = ["S":0xb5bcfb,"A":0xf394d2,"B":0xa2e5b3,"C":0xffbd55,
                             "D":0xff7778,"E":0xef9769]
    return Color(hex:hex[tier] ?? 0xDDA9CC)
  }
}

struct BGHeroRecommendation {
  var grade: String
  var average: Double?
  var pick: Double?
  var impact: Double?
  var places: [Int]
  var imported: Bool
  var matches: Int?

  static func resolve(id:String, stat:BGImport.Stat?, scale:BGHeroScale,
                      history:[BGGame], tribes:[String]) -> Self {
    let places = history.filter { $0.hero == id }.compactMap(\.placement)
    let seen = history.filter { !$0.hero.isEmpty && $0.offers.contains(id) }
    let picks = seen.filter { $0.hero == id }.count
    var rate = stat?.pickRate
    if rate == nil, let total = stat?.totalOffered, total > 0, let picked = stat?.totalPicked {
      rate = 100 * Double(picked) / Double(total)
    }
    if stat == nil && !seen.isEmpty { rate = 100 * Double(picks) / Double(seen.count) }
    let effects = (stat?.tribeStats ?? []).filter { tribes.contains($0.tribe) }
      .compactMap(\.impactAveragePosition)
    return Self(grade:scale.grade(stat), average:stat == nil ? bgAvg(places) : stat?.average, pick:rate,
                impact:effects.isEmpty ? nil : effects.reduce(0,+), places:places,
                imported:stat != nil, matches:stat == nil ? places.count : stat?.games)
  }
}

// Minimize and dismiss only affect this pick. Polling and rerolls keep the
// selected mode, while each new game honors the saved launch preference.
struct BGHeroPanelState {
  enum Mode { case expanded, minimized, dismissed }
  var mode: Mode = .dismissed
  private var gameID = ""
  private var picking = false

  mutating func enter(gameID:String, picking:Bool, autoOpen:Bool) {
    guard self.gameID != gameID || self.picking != picking else { return }
    self.gameID = gameID
    self.picking = picking
    mode = picking ? (autoOpen ? .expanded : .minimized) : .dismissed
  }

  mutating func toggle() {
    if mode == .expanded { mode = picking ? .minimized : .dismissed }
    else { mode = .expanded }
  }
}

enum BGOfferLayout {
  static func frame(in area:CGRect, slot:Int, count:Int, percent:Double) -> CGRect {
    let h = area.height
    let spacing = min(h * 0.315,area.width / CGFloat(max(1,count)))
    let mid = area.midX + (CGFloat(slot) - CGFloat(count-1)/2) * spacing
    let width = min(spacing * 0.92, h * 0.182 * min(1.5,max(0.5,percent/100)))
    let height = width * 56 / 168
    return CGRect(x:mid-width/2,y:area.maxY-h*0.726-height,width:width,height:height)
  }
}

private struct BGSelectionSeal: View {
  var body: some View {
    ZStack {
      Image(systemName:"seal.fill")
        .resizable().foregroundStyle(LinearGradient(colors:[Color(hex:0xE7CFFF),Color(hex:0x734EAC),
          Color(hex:0xF8D1FA)],startPoint:.topLeading,endPoint:.bottomTrailing))
      Circle().fill(RadialGradient(colors:[Color(hex:0xFFF287),Color(hex:0xFFAD32),Color(hex:0x963716)],
                                    center:.topLeading,startRadius:1,endRadius:17))
        .overlay(Circle().strokeBorder(Color(hex:0xFCD590),lineWidth:0.9)).padding(3)
      Path { path in
        for i in 0...72 {
          let t = CGFloat(i)/72
          let a = t * 3.3 * .pi - 1.25
          let r = 0.3 + 6.3*t
          let point = CGPoint(x:11+r*cos(a),y:11+r*sin(a))
          if i == 0 { path.move(to:point) } else { path.addLine(to:point) }
        }
      }.stroke(Color(hex:0x974314),style:StrokeStyle(lineWidth:1.45,lineCap:.round))
      Image(systemName:"sparkle").font(.system(size:5)).foregroundStyle(Color(hex:0xFFF2AE)).offset(x:8,y:-6)
    }.frame(width:22,height:22)
  }
}

struct BGHeroMedals: View {
  let places: [Int]
  let duo: Bool
  var body: some View {
    HStack(spacing:7) {
      let limits = [duo ? 4 : 8,duo ? 2 : 4,1]
      ForEach(0..<3,id:\.self) { i in
        let done = places.contains { $0 <= limits[i] }
        let label = ["已使用",duo ? "前二" : "前四","第一"][i]
        BGSelectionSeal()
          .shadow(color:Color(hex:0xC178FF).opacity(done ? 0.85 : 0.25),radius:3)
          .opacity(done ? 1 : 0.38)
          .help("本机记录 · "+label+(done ? " ✓" : " –"))
          .accessibilityLabel(label+(done ? "，已达成" : "，暂无记录"))
      }
    }
  }
}

struct BGHeroRecommendationView: View {
  let value: BGHeroRecommendation
  private let rim = LinearGradient(colors:[Color(hex:0xFFE6AC),Color(hex:0x9F6347),Color(hex:0xFFCF79)],
                                   startPoint:.top,endPoint:.bottom)
  var body: some View {
    HStack(spacing:4) {
      metric("评级",value.grade,color:BGHeroScale.color(value.grade),large:true)
      metric("均排名",bgNum(value.average),color:BGInk.gold)
      metric("选取率",value.pick.map { bgNum($0,1)+"%" } ?? "–",color:BGInk.gold)
    }.frame(width:168,height:56)
  }

  private func metric(_ label:String,_ text:String,color:Color,large:Bool=false) -> some View {
    VStack(spacing:0) {
      Text(label).font(FSFont.ui(10,weight:.medium)).foregroundStyle(Color(hex:0xF0D1E9))
      Text(text).font(FSFont.ui(large ? 19 : 13,weight:.bold)).monospacedDigit().foregroundStyle(color)
        .lineLimit(1).minimumScaleFactor(0.7).frame(width:42,height:18)
    }.frame(width:51,height:51)
      .background(RadialGradient(colors:[Color(hex:0x62204B),Color(hex:0x26051F),Color(hex:0x15041A)],
                                 center:.top,startRadius:0,endRadius:54),in:Circle())
      .overlay(Circle().strokeBorder(rim,lineWidth:1.5))
      .overlay(Circle().strokeBorder(color.opacity(large ? 0.8 : 0.34),lineWidth:1).padding(3))
      .shadow(color:Color.black.opacity(0.70),radius:1.5,y:1)
      .accessibilityElement(children:.combine)
  }
}
