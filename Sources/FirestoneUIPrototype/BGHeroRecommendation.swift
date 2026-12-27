import SwiftUI

// Use one tier scale for the entire population, never just the offers on screen.
struct BGHeroScale {
  let mean, deviation: Double
  init(_ stats: [BGImport.Stat]) {
    let values = stats.filter { $0.tier != "–" }.compactMap(\.average).filter { (1...8).contains($0) }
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
  var dataSource:String?
  var offered:Int?
  var preferred = false

  // Compare all candidates in the same mode. Shrink a small sample toward
  // the lobby midpoint with the equivalent of five games.
  static func best(_ offers:[String],stats:[BGImport.Stat],duo:Bool) -> String? {
    guard offers.count >= 2, Set(offers).count == offers.count else { return nil }
    let center = duo ? 2.5 : 4.5
    var scores = [(String,Double)]()
    for id in offers {
      guard let row = stats.first(where:{$0.id == id}), let n = row.games, n >= 3,
            let avg = row.average, (row.duos ?? false) == duo else { return nil }
      scores.append((id,(avg*Double(n)+5*center)/Double(n+5)))
    }
    scores.sort { $0.1 < $1.1 }
    return scores[1].1-scores[0].1 >= 0.1 ? scores[0].0 : nil
  }

  static func resolve(id:String, stat:BGImport.Stat?, scale:BGHeroScale,
                      history:[BGGame], tribes:[String], dataSource:String? = nil) -> Self {
    let places = history.filter { $0.hero == id }.compactMap(\.placement)
    let seen = history.filter { !$0.hero.isEmpty && $0.offers.contains(id) }
    let picks = seen.filter { $0.hero == id }.count
    var rate = stat?.pickRate
    if rate == nil, let total = stat?.totalOffered, total > 0, let picked = stat?.totalPicked {
      rate = 100 * Double(picked) / Double(total)
    }
    if dataSource == nil && stat == nil && !seen.isEmpty { rate = 100 * Double(picks) / Double(seen.count) }
    var matched = Set<String>()
    let effects = (stat?.tribeStats ?? []).compactMap { entry -> Double? in
      guard tribes.contains(entry.tribe), let value = entry.impactAveragePosition,
            abs(value) <= 7, (entry.observations ?? 1) > 0,
            matched.insert(entry.tribe).inserted else { return nil }
      return value
    }
    return Self(grade:scale.grade(stat), average:stat == nil && dataSource == nil ? bgAvg(places) : stat?.average, pick:rate,
                impact:effects.isEmpty ? nil : effects.reduce(0,+)/Double(effects.count), places:places,
                imported:stat != nil, matches:stat == nil && dataSource == nil ? places.count : stat?.games,dataSource:dataSource,offered:stat?.totalOffered)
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
  // Both rows follow the same centred 4:3 play field in AppKit points.
  // Scale the widgets inside their slots, never the distance between heroes.
  static func frame(in area:CGRect, slot:Int, count:Int, percent:Double, zoom:CGFloat = 1) -> CGRect {
    let h = min(area.height,area.width * 0.75)
    let spacing = min(h * 0.315,area.width / CGFloat(max(1,count)))
    let mid = area.midX + (CGFloat(slot) - CGFloat(count-1)/2) * spacing
    let width = min(spacing * 0.92, h * 0.182 * CGFloat(min(1.5,max(0.5,percent/100))) * zoom)
    let height = width * 28 / 168
    return CGRect(x:mid-width*55/168,y:area.midY-h*0.258-height/2,width:width*110/168,height:height)
  }
  static func header(in area:CGRect, slot:Int, count:Int, percent:Double, zoom:CGFloat = 1) -> CGRect {
    let medals = frame(in:area,slot:slot,count:count,percent:percent,zoom:zoom)
    let width = medals.width*168/110
    // The portrait crest starts about 29.7% down the board. Anchor the
    // bottom of the strip above it so larger labels grow upwards.
    let h = min(area.height,area.width * 0.75)
    return CGRect(x:medals.midX-width/2,y:area.midY+h*0.212,width:width,height:width*36/168)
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
  let restore: () -> Void
  var body: some View {
    HStack(spacing:0) {
      metric(value.preferred ? "优选" : "等级",value.grade,BGHeroScale.color(value.grade))
      Divider()
      metric("位次",bgNum(value.average),BGInk.gold)
      Divider()
      metric("选取率",value.pick.map { bgNum($0,1)+"%" } ?? "–",BGInk.gold)
      Divider()
      Button(action:restore) {
        Image(systemName:"questionmark.circle").frame(width:25,height:34).contentShape(Rectangle())
      }.buttonStyle(.plain).help("展开英雄详情")
    }.font(FSFont.ui(9)).foregroundStyle(BGInk.light).frame(width:168,height:36)
      .background(BGInk.glass.opacity(0.97),in:RoundedRectangle(cornerRadius:9))
  }
  private func metric(_ label:String,_ text:String,_ color:Color) -> some View {
    VStack(spacing:1) {
      Text(label)
      Text(text).font(FSFont.ui(10,weight:.semibold)).monospacedDigit().foregroundStyle(color)
    }.frame(maxWidth:.infinity).accessibilityElement(children:.combine)
  }
}

struct BGHeroHover: View {
  let name:String
  let value:BGHeroRecommendation
  let distribution:[Double]
  var body: some View {
    VStack(alignment:.leading,spacing:9) {
      HStack {
        Text(name).font(FSFont.ui(13,weight:.bold)).foregroundStyle(BGInk.gold)
        Spacer()
        Text(value.grade).foregroundStyle(BGHeroScale.color(value.grade))
      }
      HStack {
        Text("平均位次 "+bgNum(value.average))
        Spacer()
        Text("选取率 "+(value.pick.map { bgNum($0,1)+"%" } ?? "–"))
      }
      if [4,8].contains(distribution.count) && distribution.reduce(0,+) > 0 {
        let total = distribution.reduce(0,+)
        let values = distribution.map { $0*100/total }
        BGDistribution(values:values).frame(maxWidth:.infinity).padding(5).background(.white.opacity(0.06))
        HStack {
          Text("吃鸡率 "+bgNum(values[0],1)+"%")
          Spacer()
          Text((distribution.count == 4 ? "前二率 " : "前四率 ")+bgNum(values.prefix(distribution.count/2).reduce(0,+),1)+"%")
        }
      } else { Text("暂无名次分布") }
      Text((value.dataSource ?? (value.imported ? "统计源" : "本地")) + " · " + (value.matches.map(BGTable.comma) ?? "–") + " 场")
        .foregroundStyle(BGInk.light).font(FSFont.ui(10)).lineLimit(2).minimumScaleFactor(0.78)
      if let n = value.offered { Text("提供 "+String(n)+" 次").font(FSFont.ui(10)) }
      if let impact = value.impact { Text(String(format:"种族平均名次差（负值更好）  %+.2f",impact)) }
    }.font(FSFont.ui(11)).foregroundStyle(.white).padding(12).frame(width:265)
      .background(BGInk.glass).overlay(Rectangle().stroke(BGInk.muted))
  }
}
