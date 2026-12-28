import SwiftUI

extension View {
  func hudWidth(_ width: CGFloat) -> some View {
    GeometryReader { geo in
      let scale = max(0.01, geo.size.width / width)
      self.frame(width: width, height: geo.size.height / scale, alignment: .top)
        .scaleEffect(scale, anchor: .topLeading)
    }
  }
}

enum BGInk {
  static let base = Color(hex: 0x23041B)
  static let plum = Color(hex: 0x460B33)
  static let light = Color(hex: 0xDDA9CC)
  static let muted = Color(hex: 0xA95484)
  static let gold = Color(hex: 0xFFBD55)
  static let glass = LinearGradient(
    colors: [Color(hex: 0x330623), Color(hex: 0x571744), Color(hex: 0x310523)],
    startPoint: .topLeading, endPoint: .bottomTrailing)
}

struct BGCurveTooltip: View {
  var name: String
  var guide: BGHeroCurveGuide
  var turn: Int
  private var target: Int { guide.toTier ?? 4 }
  private var firstTier: Int { max(2,target-2) }
  private var bars: [(Int, Double)] {
    let pairs = (guide.reaches ?? [:]).compactMap { key, value in
      Int(key.trimmingCharacters(in: CharacterSet(charactersIn: "+"))).map { (min($0, 9), value) }
    }
    return Dictionary(grouping: pairs, by: { $0.0 }).map { key, items in
      (key, items.map(\.1).reduce(0, +))
    }.sorted { $0.0 < $1.0 }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text("\(name) · \(guide.fromTier ?? 3)级酒馆 → \(target)").font(FSFont.ui(11, weight: .bold))
        .foregroundStyle(BGInk.gold)
      Text("推荐升级曲线")
      if guide.source == "empty" { Text("暂无升本样本 · 当前回合 \(turn)").foregroundStyle(BGInk.light) }
      Grid(horizontalSpacing: 5, verticalSpacing: 5) {
        GridRow {
          Text("")
          ForEach(firstTier...(firstTier+2), id: \.self) { i in
            Text("\(i)级").foregroundStyle(target == i ? BGInk.gold : BGInk.light)
          }
          Text("对比平均值")
          Text("使用率")
        }.font(FSFont.ui(9))
        line("最佳", guide.best)
        line("最常用", guide.mostPlayed)
      }
      Text("\(name)何时升至\(target)级酒馆").lineLimit(1)
      let values = bars
      let peak = max(1, values.map(\.1).max() ?? 0)
      HStack(alignment: .bottom, spacing: 3) {
        ForEach(values, id: \.0) { n, value in
          VStack(spacing: 1) {
            Text(String(format: "%.0f%%", value))
            Rectangle().fill(n == turn ? BGInk.gold : Color(hex: 0xCB73B4))
              .frame(height: max(1, value / peak * 41))
            Text(n == turn ? "现在" : (n == 9 ? "9+" : String(n)))
          }.frame(maxWidth: .infinity)
        }
      }.font(FSFont.ui(9))
    }.font(FSFont.ui(10)).foregroundStyle(Color(hex: 0xEACCDC))
      .lineLimit(1).minimumScaleFactor(0.75).padding(10).frame(width: 350, alignment: .leading)
      .background(BGInk.glass.opacity(0.96), in: RoundedRectangle(cornerRadius: 6))
      .overlay(RoundedRectangle(cornerRadius: 6).stroke(BGInk.gold.opacity(0.7)))
  }
  @ViewBuilder private func line(_ title: String, _ row: BGHeroCurveLine?) -> some View {
    GridRow {
      Text(title).frame(width: 72, alignment: .leading)
      ForEach((firstTier-2)...firstTier, id: \.self) { i in
        Text((row?.turns.count ?? 0) > i ? "第\(row!.turns[i])回合" : "–")
          .frame(width: 48, height: 20).background(BGInk.base.opacity(0.73))
          .overlay(RoundedRectangle(cornerRadius: 3).stroke(i + 2 == target ? BGInk.gold : .clear))
      }
      Text(row?.vsAverage.map { String(format: "%+.2f", $0) } ?? "–")
        .foregroundStyle((row?.vsAverage ?? 0) > 0 ? TrackerColors.loss : TrackerColors.win)
      Text(row?.playedPercent.map { String(format: "%.0f%%", $0) } ?? "–")
    }
  }
}

struct BGOpponentStrip: View {
  var game: BGGame
  var player: BGPlayer
  var turn: Int
  @ObservedObject private var settings = SettingsCenterBackend.shared
  private var upgrade: Int? {
    game.rounds.first { r in r.players.contains { $0.id == player.id && $0.tier == player.tier } }?
      .id
  }
  var body: some View {
    let seen = game.rounds.last { $0.rival == player.id }
    HStack(spacing: 10) {
      VStack(spacing:0) {
        BGPortrait(hero: player.hero, width: 39, hp: player.health)
        if settings.flag("bgsShowMmrInOpponentRecap",false),
           let mmr = player.rating ?? (settings.flag("bgsUseLeaderboardDataInOverlay",true) ? BGStore.shared.external.opponents?[player.hero] : nil) {
          HStack(spacing:2) { BGCrown(duos:game.duos,width:15); Text(String(mmr)).monospacedDigit() }
        }
      }
      VStack(alignment: .leading, spacing: 3) {
        if let seen {
          Text("\(max(0,turn-seen.id)) 回合前的阵容")
          BGLineup(units: seen.theirs, size: 29)
        } else {
          Text("尚未与该玩家交手")
        }
      }
      Spacer(minLength: 0)
      Text(player.triples == 0 ? "暂无三连" : "三连 \(player.triples)")
      VStack {
        Text("最近一次升级")
        BGTierShield(tier:player.tier,size:19).help("酒馆 \(player.tier) 星")
        Text(upgrade.map { "第\($0)回合" } ?? "–")
      }
    }.font(FSFont.ui(10)).lineLimit(1).minimumScaleFactor(0.65)
      .foregroundStyle(BGInk.light)
      .padding(7).background(BGInk.glass.opacity(0.95))
  }
}

struct BGTribeCluster: View {
  let tribes: [String]
  var single = false
  private let radius:CGFloat = 25
  var body: some View {
    let width = radius * sqrt(3.0)
    VStack(spacing: -radius/2 + 2) {
      ForEach(0..<(single ? 1 : 2), id: \.self) { row in
        HStack(spacing: 2) {
          ForEach(Array(tribes.prefix(5).dropFirst(row * 3).prefix(single ? 5 : 3)), id: \.self) { tribe in
            ZStack {
              BGInk.plum
              if let art = BGHeroArtStore.tribeImage(tribe) {
                Image(nsImage:art).resizable().interpolation(.high).scaledToFill()
                  .frame(width:width/0.68,height:width/0.68)
              } else {
                Text(String(tribe.prefix(1))).foregroundStyle(BGInk.light)
              }
            }
            .frame(width:width,height:2*radius)
            .clipShape(BGHex())
            .overlay(BGHex().stroke(BGInk.light,lineWidth:2.6))
            .help(tribe + " · 拖动移动种族图标，双击复位")
          }
        }
      }
    }.padding(2)
  }
}

struct BGHex: Shape {
  func path(in rect: CGRect) -> Path {
    let radius = min(rect.height/2, rect.width/sqrt(3))
    var p = Path()
    for n in 0..<6 {
      let angle = CGFloat(n) * .pi / 3
      let pt = CGPoint(x:rect.midX + radius*sin(angle), y:rect.midY - radius*cos(angle))
      if n == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
    }
    p.closeSubpath()
    return p
  }
}

struct BGResultPrompt: View {
  let game: BGGame
  var open: () -> Void
  var close: () -> Void
  var body: some View {
    HStack(spacing: 7) {
      Button(action: open) {
        HStack {
          BGCrown(duos:game.duos,width:23)
          BGPortrait(hero: game.hero, width: 29)
          VStack(alignment:.leading) {
            Text(game.placementLabel+"    "+bgDelta(game.change)+" Rating")
            Text((game.ratingBefore.map(String.init) ?? "–")+" → "+(game.ratingAfter.map(String.init) ?? "–")+"    Stats ›")
          }.font(FSFont.ui(10,weight:.semibold))
        }.frame(maxWidth: .infinity).contentShape(Rectangle())
      }
      Button(action: close) { Image(systemName: "xmark").font(.system(size: 9)) }
    }.buttonStyle(.plain).foregroundStyle(BGInk.gold).padding(7).background(
      Color(hex: 0x2E0A10).opacity(0.96))
  }
}

struct BGBannedTribes:View {
  let tribes:[String]
  let column:Bool
  let colors:Bool
  static func missing(_ available:[String]) -> [String] {
    let active = Set(available)
    guard active.count == 5, active.isSubset(of:Set(BGStore.tribes)) else { return [] }
    return BGStore.tribes.filter { !active.contains($0) }
  }
  var body:some View {
    let layout = column ? AnyLayout(VStackLayout(spacing:3)) : AnyLayout(HStackLayout(spacing:3))
    layout {
      ForEach(tribes,id:\.self) { tribe in
        let index = BGStore.tribes.firstIndex(of:tribe) ?? 0
        BGTribeBadge(tribe:tribe,size:28)
          .saturation(colors ? 1 : 0.1)
          .overlay(Circle().stroke(colors ? Color(hue:Double(index)/Double(BGStore.tribes.count),saturation:0.6,brightness:1) : BGInk.muted,lineWidth:1.3))
          .overlay(Image(systemName:"slash.circle").font(.system(size:23)).foregroundStyle(Color.red.opacity(0.78)))
          .accessibilityLabel("本局禁用 "+tribe)
      }
    }.padding(4).background(BGInk.glass,in:RoundedRectangle(cornerRadius:5))
  }
}
