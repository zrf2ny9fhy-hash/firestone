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
extension ReferenceLibraryBackend {
  func bgName(_ id: String) -> String {
    heroes.first { $0.id == id }?.name ?? minions.first { $0.id == id }?.name
      ?? (id.isEmpty ? "–" : id)
  }
}
struct BGPortrait: View {
  let hero: String
  var width: CGFloat = 42
  var hp: Int = 0
  var body: some View {
    BGHeroPortraitView(
      image: BGHeroArtStore.heroImage(heroID: hero), name: hero, health: hp, width: width,
      height: width * 1.16
    )
    .frame(width: width, height: width * 1.16)
  }
}
struct BGPiece: View {
  let unit: BGUnit
  var size: CGFloat = 44
  var body: some View {
    CardArtView(cardID: unit.card, height: size * 1.18)
      .frame(width: size, height: size * 1.18).clipShape(Ellipse())
      .overlay(
        Ellipse().stroke(
          unit.golden ? FS.accent : unit.taunt ? FS.textBright : FS.tabInactive,
          lineWidth: unit.golden ? 3 : 1)
      )
      .shadow(color: unit.shield ? .yellow : .clear, radius: 6)
      .overlay(alignment: .bottom) {
        HStack(spacing: 0) {
          Text(String(unit.attack)).foregroundStyle(FS.win)
          Spacer(minLength: 0)
          Text(String(unit.health)).foregroundStyle(FS.textBright)
        }.font(FSFont.ui(max(9, size * 0.25), weight: .bold)).shadow(color: .black, radius: 1)
          .background(Color.black.opacity(0.6), in: Capsule()).offset(y: 2)
      }
  }
}
struct BGLineup: View {
  let units: [BGUnit]
  var size: CGFloat = 44
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var body: some View {
    HStack(spacing: 5) {
      ForEach(units) { u in
        BGPiece(unit: u, size: size).help(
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
      ForEach(0..<8, id: \.self) { i in
        let v = values.indices.contains(i) ? values[i] : 0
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
  var body: some View {
    HStack(spacing: 12) {
      value("Win", odds.percent(odds.wins), FS.win)
      value("Tie", odds.percent(odds.ties), FS.textBright)
      value("Loss", odds.percent(odds.losses), FS.loss)
      Divider()
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 10) {
          Text("⚔ " + range(odds.dealt, odds.dealtMin, odds.dealtMax, odds.wins))
            .foregroundStyle(FS.win)
          Text("☠ " + lethal(odds.kills, odds.count)).foregroundStyle(FS.win)
        }
        HStack(spacing: 10) {
          Text("⚔ " + range(odds.taken, odds.takenMin, odds.takenMax, odds.losses))
            .foregroundStyle(FS.loss)
          Text("☠ " + lethal(odds.deaths, odds.count)).foregroundStyle(FS.loss)
        }
      }
    }.font(FSFont.ui(11, weight: .medium)).monospacedDigit().fixedSize().help(
      odds.engine + " · " + String(odds.count)
    ).padding(.horizontal, 13).padding(.vertical, 6)
      .background(
        LinearGradient(
          colors: [FS.rail, FS.surface.opacity(0.93)], startPoint: .top, endPoint: .bottom))
  }
  func value(_ label: String, _ text: String, _ color: Color) -> some View {
    VStack(spacing: 2) {
      Text(label).foregroundStyle(FS.text)
      Text(text).foregroundStyle(color)
    }
  }
  func range(_ total: Int, _ lo: Int, _ hi: Int, _ count: Int) -> String {
    guard count > 0, hi > 0, lo != Int.max else { return "–" }
    return String(format: "%.1f (%d-%d)", Double(total) / Double(count), lo, hi)
  }
  func lethal(_ n: Int, _ count: Int) -> String {
    count > 0 && n > 0 ? String(format: "%.1f%%", 100 * Double(n) / Double(count)) : "–"
  }
}
struct BGRecap: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var close: () -> Void
  @State private var hover: String?
  @AppStorage("bgRecapStart") private var start = 0.0
  var body: some View {
    let games = store.complete.filter { $0.start.timeIntervalSince1970 >= start }
    let deltas = games.compactMap(\.change)
    VStack(spacing: 6) {
      HStack {
        Text("Session Recap").foregroundStyle(FS.tabInactive)
        Spacer()
        Button {
          start = start > 0 ? 0 : Date().timeIntervalSince1970
        } label: {
          Image(systemName: "arrow.clockwise")
        }.help("Reset session / Show all")
        Button(action: close) { Image(systemName: "xmark") }
      }
      HStack {
        Text("\(games.count) games")
        Spacer()
        Text(games.first?.after.map(String.init) ?? "–").bold()
        Text(bgDelta(deltas.isEmpty ? nil : deltas.reduce(0, +))).foregroundStyle(
          (deltas.reduce(0, +) >= 0) ? FS.win : FS.loss)
      }
      ForEach(1...8, id: \.self) { place in
        let group = games.filter { $0.placement == place }
        HStack(spacing: 4) {
          Text(["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th"][place - 1]).frame(
            width: 26, alignment: .leading)
          Text(String(group.count)).foregroundStyle(FS.accent).frame(width: 22)
          ForEach(group.prefix(3)) { g in
            BGPortrait(hero: g.hero, width: 23).onHover { hover = $0 ? g.id : nil }
              .help(lib.bgName(g.hero))
          }
          Spacer(minLength: 0)
        }.frame(height: 27)
      }
      Divider()
      ForEach(games.prefix(5)) { g in
        HStack(spacing: 4) {
          BGPortrait(hero: g.hero, width: 22)
          Text(lib.bgName(g.hero)).lineLimit(1)
          Spacer(minLength: 0)
          Text("#" + String(g.placement ?? 0)).foregroundStyle(FS.tabInactive)
          Text(bgDelta(g.change)).foregroundStyle((g.change ?? 0) < 0 ? FS.loss : FS.win)
        }.onHover { hover = $0 ? g.id : nil }
      }
    }.font(FSFont.ui(12)).foregroundStyle(FS.textBright).buttonStyle(.plain).padding(10)
      .background(
        LinearGradient(
          colors: [FS.rail.opacity(0.94), FS.surface.opacity(0.94), FS.background.opacity(0.96)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
      )
      .popover(
        isPresented: Binding(get: { hover != nil }, set: { if !$0 { hover = nil } }),
        arrowEdge: .trailing
      ) {
        if let game = games.first(where: { $0.id == hover }) {
          BGLineup(units: game.last).padding(12).background(FS.rail)
        }
      }
  }
}
