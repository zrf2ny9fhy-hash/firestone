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

  var close: () -> Void
  @State private var page = "Hero selection"
  @State private var expanded: String?
  @State private var settings = false
  @State private var zoom = false
  private var stats: [BGImport.Stat] {
    (store.external.heroes ?? []).filter { row in
      if ratingOnly, let score = game.before, let rating = row.rating, abs(score-rating) > 1000 { return false }
      if tribesOnly, !game.tribes.isEmpty, let names = row.tribes, !names.isEmpty,
         Set(names).isDisjoint(with:game.tribes) { return false }
      return true
    }
  }
  private func grade(_ row: BGImport.Stat?) -> String {
    if let tier = row?.tier { return tier }
    guard let avg = row?.average else { return "–" }
    switch avg { case ..<4: return "A"; case ..<4.07: return "B"; case ..<4.3: return "C"; case ..<4.6: return "D"; default: return "E" }
  }
  private func stat(_ id: String) -> BGImport.Stat? { stats.first { $0.id == id } }
  private var totalGames: Int { stats.reduce(0) { $0 + ($1.games ?? 0) } }
  private func localPlaces(_ id: String) -> [Int] {
    store.complete.filter { $0.hero == id }.compactMap(\.placement)
  }
  private func distribution(_ id: String) -> [Double] {
    if let d = stat(id)?.distribution, d.count == 8 { return d }
    let places = localPlaces(id)
    if places.isEmpty { return [Double](repeating: 0, count: 8) }
    return (1...8).map { rank in 100.0 * Double(places.filter { $0 == rank }.count) / Double(places.count) }
  }

  var body: some View {
    VStack(spacing:0) {
      HStack(spacing:16) {
        HStack(spacing:6) {
          FSIcon(name:"firestone_logo_no_text",size:24)
          Text("Firestone").font(.system(size:18,weight:.bold,design:.serif))
        }.foregroundStyle(BGInk.gold)
        ForEach(["Hero selection","Opponent","Live stats","Battles"],id:\.self) { label in
          Button(label) { page = label }.font(FSFont.ui(14,weight:.semibold))
            .foregroundStyle(page == label ? BGInk.gold : BGInk.muted)
            .frame(height:36).overlay(alignment:.bottom) {
              if page == label { Rectangle().fill(BGInk.gold).frame(height:1) }
            }
        }
        Spacer()
        Button("Show/Hide   ⌥ + B",action:close)
        Button { settings.toggle() } label: { Image(systemName:"gearshape.fill") }
          .popover(isPresented:$settings) { BGSettings(store:store).padding(10) }
        Button(action:close) { Image(systemName:"minus") }
        Button { zoom.toggle() } label: { Image(systemName:zoom ? "rectangle.compress.vertical" : "square") }
        Button(action:close) { Image(systemName:"xmark") }
      }.padding(.horizontal,14).frame(height:38)
      HStack(spacing:16) {
        Text(page).font(FSFont.ui(17,weight:.semibold)).foregroundStyle(BGInk.gold)
        Spacer()
        if page == "Hero selection" {
          Toggle("Rating filter",isOn:$ratingOnly).toggleStyle(.switch).controlSize(.small)
            .disabled(game.before == nil || !(store.external.heroes ?? []).contains { $0.rating != nil })
            .help("Only heroes with comparable ratings (±1000) when scores are available")
          Toggle("Tribes filter",isOn:$tribesOnly).toggleStyle(.switch).controlSize(.small)
            .disabled(game.tribes.isEmpty)
          Text("Heroes tier list (\(totalGames) matches)  ⓘ").frame(width:336,alignment:.leading)
            .help("优先使用导入评级。缺失时按平均名次分组，A <4，B <4.07，C <4.3，D <4.6，其余为 E。")
        }
      }.padding(.horizontal,10).frame(height:32)
      if page == "Hero selection" {
        HStack(alignment:.top,spacing:6) {
          ForEach(game.offers,id:\.self) { id in
            ScrollView(showsIndicators:false) { heroCard(id) }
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
            BGSeries(values:game.rounds.map { Double($0.strength) },label:"Warband stats").frame(height:260)
            BGLineup(units:store.live?.board ?? game.last)
          } else {
            ForEach(game.rounds.reversed()) { r in
              HStack {
                Text("Turn \(r.id)")
                BGLineup(units:r.mine,size:35)
                VStack {
                  Text(bgDelta(r.damage))
                  if let odds = r.forecast {
                    Text("Win " + odds.percent(odds.wins) + " · " + String(odds.count))
                      .font(FSFont.ui(9)).help(odds.engine)
                  }
                }
                BGLineup(units:r.theirs,size:35)
                Button("Simulate") { BGSimulatorWindow.open(r,me:game.me,lib:lib) }
              }
            }
          }
          if game.rounds.isEmpty && page != "Opponent" { Text("Waiting for the first battle") }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
      }
      Text("v" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
        .font(FSFont.ui(9)).frame(maxWidth:.infinity,alignment:.leading).padding(5)
    }.buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(Color(hex:0xE4BDD4))
      .background(RadialGradient(colors:[Color(hex:0x4A153B),Color(hex:0x210219)],center:.center,startRadius:0,endRadius:420).opacity(0.985))
  }

  private func heroCard(_ id: String) -> some View {
    let s = stat(id)
    let places = localPlaces(id)
    let avg = s?.average ?? bgAvg(places)
    let dist = distribution(id)
    let peak = max(dist.max() ?? 1, 1)
    let pick = s?.pickRate
    let strategy = strategyStore.tips[id] ?? refPlainText(s?.strategy)
    let badges = s?.achievements ?? []
    return VStack(spacing:6) {
      Text(lib.bgName(id)).font(FSFont.ui(12,weight:.semibold)).foregroundStyle(BGInk.gold)
        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth:.infinity)
        .overlay(alignment:.leading) { Text(grade(s)).frame(width:19,height:19).overlay(Circle().stroke(BGInk.light)) }
      BGPortrait(hero:id,width:101,hp:lib.heroes.first { $0.id == id }?.health ?? 30)
      HStack(spacing:9) {
        ForEach(0..<3,id:\.self) { i in
          Image(systemName:"seal.fill").foregroundStyle(BGInk.gold).opacity(i < badges.count ? 1 : 0.3)
            .help(i < badges.count ? badges[i] : "–")
        }
      }
      Text("Finishes").foregroundStyle(BGInk.gold)
      rule
      HStack(alignment:.bottom,spacing:8) {
        ForEach(0..<8,id:\.self) { i in
          VStack(spacing:3) {
            Rectangle().fill(Color(hex:0xC18BB8)).frame(width:7,height:max(1,CGFloat(dist[i]/peak)*38))
            Text(String(i+1)).font(FSFont.ui(10))
          }
        }
      }.padding(8).background(Color.white.opacity(0.04))
      Text("Average position: \(bgNum(avg))")
      Text("Pick rate: \(pick.map { String(format:"%.1f%%",$0) } ?? "–")")
      Text("Matches played \(places.count)")
      Text("Strategies").foregroundStyle(BGInk.gold).padding(.top,14)
      rule
      Button(expanded == id ? (strategy.isEmpty ? "No strategy data" : strategy) : "Click to see recommended strategies") {
        expanded = expanded == id ? nil : id
      }.multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
      curveBlock(id).padding(.top,12)
      rule
    }.padding(10)
  }
  private var rule: some View { Rectangle().fill(BGInk.muted.opacity(0.5)).frame(height:1).padding(.vertical,5) }

  @ViewBuilder private func curveBlock(_ id: String) -> some View {
    if let g = curveStore.guide(for: id) {
      VStack(alignment: .leading, spacing: 1) {
        HStack {
          Text("Recommended curves").font(FSFont.ui(9)).foregroundStyle(FS.accent)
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
    } else {
      Text("Recommended curves").font(FSFont.ui(9)).foregroundStyle(FS.accent)
    }
  }
  private func turn(_ line: BGHeroCurveLine, _ index: Int) -> String {
    index < line.turns.count ? String(line.turns[index]) : "–"
  }

  private var tierList: some View {
    let list = stats.sorted { ($0.average ?? 99) < ($1.average ?? 99) }
    let grouped = Dictionary(grouping:list) { grade($0) }
    return VStack {
      if list.isEmpty { Text("No hero statistics") }
      ForEach(grouped.keys.sorted(),id:\.self) { key in
        HStack(alignment:.top) {
          Text(key).font(FSFont.ui(18)).frame(width:26).padding(.top,14)
          LazyVGrid(columns:Array(repeating:GridItem(.fixed(58)),count:4),spacing:7) {
            ForEach(grouped[key] ?? []) { row in
              BGPortrait(hero:row.id,width:48,hp:lib.heroes.first { $0.id == row.id }?.health ?? 30)
                .help(lib.bgName(row.id)+" · "+bgNum(row.average))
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
    return zip(names, BGStore.tribes).compactMap {
      text.contains($0) || text.contains($1.lowercased()) ? $1 : nil
    }
  }
}
