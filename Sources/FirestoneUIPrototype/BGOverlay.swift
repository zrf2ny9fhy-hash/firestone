import AppKit
import SwiftUI
import Vision

struct BGHeroSelectionWindow: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var game: BGGame
  @State private var ratingOnly = false
  @State private var tribesOnly = false
  @ObservedObject private var strategyStore = BGStrategyStore.shared
  @ObservedObject private var curveStore = BGHeroCurveStore.shared

  var minimize: () -> Void
  var close: () -> Void
  @State private var page = "Hero selection"
  @State private var expanded: String?
  @State private var settings = false
  @State private var zoom = false
  @State private var hovered: String?
  private let titles = ["Hero selection":"选择英雄","Opponent":"对手","Live stats":"实时数据","Battles":"战斗"]
  private func portrait(_ id:String,width:CGFloat) -> some View {
    BGPortrait(hero:id,width:width,hp:lib.heroes.first { $0.id == id }?.health)
      .onHover { inside in
        if inside && SettingsCenterBackend.shared.flag("overlayShowTooltipsOnHover") { hovered = id }
        else if hovered == id { hovered = nil }
      }
      .onDisappear { if hovered == id { hovered = nil } }
  }
  private var stats: [BGImport.Stat] {
    if IndependentStats.shared.independent { return store.selectionStats(duo:game.duos) }
    return (store.selectionStats(duo:game.duos)).filter { row in
      if ratingOnly, (store.external.heroes ?? []).contains(where:{ $0.rating != nil }), let score = game.before, (row.rating.map { abs(score-$0) <= 1000 } != true) { return false }
      if tribesOnly, !game.tribes.isEmpty {
        let names = row.tribes ?? (row.tribeStats ?? []).filter { $0.improvement > 0 }.map(\.tribe)
        if Set(names).isDisjoint(with:game.tribes) { return false }
      }
      return true
    }
  }
  private var scale: BGHeroScale { BGHeroScale(store.selectionStats(duo:game.duos)) }
  private func stat(_ id: String) -> BGImport.Stat? { store.selectionStats(duo:game.duos).first { $0.id == id } }
  private var sampleCount: String {
    let counts = stats.compactMap(\.games)
    return counts.isEmpty || counts.count != stats.count ? "–" : BGTable.comma(counts.reduce(0,+))
  }
  private func localPlaces(_ id: String) -> [Int] {
    store.complete.filter { $0.hero == id && $0.duos == game.duos }.compactMap(\.placement)
  }
  private func distribution(_ id: String) -> [Double] {
    if let stat = stat(id) {
      guard let d = stat.distribution, (d.count == 8 || d.count == 4), d.reduce(0,+) > 0 else { return [] }
      return d
    }
    if IndependentStats.shared.independent || store.firestoneHeroes { return [] }
    let places = localPlaces(id)
    if places.isEmpty { return [] }
    return (1...8).map { rank in 100.0 * Double(places.filter { $0 == rank }.count) / Double(places.count) }
  }

  var body: some View {
    VStack(spacing:0) {
      HStack(spacing:16) {
        HStack(spacing:6) {
          FSIcon(name:"firestone_logo_no_text",size:26)
          Text("Firestone").font(.system(size:18,weight:.bold,design:.serif))
        }.foregroundStyle(BGInk.gold)
        ForEach(["Hero selection","Opponent","Live stats","Battles"],id:\.self) { label in
          Button(titles[label] ?? label) { page = label }.font(FSFont.ui(14,weight:.semibold))
            .foregroundStyle(page == label ? BGInk.gold : BGInk.muted)
            .frame(height:36).overlay(alignment:.bottom) {
              if page == label { Rectangle().fill(BGInk.gold).frame(height:1) }
            }
        }
        Spacer()
        Button(action:minimize) {
          HStack(spacing:5) {
            Text("显示/隐藏")
            let keys = SettingsShortcut.parts(SettingsShortcut.key("bgShortcut"))
            ForEach(keys.indices,id:\.self) { n in
              if n > 0 { Text("+") }
              Text(keys[n] == "Alt" ? "⌥" : keys[n]).padding(.horizontal,3).frame(minWidth:24,minHeight:16).border(BGInk.light)
            }
          }
        }.help("最小化到各英雄下方 " + SettingsShortcut.display("bgShortcut"))
        Button { settings.toggle() } label: { Image(systemName:"gearshape.fill") }
          .popover(isPresented:$settings) { BGSettings(store:store).padding(10) }
        Button(action:minimize) {
          Image(systemName:"minus").frame(width:23,height:26).contentShape(Rectangle())
        }.help("最小化，显示每位英雄的推荐值").accessibilityLabel("最小化选将面板")
        if page == "Hero selection" {
          Button { zoom.toggle() } label: { Image(systemName:zoom ? "rectangle.compress.vertical" : "square") }
            .help(zoom ? "显示英雄评级榜" : "放大候选英雄")
        }
        Button(action:close) { Image(systemName:"xmark").frame(width:20,height:26).contentShape(Rectangle()) }.help("关闭本局推荐 " + SettingsShortcut.display("bgShortcut"))
      }.padding(.horizontal,14).frame(height:38)
      HStack(spacing:16) {
        Text(titles[page] ?? page).font(FSFont.ui(17,weight:.semibold)).foregroundStyle(BGInk.gold)
        Spacer()
        if page == "Hero selection" {
          if IndependentStats.shared.independent {
            Text("每位候选满 3 场再比较").foregroundStyle(BGInk.light).help("用 5 场中间名次校正小样本，领先至少 0.1 名才标记优选。")
          } else {
          Toggle("分数筛选",isOn:$ratingOnly).toggleStyle(.switch).controlSize(.small)
            .disabled(game.before == nil || !(store.external.heroes ?? []).contains { $0.rating != nil })
            .help("仅显示相近分数段的英雄样本（±1000）")
          Toggle("种族筛选",isOn:$tribesOnly).toggleStyle(.switch).controlSize(.small)
            .disabled(game.tribes.isEmpty).help("筛选与当前种族匹配或有正向名次影响的英雄")
          }
          if !zoom { Text("英雄评级榜（\(sampleCount) 场）  ⓘ").frame(width:344,alignment:.leading)
            .help("优先使用导入评级，缺失时按全部英雄的平均名次和标准差计算 S 至 E。无可比数据时显示短横线。") }
        }
      }.padding(.horizontal,10).frame(height:32)
      if page == "Hero selection" {
        HStack(alignment:.top,spacing:6) {
          ForEach(Array(game.offers.prefix(4).enumerated()),id:\.offset) { _,id in
            ScrollView(showsIndicators:false) { heroCard(id) }
              .id(id)
              .frame(maxWidth:.infinity,maxHeight:.infinity)
              .background(Color.white.opacity(0.052))
          }
          if !zoom { ScrollView { tierList }.frame(width:358) }
        }.padding(.horizontal,9)
      } else {
        ScrollView {
          if page == "Opponent" {
            ForEach(game.players.filter { $0.id != game.me }) { player in
              BGOpponentStrip(game:game,player:player,turn:store.live?.turn ?? 0)
            }
          } else if page == "Live stats" {
            BGSeries(values:game.rounds.map { Double($0.strength) },label:"阵容战力").frame(height:260)
            BGLineup(units:store.live?.board ?? game.last)
          } else {
            ForEach(game.rounds.reversed()) { r in
              HStack {
                Text("第 \(r.id) 回合")
                BGLineup(units:r.mine,size:35)
                VStack {
                  Text(bgDelta(r.damage))
                  if let odds = r.forecast {
                    Text("胜率 " + odds.percent(odds.wins) + " · " + String(odds.count))
                      .font(FSFont.ui(9)).help(odds.engine)
                  }
                }
                BGLineup(units:r.theirs,size:35)
                Button("推演") { BGSimulatorWindow.open(r,me:game.me,lib:lib,tribes:game.tribes) }
              }
            }
          }
          if game.rounds.isEmpty && page != "Opponent" { Text("等待首场战斗") }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
      }
      if let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String {
        Text("v" + version + "    ·    来源 " + store.selectionLabel(duo:game.duos)).font(FSFont.ui(9)).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,7).frame(height:13)
      } else { Color.clear.frame(height:13) }
    }.buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(Color(hex:0xE4BDD4))
      .background(RadialGradient(colors:[Color(hex:0x4A153B),Color(hex:0x210219)],center:.center,startRadius:0,endRadius:420).opacity(0.985))
      .overlay {
        if let id = hovered, page == "Hero selection" {
          let value = BGHeroRecommendation.resolve(id:id,stat:stat(id),scale:scale,
            history:store.complete.filter { $0.duos == game.duos },tribes:game.tribes,dataSource:store.recommendationSource(duo:game.duos))
          BGHeroHover(name:lib.bgName(id),value:value,distribution:distribution(id)).allowsHitTesting(false)
        }
      }
  }

  private func heroCard(_ id: String) -> some View {
    let s = stat(id)
    let places = localPlaces(id)
    let dist = distribution(id)
    let peak = max(dist.max() ?? 1, 1)
    let pick = BGHeroRecommendation.resolve(id:id,stat:s,scale:scale,
      history:store.complete.filter { $0.duos == game.duos },tribes:game.tribes,dataSource:store.recommendationSource(duo:game.duos))
    let strategy = s?.strategy.map { refPlainText($0) } ?? strategyStore.tips[id] ?? ""
    let tint = BGHeroScale.color(pick.grade)
    let preferred = IndependentStats.shared.independent && BGHeroRecommendation.best(game.offers,stats:stats,duo:game.duos) == id
    return VStack(spacing:4) {
      Text((preferred ? "★ 优选  " : "")+lib.bgName(id)).font(FSFont.ui(12,weight:.semibold)).foregroundStyle(BGInk.gold)
        .lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal,19).frame(maxWidth:.infinity,minHeight:20)
        .overlay(alignment:.leading) {
          Text(pick.grade).font(FSFont.ui(12)).foregroundStyle(tint).frame(width:18,height:18)
            .overlay(Circle().stroke(tint,lineWidth:1))
        }.padding(.horizontal,5)
      portrait(id,width:102)
      if SettingsCenterBackend.shared.heroBinding("bgsShowHeroSelectionAchievements").wrappedValue {
        BGHeroMedals(places:places,duo:game.duos)
      }
      VStack(spacing:5) {
        Text(IndependentStats.shared.independent ? "名次 "+String(pick.matches ?? 0)+" 场 · 提供 "+String(s?.totalOffered ?? 0)+" 次" : "名次分布").foregroundStyle(BGInk.gold).padding(.top,3)
          .help((pick.dataSource ?? (pick.imported ? store.selectionLabel(duo:game.duos) : "本机战绩")) + " · 样本 " + (pick.matches.map(BGTable.comma) ?? "–"))
        rule
        HStack(alignment:.bottom,spacing:10) {
          if dist.isEmpty { Text("暂无名次样本").frame(height:54) }
          ForEach(dist.indices,id:\.self) { i in
            VStack(spacing:3) {
              Rectangle().fill(Color(hex:0xC18BB8)).frame(width:7,height:max(0,CGFloat(dist[i]/peak)*38))
              Text(String(i+1)).font(FSFont.ui(10))
            }.help("第 \(i+1) 名 · "+(dist.reduce(0,+) == 0 ? "暂无样本" : bgNum(dist[i],1)+"%"))
          }
        }.frame(maxWidth:.infinity,minHeight:54,alignment:.bottom).padding(.vertical,6)
          .background(Color.white.opacity(0.045)).padding(.vertical,6)
        HStack(spacing:4) {
          Text("平均位次")
          Text(bgNum(pick.average)).bold().foregroundStyle(.white)
          Text(pick.impact.map { String(format:"(%+.2f)",$0) } ?? "(–)")
            .font(FSFont.ui(10)).foregroundStyle(BGInk.gold).help("可用种族的平均名次差，负值更好。各族分别计算，不代表组合预测。")
        }.lineLimit(1).minimumScaleFactor(0.75)
        HStack(spacing:4) {
          Text("选取率").help(IndependentStats.shared.independent ? IndependentStats.shared.bg(game.duos).detail(id) : store.selectionLabel(duo:game.duos))
          Text(pick.pick.map { bgNum($0,1)+"%" } ?? "–").bold().foregroundStyle(.white)
        }
        HStack(spacing:4) {
          Text("本机对局").help("本机已获名次的场次")
          Text(String(places.count)).bold().foregroundStyle(BGInk.gold)
        }
        if SettingsCenterBackend.shared.flag("bgsShowHeroTipsOverlay") {
        Text("策略").foregroundStyle(BGInk.gold).padding(.top,15)
        rule
        if !strategy.isEmpty {
          Button(expanded == id ? strategy : "Click to see recommended strategies") {
            expanded = expanded == id ? nil : id
          }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true).lineSpacing(4)
        } else {
          Text("暂无策略数据").foregroundStyle(BGInk.light.opacity(0.7))
        }
        }
        Text("推荐升级曲线").foregroundStyle(BGInk.gold).padding(.top,16)
        rule
        curveBlock(id)
      }.padding(.horizontal,18)
    }.padding(.vertical,6)
  }
  private var rule: some View { Rectangle().fill(BGInk.muted.opacity(0.5)).frame(height:1).padding(.vertical,5) }

  @ViewBuilder private func curveBlock(_ id: String) -> some View {
    if let g = curveStore.guide(for: id) {
      VStack(alignment: .leading, spacing: 1) {
        HStack {
          Spacer(minLength: 0)
          Text("Tier \(g.fromTier ?? 3) → \(g.toTier ?? 4)").font(FSFont.ui(8)).foregroundStyle(FS.textDim)
        }
        if let b = g.best {
          Text("Best  T2 \(turn(b,0)) · T3 \(turn(b,1)) · T4 \(turn(b,2))" + (b.vsAverage.map { String(format: "  %+.2f", $0) } ?? "")).font(FSFont.ui(8))
        }
        if let m = g.mostPlayed, m != g.best {
          Text("Popular T2 \(turn(m,0)) · T3 \(turn(m,1)) · T4 \(turn(m,2))" + (m.playedPercent.map { String(format: "  %.0f%%", $0) } ?? "")).font(FSFont.ui(8)).foregroundStyle(FS.text.opacity(0.8))
        }
        if let reaches = g.reaches, !reaches.isEmpty {
          let rows = reaches.compactMap { k, v in Int(k).map { ($0, v) } }.sorted { $0.0 < $1.0 }
          Text("T4: " + rows.map { "\($0.0) \(Int($0.1.rounded()))%" }.joined(separator: " · "))
            .font(FSFont.ui(7)).foregroundStyle(FS.textDim).lineLimit(2)
        }
        Text(g.source == "local-derived" ? "自动：本地对局 \(g.notes ?? "")" : "来源：\(g.source ?? "local")")
          .font(FSFont.ui(7)).foregroundStyle(FS.textDim)
      }
    }
  }
  private func turn(_ line: BGHeroCurveLine, _ index: Int) -> String {
    index < line.turns.count ? String(line.turns[index]) : "–"
  }

  private var tierList: some View {
    let list = stats.sorted { ($0.average ?? 99) < ($1.average ?? 99) }
    let grading = scale
    let grouped = Dictionary(grouping:list) { grading.grade($0) }
    return VStack {
      if list.isEmpty { Text("暂无英雄数据") }
      ForEach(grouped.keys.sorted { ($0 == "S" ? "" : $0) < ($1 == "S" ? "" : $1) },id:\.self) { key in
        HStack(alignment:.top) {
          Text(key).font(FSFont.ui(18)).foregroundStyle(BGHeroScale.color(key)).frame(width:26).padding(.top,14)
          LazyVGrid(columns:Array(repeating:GridItem(.fixed(57),spacing:8),count:4),alignment:.leading,spacing:6) {
            ForEach(grouped[key] ?? []) { row in
              portrait(row.id,width:48)
            }
          }
        }
        rule
      }
    }.padding(10)
  }
}

enum BGTribeVision {
  static func read(_ image: CGImage) -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    request.usesLanguageCorrection = false
    request.regionOfInterest = CGRect(x: 0.20, y: 0.69, width: 0.60, height: 0.24)
    try? VNImageRequestHandler(cgImage: image).perform([request])
    let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined()
      .lowercased()
    let names = ["野兽", "恶魔", "龙", "元素", "机械", "鱼人", "纳迦", "海盗", "野猪人", "亡灵", "畸变怪"]
    let matches: [(String,String.Index)] = zip(names,BGStore.tribes).compactMap { cn, en in
      guard let range = text.range(of:cn) ?? text.range(of:en.lowercased()) else { return nil }
      return (en,range.lowerBound)
    }
    return matches.sorted { $0.1 < $1.1 }.map { $0.0 }
  }
}
