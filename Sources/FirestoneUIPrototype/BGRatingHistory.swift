import SwiftUI
import Charts

struct BGRatingHistory: View {
  let games:[BGGame]
  let byDay:Bool
  let open:(BGGame)->Void
  @EnvironmentObject private var lib:ReferenceLibraryBackend
  @State private var hovered:Int?
  private let ink = Color(hex:0xDA82BE)

  static func series(_ games:[BGGame],byDay:Bool,calendar:Calendar = .current) -> [BGGame] {
    let rated = games.filter { $0.ratingAfter != nil }.sorted { $0.start < $1.start }
    guard byDay else { return rated }
    var days:[Date:BGGame] = [:]
    for game in rated { days[calendar.startOfDay(for:game.start)] = game }
    return days.keys.sorted().compactMap { days[$0] }
  }

  var body:some View {
    let points = Self.series(games,byDay:byDay)
    let recent = BGHeroMetric.replays(games).prefix(10)
    GeometryReader { bounds in
      HStack(alignment:.top,spacing:16) {
        if points.isEmpty {
          ModeEmptyState(arena:false,subtitle:"等待识别战棋大厅分数或补录历史积分")
        } else {
          plot(points).padding(16).background(Color.white.opacity(0.04))
        }
        VStack(alignment:.leading,spacing:12) {
          Text("最近 \(recent.count) 次回放").font(FSFont.ui(14,weight:.medium))
          FSPageScroll {
            LazyVStack(spacing:3) {
              ForEach(recent) { game in
                Button { open(game) } label: {
                  HStack(spacing:6) {
                    BGPortrait(hero:game.hero,width:31)
                    VStack(alignment:.leading,spacing:4) {
                      Text(lib.bgName(game.hero)).lineLimit(1).foregroundStyle(FS.accent)
                      Text(game.start.formatted(date:.numeric,time:.shortened)).foregroundStyle(FS.textDim)
                    }
                    Spacer(minLength:2)
                    Text(game.placementLabel)
                    Text(bgDelta(game.change)).foregroundStyle((game.change ?? 0) < 0 ? FS.loss : FS.win)
                    Image(systemName:"play.fill").foregroundStyle(ink)
                  }.padding(6).background(Color.white.opacity(0.04)).contentShape(Rectangle())
                }.buttonStyle(.plain).help("观看回放")
              }
            }
          }
        }.padding(10).frame(width:min(350,max(248,bounds.size.width * 0.29)),height:bounds.size.height,alignment:.topLeading)
          .background(Color.white.opacity(0.045))
      }.frame(width:bounds.size.width,height:bounds.size.height)
    }.onChange(of:points.map(\.id)) { _ in hovered = nil }
  }

  private func plot(_ points:[BGGame]) -> some View {
    let values = points.compactMap(\.ratingAfter)
    let low = max(0,(values.min() ?? 0)-50)
    let high = (values.max() ?? 0)+50
    return Chart {
      ForEach(values.indices,id:\.self) { i in
        AreaMark(x:.value("场次",i+1),yStart:.value("基线",low),yEnd:.value("积分",values[i]))
          .foregroundStyle(LinearGradient(colors:[ink.opacity(0.55),ink.opacity(0.03)],startPoint:.top,endPoint:.bottom))
        LineMark(x:.value("场次",i+1),y:.value("积分",values[i])).foregroundStyle(ink)
        if hovered == i || values.count == 1 {
          PointMark(x:.value("场次",i+1),y:.value("积分",values[i])).foregroundStyle(FS.accent)
        }
      }
      if let hovered, values.indices.contains(hovered) {
        RuleMark(x:.value("场次",hovered+1)).foregroundStyle(ink.opacity(0.6))
      }
    }
    .chartYScale(domain:low...high)
    .chartXScale(domain:0.8...(Double(values.count)+0.2))
    .chartYAxis { AxisMarks(position:.leading) }
    .chartXAxis { AxisMarks(values:.automatic(desiredCount:min(values.count,10))) }
    .chartOverlay { proxy in
      GeometryReader { geo in
        let area = geo[proxy.plotAreaFrame]
        Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
          guard case .active(let location) = phase, area.contains(location),
                let x:Double = proxy.value(atX:location.x-area.minX) else { hovered = nil; return }
          hovered = min(values.count-1,max(0,Int(x.rounded())-1))
        }
        if let i = hovered, points.indices.contains(i), let x = proxy.position(forX:i+1) {
          let game = points[i]
          VStack(alignment:.leading,spacing:4) {
            Text(game.start.formatted(date:.numeric,time:.shortened))
            Text(lib.bgName(game.hero)).lineLimit(1)
            Text("积分 \(values[i])   \(bgDelta(game.change))").bold()
          }.padding(8).frame(width:166).background(ink).foregroundStyle(Color(hex:0x2D0921))
            .position(x:min(max(84,area.minX+x),max(84,geo.size.width-84)),y:area.minY+46)
            .allowsHitTesting(false)
        }
      }
    }
  }
}
