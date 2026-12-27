import Charts
import SwiftUI

func bgAvg(_ numbers: [Int]) -> Double? {
  numbers.isEmpty ? nil : numbers.map(Double.init).reduce(0, +) / Double(numbers.count)
}
func bgNum(_ number: Double?, _ precision: Int = 2) -> String {
  guard let number, number.isFinite else { return "–" }
  return String(format: "%.*f", precision, number)
}
func bgDelta(_ v: Int?) -> String { v.map { $0 > 0 ? "+\($0)" : "\($0)" } ?? "–" }
func bgRate(_ places: [Int], _ top: Int) -> String {
  places.isEmpty
    ? "–" : bgNum(Double(places.filter { $0 <= top }.count) * 100 / Double(places.count), 1) + "%"
}
struct BGPortrait: View {
  let hero: String
  var width: CGFloat = 42
  var hp: Int?
  private var displayedHealth: Int {
    if let hp { return hp }
    guard width >= 32 else { return 0 }
    let cards = ZhCardIndex.shared.cards
    return cards[hero]?.health ?? cards[hero.components(separatedBy:"_SKIN_")[0]]?.health ?? 0
  }
  var body: some View {
    BGHeroPortraitView(
      image: BGHeroArtStore.heroImage(heroID: hero), name: hero, health: displayedHealth, width: width,
      height: width * 1.16
    )
    .frame(width: width, height: width * 1.16)
  }
}
struct BGPiece: View {
  let unit: BGUnit
  var size: CGFloat = 44
  var replay = false
  var body: some View {
    // Zoom the square before clipping it to the exact bounds of the oval.
    // An inset square mask leaves gaps above the portrait and protrudes at the sides.
    let side = size * 1.18 * 1.3
    CardArtView(cardID: unit.card, height: side)
      .frame(width: side, height: side)
      .frame(width: size, height: size * 1.18)
      .background(Color(hex: 0x3b092d))
      .clipShape(Ellipse())
      .overlay(
        Ellipse().stroke(
          unit.golden ? FS.accent : unit.taunt ? FS.textBright : FS.tabInactive,
          lineWidth: unit.golden ? min(3, size * 0.085) : min(1, size * 0.045))
      )
      .shadow(color: unit.shield ? .yellow : .clear, radius: 6)
      .overlay(alignment: .bottom) {
        HStack(spacing: 0) {
          Text(String(unit.attack)).foregroundStyle(replay ? Color.white : FS.win)
          Spacer(minLength: size * 0.05)
          Text(String(unit.health)).foregroundStyle(FS.textBright)
        }.font(FSFont.ui(min(size * 0.38, max(8, size * 0.25)), weight: .bold))
          .lineLimit(1).minimumScaleFactor(size < 24 ? 0.45 : 0.6)
          .shadow(color: .black, radius: 1)
          .background(Color.black.opacity(0.6), in: Capsule()).offset(y: 2)
      }
  }
}
struct BGLineup: View {
  let units: [BGUnit]
  var size: CGFloat = 44
  var replay = false
  var spacing: CGFloat = 5
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var body: some View {
    HStack(spacing: spacing) {
      ForEach(units) { u in
        BGPiece(unit: u, size: size, replay: replay).help(
          lib.bgName(u.card) + " · " + String(u.attack) + "/" + String(u.health))
      }
      if units.isEmpty { Text("–").foregroundStyle(FS.textDim) }
    }
  }
}
struct BGDistribution: View {
  var values: [Double]
  var body: some View {
    HStack(alignment: .bottom, spacing: 3) {
      let hasData = [4,8].contains(values.count) && values.contains { $0 > 0 }
      if !hasData { Text("–").frame(height:52).help("暂无名次样本") }
      ForEach(0..<(hasData ? values.count : 0), id: \.self) { i in
        let v = values[i]
        VStack(spacing: 1) {
          Rectangle().fill(Color(hex: 0xc79bce)).frame(maxWidth: 26).frame(
            height: 36 * CGFloat(v / max(1, values.max() ?? 1)))
          Text(String(i + 1)).font(FSFont.ui(9))
        }.help(bgNum(v, 1) + "%")
      }
    }.frame(height: 52, alignment: .bottom)
  }
}
struct BGSeries: View {
  var values: [Double]
  var comparison: [Double] = []
  var label = "Current run"
  var body: some View {
    VStack(alignment: .leading) {
      HStack {
        if !comparison.isEmpty { Text("● Average for hero").foregroundStyle(FS.tabInactive) }
        Text("● " + label).foregroundStyle(FS.accent)
      }
      Chart {
        ForEach(values.indices, id: \.self) { i in
          LineMark(
            x: .value("Turn", i + 1), y: .value("Value", values[i]), series: .value("Line", 0)
          ).foregroundStyle(FS.accent)
          if values.count == 1 {
            PointMark(x: .value("Turn", i + 1), y: .value("Value", values[i])).foregroundStyle(
              FS.accent)
          }
        }
        ForEach(comparison.indices, id: \.self) { i in
          LineMark(
            x: .value("Turn", i + 1), y: .value("Value", comparison[i]), series: .value("Line", 1)
          ).foregroundStyle(FS.tabInactive)
        }
      }.chartYAxis { AxisMarks(position: .leading) }
        .chartPlotStyle { $0.background(Color.black.opacity(0.21)) }
        .overlay {
          if values.isEmpty && comparison.isEmpty {
            Text("No recorded data").foregroundStyle(FS.textDim)
          }
        }
    }.padding(14).background(Color.white.opacity(0.055)).frame(minHeight: 220)
  }
}
struct BGOddsView: View {
  var odds: BGForecast
  var partialTeam = false
  var body: some View {
    HStack(spacing: 5) {
      value("胜", odds.percent(odds.wins), TrackerColors.win)
      value("平", odds.percent(odds.ties), FS.textBright)
      value("负", odds.percent(odds.losses), TrackerColors.loss)
      Divider()
      if partialTeam || (odds.count > 0 && SettingsCenterBackend.shared.flag("bgsEnableSimulationSampleInOverlay")) {
        VStack(spacing:2) {
          Text(partialTeam ? "部分阵容" : (odds.engine.hasPrefix("Firestone") ? "模拟" : "基础估算")).foregroundStyle(BGInk.light)
          Text(String(odds.count)).foregroundStyle(BGInk.gold)
        }.font(FSFont.ui(8)).frame(width:33)
      }
      VStack(alignment:.leading,spacing:2) {
        Text("⚔ " + range(odds.dealt, odds.dealtMin, odds.dealtMax, odds.wins)).foregroundStyle(FS.win)
        Text("⚔ " + range(odds.taken, odds.takenMin, odds.takenMax, odds.losses)).foregroundStyle(FS.loss)
      }.frame(maxWidth:.infinity,alignment:.center)
      VStack(alignment:.leading,spacing:2) {
        Text("☠ " + enemyLethal).foregroundStyle(FS.win)
          .accessibilityLabel("对手死亡概率 " + enemyLethal)
        Text("☠ " + ownLethal).foregroundStyle(FS.loss)
          .accessibilityLabel("自己死亡概率 " + ownLethal)
      }.frame(width:51,alignment:.leading)
    }.font(FSFont.ui(10, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.72).help(
      "☠ 上排为对手死亡概率，下排为自己死亡概率。" + odds.engine + " · " + String(odds.count) + " 次有效推演 · 仅含已知效果，隐藏信息与双打队友可能不完整"
    ).padding(.horizontal,9).frame(width:312,height:44)
      .background(BGInk.glass.opacity(0.93)).overlay(alignment:.bottom) { Rectangle().fill(BGInk.gold.opacity(0.5)).frame(height:1) }
  }
  func value(_ label: String, _ text: String, _ color: Color) -> some View {
    VStack(spacing: 2) {
      Text(label).foregroundStyle(BGInk.light)
      Text(text).foregroundStyle(color).frame(width:40)
    }
  }
  func range(_ total: Int, _ lo: Int, _ hi: Int, _ count: Int) -> String {
    guard count > 0, hi > 0, lo != Int.max else { return "–" }
    return String(format: "%.1f (%d-%d)", Double(total) / Double(count), lo, hi)
  }
  var enemyLethal: String { lethal(odds.kills, odds.count, odds.wins) }
  var ownLethal: String { lethal(odds.deaths, odds.count, odds.losses) }
  private func lethal(_ n: Int, _ count: Int, _ outcomes:Int) -> String {
    count > 0 && outcomes > 0 ? String(format: "%.1f%%", 100 * Double(n) / Double(count)) : "–"
  }
}
struct BGRecap: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var close: () -> Void
  @State private var hover: String?
  @State private var settings = false
  @AppStorage("bgRecapStart") private var start = 0.0
  var body: some View {
    let games = store.results.filter { $0.start.timeIntervalSince1970 >= start }
    let deltas = games.compactMap(\.change)
    VStack(spacing:0) {
      HStack(spacing:8) {
        Text("战绩记录").foregroundStyle(BGInk.light)
        Spacer(minLength:0)
        Button { settings.toggle() } label: { Image(systemName:"gearshape.fill") }
          .popover(isPresented:$settings) { BGSettings(store:store).padding() }
        Button { start = start > 0 ? 0 : Date().timeIntervalSince1970 } label: {
          Image(systemName:"arrow.clockwise")
        }.help("重置统计起点或显示全部")
        Button(action:close) { Image(systemName:"xmark") }
      }.frame(height:22)
      HStack(spacing:5) {
        Text("\(games.count) 场对局")
        Spacer()
        if let rating = store.currentRating {
          BGCrown(duos:store.live?.game.duos ?? (store.lobbyRating == nil && games.first?.duos == true),width:18)
          Text(String(rating)).bold().foregroundStyle(.white).help(store.ratingStatus)
        } else {
          Text("积分 –").foregroundStyle(BGInk.gold).help(store.ratingStatus)
        }
        if !deltas.isEmpty {
          Text(bgDelta(deltas.reduce(0,+))).foregroundStyle(deltas.reduce(0,+) >= 0 ? TrackerColors.win : TrackerColors.loss)
        }
      }.frame(height:31)
      let prefs = SettingsCenterBackend.shared
      if prefs.flag("sessionWidgetShowGroup") {
      ForEach(1...8,id:\.self) { place in
        let group = games.filter { $0.placement == place }
        HStack(spacing:3) {
          Text(String(place)).frame(width:26,alignment:.leading)
          Text(String(group.count)).foregroundStyle(BGInk.gold).frame(width:22)
          ForEach(group.prefix(3)) { g in
            BGPortrait(hero:g.hero,width:21).onHover { hover = $0 ? g.id : nil }.help(lib.bgName(g.hero))
          }
          Spacer(minLength:0)
        }.frame(height:27)
      }
      }
      if !games.isEmpty && prefs.flag("sessionWidgetShowMatches") {
      Divider().padding(.vertical,4)
      let count = min(games.count,Int(prefs.amount("sessionWidgetNumberOfMatchesToShow",5)))
      ScrollView { VStack(spacing:2) {
      ForEach(games.prefix(max(0,count))) { g in
        HStack(spacing:4) {
          BGPortrait(hero:g.hero,width:20)
          Text(lib.bgName(g.hero)).lineLimit(1)
          Spacer(minLength:0)
          Text(g.placement.map { "#"+String($0) } ?? g.placementLabel).foregroundStyle(BGInk.light)
          if let change = g.change {
            Text(bgDelta(change)).foregroundStyle(change < 0 ? TrackerColors.loss : TrackerColors.win)
          } else {
            Text("待核").foregroundStyle(BGInk.light).help("积分未确认，可在战棋设置的本机战绩中补录赛前和赛后积分。")
          }
        }.frame(height:30).onHover { hover = $0 ? g.id : nil }
      }
      } }.frame(height:CGFloat(min(5,count))*32)
      }
    }.font(FSFont.ui(10)).foregroundStyle(BGInk.light).buttonStyle(.plain).padding(.horizontal,7).padding(.vertical,5)
      .background(BGInk.glass.opacity(0.89))
      .popover(
        isPresented: Binding(get: { hover != nil }, set: { if !$0 { hover = nil } }),
        arrowEdge: .trailing
      ) {
        if let game = games.first(where: { $0.id == hover }) {
          VStack(spacing:8) {
            HStack(spacing:10) {
              BGCrown(duos:game.duos,width:20)
              Text(game.placementLabel).foregroundStyle(BGInk.gold)
              Text((game.ratingBefore.map(String.init) ?? "–") + " → " + (game.ratingAfter.map(String.init) ?? "–"))
              Text(bgDelta(game.change)+" 分").foregroundStyle((game.change ?? 0) < 0 ? TrackerColors.loss : TrackerColors.win)
            }.font(FSFont.ui(12,weight:.semibold)).foregroundStyle(BGInk.light)
            BGLineup(units:game.last)
          }.padding(12).background(FS.rail)
        }
      }
  }
}
