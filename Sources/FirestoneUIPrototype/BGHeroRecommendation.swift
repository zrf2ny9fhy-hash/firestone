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
  var matches: Int

  static func resolve(id:String, stat:BGImport.Stat?, scale:BGHeroScale,
                      history:[BGGame], tribes:[String]) -> Self {
    let places = history.filter { $0.hero == id }.compactMap(\.placement)
    let seen = history.filter { $0.offers.contains(id) }
    let picks = seen.filter { $0.hero == id }.count
    var rate = stat?.pickRate
    if rate == nil, let total = stat?.totalOffered, total > 0, let picked = stat?.totalPicked {
      rate = 100 * Double(picked) / Double(total)
    }
    if stat == nil && !seen.isEmpty { rate = 100 * Double(picks) / Double(seen.count) }
    let effects = (stat?.tribeStats ?? []).filter { tribes.contains($0.tribe) }
      .compactMap(\.impactAveragePosition)
    return Self(grade:scale.grade(stat), average:stat?.average ?? bgAvg(places), pick:rate,
                impact:effects.isEmpty ? nil : effects.reduce(0,+), places:places,
                imported:stat != nil, matches:stat?.games ?? places.count)
  }
}

enum BGOfferLayout {
  static func frame(in area:CGRect, slot:Int, count:Int, percent:Double) -> CGRect {
    let h = area.height
    let spacing = min(h * 0.315,area.width / CGFloat(max(1,count)))
    let mid = area.midX + (CGFloat(slot) - CGFloat(count-1)/2) * spacing
    let width = min(spacing * 0.92, h * 0.182 * min(1.5,max(0.5,percent/100)))
    let height = width * 79 / 168
    return CGRect(x:mid-width/2,y:area.maxY-h*0.726-height,width:width,height:height)
  }
}

struct BGHeroMedals: View {
  let places: [Int]
  let duo: Bool
  var body: some View {
    HStack(spacing:4) {
      let limits = [duo ? 4 : 8,duo ? 2 : 4,1]
      ForEach(0..<3,id:\.self) { i in
        let done = places.contains { $0 <= limits[i] }
        let label = ["已使用",duo ? "前二" : "前四","第一"][i]
        Image(systemName:["shield.fill","star.fill","crown.fill"][i])
          .font(.system(size:9,weight:.bold)).foregroundStyle(done ? BGInk.gold : BGInk.light.opacity(0.4))
          .frame(width:16,height:16).background(BGInk.plum,in:Circle())
          .overlay(Circle().stroke(done ? BGInk.gold : BGInk.muted,lineWidth:0.7))
          .help("本机记录 · "+label+(done ? " ✓" : " –"))
      }
    }
  }
}

struct BGHeroRecommendationView: View {
  let value: BGHeroRecommendation
  let duo: Bool
  let showStats: Bool
  let showMedals: Bool
  var body: some View {
    VStack(spacing:3) {
      if showStats {
        HStack(spacing:4) {
          metric("评级",value.grade,color:BGHeroScale.color(value.grade),large:true)
          metric("均排名",bgNum(value.average),color:BGInk.gold)
          metric("选取率",value.pick.map { bgNum($0,1)+"%" } ?? "–",color:BGInk.gold)
        }
      }
      HStack(spacing:6) {
        if showMedals { BGHeroMedals(places:value.places,duo:duo) }
        if showStats {
          Text(value.imported ? "种族影响" : "本机样本")
          Text(value.imported ? (value.impact.map { String(format:"%+.2f",$0) } ?? "–") : "\(value.matches) 局")
            .foregroundStyle(value.impact.map { $0 < 0 ? FS.win : ($0 > 0 ? FS.loss : BGInk.gold) } ?? BGInk.gold)
        }
      }.font(FSFont.ui(10,weight:.medium)).foregroundStyle(BGInk.light)
        .padding(.horizontal,7).frame(height:21).background(BGInk.base.opacity(0.96),in:Capsule())
    }.frame(width:168,height:79,alignment:.top)
  }
  private func metric(_ label:String,_ text:String,color:Color,large:Bool=false) -> some View {
    VStack(spacing:0) {
      Text(label).font(FSFont.ui(10)).foregroundStyle(BGInk.light)
      Text(text).font(FSFont.ui(large ? 21 : 14,weight:.bold)).monospacedDigit().foregroundStyle(color)
        .lineLimit(1).minimumScaleFactor(0.68).frame(width:44,height:20)
    }.frame(width:51,height:51)
      .background(RadialGradient(colors:[BGInk.plum,BGInk.base],center:.center,
                                 startRadius:0,endRadius:28),in:Circle())
      .overlay(Circle().strokeBorder(color.opacity(large ? 0.98 : 0.72),lineWidth:large ? 2 : 1))
      .overlay(Circle().strokeBorder(BGInk.light.opacity(0.22),lineWidth:0.7).padding(3))
  }
}
