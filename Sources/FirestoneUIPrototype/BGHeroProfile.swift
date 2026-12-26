import SwiftUI

enum BGHeroMetric:String, CaseIterable {
  case tips = "策略", combat = "战斗胜率", board = "阵容数据", tiers = "酒馆时机", last = "上次阵容"

  func personal(_ games:[BGGame]) -> [Int:Double] {
    var values = [Int:[Double]]()
    for game in games {
      for r in BGMatchReport(game).rounds {
        let value:Double
        switch self {
        case .combat:
          guard let f = r.forecast, f.count > 0 else { continue }
          value = 100 * Double(f.wins) / Double(f.count)
        case .board:
          guard let own = Self.board(r,game) else { continue }
          value = Double(own.reduce(0) { $0 + $1.strength })
        case .tiers:
          guard let player = r.players.first(where:{ $0.id == game.me }), player.tier > 0 else { continue }
          value = Double(player.tier)
        default: continue
        }
        values[r.id,default:[]].append(value)
      }
    }
    return values.mapValues { $0.reduce(0,+) / Double($0.count) }
  }
  static func board(_ round:BGRound,_ game:BGGame) -> [BGUnit]? {
    if let first = round.firstFriendly, first != game.me {
      guard round.friendlyReserve?.player.id == game.me else { return nil }
      return round.friendlyReserve?.board
    }
    return round.mine
  }
  static func replays(_ games:[BGGame]) -> [BGGame] {
    games.filter { !$0.rounds.isEmpty }.sorted { $0.start > $1.start }
  }
}

// Resolve the exact power from the engine catalog once, even for heroes that
// share a localized name. The local zhCN text is usable without a network.
enum BGProfilePowers {
  static let ids = Task.detached(priority:.utility) {
    BGSimCard.read(ReferenceLibraryCache.directoryURL.appendingPathComponent("bg-engine/cards.json"))
      .compactMapValues(\.power)
  }
}

struct BGHeroProfile: View {
  let id:String
  let samples:[BGGame]
  let meta:BGImport.Stat?
  let source:String
  let back:()->Void
  let watch:(BGGame)->Void
  @EnvironmentObject var lib:ReferenceLibraryBackend
  @ObservedObject private var strategies = BGStrategyStore.shared
  @ObservedObject private var curves = BGHeroCurveStore.shared
  @State var tab:BGHeroMetric = .combat
  @State private var hovering = false
  @State private var face:CGImage?
  @State private var power:ArenaOfficialCard?
  private var hero:RefHero? { lib.heroes.first { $0.id == id } }
  private var replays:[BGGame] { BGHeroMetric.replays(samples) }
  private var ink:Color { Color(hex:0xDFB3D3) }
  private var name:String { ZhCardIndex.shared.cards[id]?.name ?? lib.bgName(id) }
  var body:some View {
    GeometryReader { g in
      HStack(alignment:.top,spacing:22) {
        ScrollView {
          VStack(alignment:.leading,spacing:0) {
            Button(action:back) {
              Label(name,systemImage:"chevron.left").font(FSFont.ui(20,weight:.medium))
                .foregroundStyle(BGInk.gold)
            }.buttonStyle(.plain).padding(.bottom,32)
            overview.zIndex(2)
            HStack(spacing:30) {
              ForEach(BGHeroMetric.allCases,id:\.self) { item in
                Button(item.rawValue) { tab = item }.buttonStyle(.plain)
                  .font(FSFont.ui(14,weight:.medium))
                  .foregroundStyle(item == tab ? BGInk.gold : Color(hex:0xC96DA6))
                  .frame(height:37).overlay(alignment:.bottom) {
                    if tab == item { Rectangle().fill(BGInk.gold).frame(height:1) }
                  }
              }
            }
            panel.frame(maxWidth:.infinity,minHeight:max(355,g.size.height-300),alignment:.topLeading)
              .background(Color.white.opacity(0.05))
          }.padding(.top,6)
        }.scrollIndicators(.hidden)
        sidebar.frame(width:min(395,g.size.width * 0.285))
      }
    }.foregroundStyle(ink).font(FSFont.ui(13))
      .background(ModeArtwork().padding(.horizontal,-24).padding(.vertical,-10))
      .task(id:id) {
        guard let key = await BGProfilePowers.ids.value[id], !Task.isCancelled else { return }
        power = ZhCardIndex.shared.cards[key]
        if let url = BGTavernCard.localizedFace(key) {
          let loaded = await BGCardFaces.shared.load(url)
          if !Task.isCancelled { face = loaded }
        }
      }
  }
  private var overview:some View {
    let places = samples.compactMap(\.placement)
    let delta = samples.compactMap(\.change)
    let dist = meta?.distribution
    let duo = meta?.duos ?? samples.first?.duos ?? false
    let limit = duo ? 2 : 4
    let first = dist?.first
    let top = dist?.isEmpty == false ? dist?.prefix(limit).reduce(0,+) : nil
    return VStack(alignment:.leading,spacing:12) {
      Text("综合数据").font(FSFont.ui(17,weight:.medium)).foregroundStyle(BGInk.gold)
      LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5,alignment:.leading),count:6),
                alignment:.leading,spacing:17) {
        metric("对战场数",String(samples.count))
        metric("平均位次",bgNum(bgAvg(places)),meta?.average.map { bgNum($0) })
        metric("第一",bgRate(places,1),first.map { bgNum($0,1)+"%" })
        metric(duo ? "前二" : "前四",bgRate(places,limit),top.map { bgNum($0,1)+"%" })
        metric("平均排名积分变化",bgNum(bgAvg(delta),1))
        metric("平均上分",bgNum(bgAvg(delta.filter { $0 > 0 }),1))
        metric("平均掉分",bgNum(bgAvg(delta.filter { $0 < 0 }),1))
      }.padding(.leading,12)
    }.padding(.leading,48).padding(.trailing,10).padding(.vertical,18)
      .background(Color.white.opacity(0.055))
      .border(LinearGradient(colors:[BGInk.gold,BGInk.gold.opacity(0.13)],startPoint:.leading,endPoint:.trailing))
      .overlay(alignment:.topLeading) {
        BGPortrait(hero:id,width:94,hp:ZhCardIndex.shared.cards[id]?.health ?? hero?.health ?? 30)
          .contentShape(Rectangle()).onHover { hovering = $0 }
          .overlay(alignment:.topLeading) {
            if hovering {
              Group {
                if let face {
                  Image(decorative:face,scale:1).resizable().scaledToFit()
                } else {
                  VStack(spacing:10) {
                    Text(power?.name ?? hero?.heroPower?.name ?? "英雄技能").foregroundStyle(BGInk.gold).bold()
                    if let cost = power?.cost ?? hero?.heroPower?.cost { Text("费用 \(cost)") }
                    Text(refPlainText(power?.text ?? hero?.heroPower?.text ?? "暂无技能说明"))
                      .fixedSize(horizontal:false,vertical:true)
                  }.padding(14).background(BGInk.base).border(BGInk.light)
                }
              }.frame(width:222,height:302,alignment:.top).shadow(radius:8)
                .offset(x:105,y:-22).allowsHitTesting(false)
            }
          }.offset(x:-66,y:-13)
      }.padding(.leading,74)
  }
  private func metric(_ label:String,_ value:String,_ average:String? = nil) -> some View {
    VStack(alignment:.leading,spacing:5) {
      Text(label).font(FSFont.ui(12))
      HStack(spacing:4) {
        Text(value).font(FSFont.ui(19)).foregroundStyle(BGInk.gold)
        if let average {
          HStack(spacing:3) { Text("/"); Image(systemName:"globe"); Text(average) }
            .font(FSFont.ui(12)).help(source)
        }
      }.monospacedDigit()
    }.lineLimit(1).minimumScaleFactor(0.75)
  }

  @ViewBuilder private var panel:some View {
    switch tab {
    case .tips:
      if let text = meta?.strategy ?? strategies.tips[id], !text.isEmpty {
        Text(refPlainText(text)).textSelection(.enabled).padding(22)
      } else { ModeEmptyState(arena:false,subtitle:"暂无此英雄的策略记录") }
    case .last:
      let last = replays.filter { g in
        guard let r = g.rounds.last else { return false }
        return BGHeroMetric.board(r,g) != nil
      }
      if last.isEmpty { empty }
      else {
        VStack(spacing:8) {
          ForEach(last.prefix(5)) { g in
            if let r = g.rounds.last, let units = BGHeroMetric.board(r,g) {
              Button { watch(g) } label: {
                HStack(spacing:20) {
                  VStack(alignment:.leading,spacing:7) {
                    Text("第 \(g.placement ?? 0) 名").foregroundStyle(BGInk.gold).bold()
                    Text(g.start.formatted(date:.numeric,time:.shortened))
                    Text("造成伤害   "+(r.damageToTheirs.map(String.init) ?? "–"))
                    Text("受到伤害   "+(r.damageToMine.map(String.init) ?? "–"))
                  }.font(FSFont.ui(12))
                  BGLineup(units:units,size:61,replay:true)
                  Spacer()
                  Image(systemName:"play.circle")
                }.padding(15).background(Color.black.opacity(0.15))
              }.buttonStyle(.plain).help("观看回放")
            }
          }
        }.padding(14)
      }
    case .tiers:
      VStack(alignment:.leading,spacing:10) {
        if let guide = curves.guide(for:id) {
          if let line = guide.best { timing("最佳",line) }
          if let line = guide.mostPlayed { timing("最常用",line) }
        }
        chart
      }
    default: chart
    }
  }
  private func timing(_ label:String,_ line:BGHeroCurveLine) -> some View {
    HStack(spacing:14) {
      Text(label).foregroundStyle(BGInk.gold)
      ForEach(line.turns.indices,id:\.self) { i in
        Text("\(i+2) 星 · 第 \(line.turns[i]) 回合")
      }
    }.padding(.horizontal,18).padding(.top,10)
  }
  @ViewBuilder private var chart:some View {
    let global = tab == .combat ? meta?.combatByTurn : tab == .board ? meta?.strengthByTurn : nil
    let mine = tab.personal(samples)
    if global?.isEmpty != false && mine.isEmpty { empty }
    else { BGHeroPlot(metric:tab,global:global ?? [:],mine:mine,source:source).id(tab).frame(minHeight:352) }
  }
  private var empty:some View {
    ModeEmptyState(arena:false,subtitle:"在酒馆战棋中使用此英雄以开启记录")
  }
  private var sidebar:some View {
    let recent = replays.prefix(10)
    return VStack(alignment:.leading,spacing:12) {
      Text("最近 \(recent.count) 次回放").font(FSFont.ui(14,weight:.medium))
      ScrollView {
        LazyVStack(spacing:6) {
          ForEach(recent) { game in
            Button { watch(game) } label: {
              VStack(alignment:.leading,spacing:9) {
                HStack {
                  Text("#\(game.placement ?? 0)").foregroundStyle(BGInk.gold)
                  Text(game.start.formatted(date:.numeric,time:.shortened))
                  Spacer()
                  Text(bgDelta(game.change))
                  Image(systemName:"play.circle").foregroundStyle(BGInk.gold)
                }
                if let r = game.rounds.last, let units = BGHeroMetric.board(r,game) {
                  BGLineup(units:units,size:31,spacing:4)
                }
              }.padding(10).background(Color.black.opacity(0.19)).contentShape(Rectangle())
            }.buttonStyle(.plain).help("观看回放")
          }
        }
      }
    }.padding(13).frame(maxHeight:.infinity,alignment:.topLeading).background(Color.white.opacity(0.055))
  }
}
