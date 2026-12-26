import Charts
import SwiftUI

struct BGReplay: View {
  let game: BGGame
  @Environment(\.dismiss) var dismiss
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var turn = 0
  var body: some View {
    VStack {
      HStack {
        Text(lib.bgName(game.hero)).font(FSFont.ui(22)).foregroundStyle(FS.accent)
        Picker("回合", selection: $turn) {
          ForEach(game.rounds.indices, id: \.self) { Text(String(game.rounds[$0].id)).tag($0) }
        }.frame(width: 130)
        Spacer()
        Button("关闭") { dismiss() }
      }
      if !game.rounds.isEmpty { PlaybackBar(count:game.rounds.count,index:$turn) }
      if game.rounds.indices.contains(turn) {
        let r = game.rounds[turn]
        Text(lib.bgName(r.players.first { $0.id == r.rival }?.hero ?? ""))
        BGLineup(units: r.theirs, size: 60)
        Text(bgDelta(r.damage)).font(.title).foregroundStyle(FS.accent)
        BGLineup(units: r.mine, size: 60)
        ScrollView {
          ForEach(r.attacks.indices, id: \.self) { i in
            Text("\(i+1). " + r.attacks[i]).frame(maxWidth: .infinity, alignment: .leading).padding(
              5
            )
            .background(Color.white.opacity(i % 2 == 0 ? 0.07 : 0.02))
          }
        }
      }
    }.padding(20).frame(width: 780, height: 590).background(FS.background).foregroundStyle(FS.text)
  }
}
struct BGMonitor: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var page: String
  init(store:BGStore,initialPage:String = "Live stats") {
    self.store = store
    self._page = State(initialValue:initialPage)
  }
  @State private var replay: BGGame?
  var body: some View {
    VStack {
      HStack {
        ForEach(
          ["Hero selection", "Opponent", "Live stats", "Post-match stats", "Simulator"], id: \.self
        ) { id in
          Button(id) { page = id }.buttonStyle(.plain).foregroundStyle(
            page == id ? FS.accent : FS.tabInactive
          ).padding(8)
        }
        Spacer()
        Picker("", selection: $store.focusGame) {
          Text("Live / Latest").tag(Optional<String>.none)
          ForEach(store.games) { g in Text(g.start.formatted()).tag(Optional(g.id)) }
        }.frame(width: 200)
      }
      if page == "Simulator" {
        BGSimulator(store:store,seed:store.selected?.rounds.last,owner:store.selected?.me,seedTribes:store.selected?.tribes ?? []).id(store.selected?.id)
      } else if page == "Post-match stats",let game = store.selected {
        BGPostMatch(report:BGMatchReport(game),samples:store.complete,embedded:true).id(game.id)
      } else if let game = store.selected {
        FSPageScroll {
          VStack(alignment: .leading, spacing: 12) {
            if page == "Hero selection" {
              HStack(alignment: .top) {
                ForEach(game.offers, id: \.self) { id in offer(id) }
              }
            } else if page == "Opponent" {
              Text("All heroes").foregroundStyle(FS.accent)
              ForEach(game.players) { p in
                HStack {
                  BGPortrait(hero: p.hero, width: 45, hp: p.health)
                  Text(lib.bgName(p.hero)).frame(width: 130)
                  if let r = game.rounds.last(where: { $0.rival == p.id }) {
                    BGLineup(units: r.theirs)
                    Text("Turn \(r.id)")
                  } else {
                    Text("You have not fought this player yet")
                  }
                  Spacer()
                  Text("★ \(p.tier)").foregroundStyle(FS.accent)
                }.padding(8).background(Color.white.opacity(0.06))
              }
            } else {
              HStack {
                BGPortrait(hero: game.hero, width: 68)
                BGLineup(
                  units: store.live?.game.id == game.id && !game.ended
                    ? store.live?.board ?? [] : game.last, size: 54)
                Spacer()
                Button("Watch") { replay = game }
              }
              if page == "Live stats" {
                Text("各回合生命值").foregroundStyle(FS.accent)
                BGReportChart(report:BGMatchReport(game),samples:store.complete,tab:.health).frame(height:300)
              }
              if page != "Simulator" {
                Text("阵容数据").foregroundStyle(FS.accent)
                BGReportChart(report:BGMatchReport(game),samples:store.complete,tab:.stats).frame(height:265)
              }
              ForEach(game.rounds.reversed()) { r in
                HStack {
                  Text("T\(r.id)")
                  BGLineup(units: r.mine, size: 34)
                  Spacer()
                  Text(bgDelta(r.damage)).foregroundStyle((r.damage ?? 0) < 0 ? FS.loss : FS.win)
                  Spacer()
                  BGLineup(units: r.theirs, size: 34)
                  Button("Simulate") { BGSimulatorWindow.open(r, me: game.me, lib: lib, tribes:game.tribes) }
                }.padding(7).background(Color.white.opacity(0.055))
              }
            }
          }
        }
      } else {
        Text("Waiting for Battlegrounds").frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.sheet(item: $replay) { g in BGReplay(game: g).environmentObject(lib) }
  }
  func offer(_ id: String) -> some View {
    let samples = store.complete.filter { $0.hero == id }
    let places = samples.compactMap(\.placement)
    return VStack {
      Text(lib.bgName(id)).foregroundStyle(FS.accent)
      BGPortrait(hero: id, width: 86)
      Text("Avg. placement   " + bgNum(bgAvg(places)))
      BGDistribution(
        values: (1...8).map { p in
          Double(places.filter { $0 == p }.count) * 100 / Double(max(places.count, 1))
        })
      Text("Top 4   " + bgRate(places, 4))
      Text("Strategies").foregroundStyle(FS.accent)
      Text(store.external.heroes?.first { $0.id == id }?.strategy ?? "–")
      BGSeries(
        values: samples.first?.rounds.map { Double($0.strength) } ?? [], label: "Warband stats")
    }.frame(maxWidth: .infinity).padding(10).background(Color.white.opacity(0.055))
  }
}

@MainActor enum BGSimulatorWindow {
  static var window: NSWindow?
  static func open(_ r: BGRound, me: Int, lib: ReferenceLibraryBackend, tribes:[String] = []) {
    let win =
      window
      ?? NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 1040, height: 740),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.title = "Firestone · Simulator"
    win.contentView = NSHostingView(
      rootView: BGSimulator(store: .shared, seed: r, owner: me, seedTribes:tribes).environmentObject(lib).padding(14)
        .background(FS.background))
    if window == nil { win.center() }
    window = win
    win.makeKeyAndOrderFront(nil)
  }
}
struct BGUnitEditor: View {
  @State var unit: BGUnit
  var save: (BGUnit) -> Void
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading) {
      HStack {
        Text("攻击力")
        TextField("攻击力",value:$unit.attack,format:.number.grouping(.never))
        Stepper("",value:$unit.attack,in:0...1_000_000).labelsHidden()
      }
      HStack {
        Text("生命值")
        TextField("生命值",value:$unit.health,format:.number.grouping(.never))
        Stepper("",value:$unit.health,in:1...1_000_000).labelsHidden()
      }
      Toggle("剧毒", isOn:$unit.poison)
      Toggle("潜行", isOn:Binding(get:{unit.stealth ?? false},set:{unit.stealth = $0}))
      Toggle("嘲讽", isOn: $unit.taunt)
      Toggle("圣盾", isOn: $unit.shield)
      Toggle("复生", isOn: $unit.reborn)
      Toggle("烈毒", isOn: $unit.venom)
      Toggle("风怒", isOn: $unit.windfury)
      HStack {
        Button("取消") { dismiss() }
        Button("保存") { save(unit) }.disabled(!(0...1_000_000).contains(unit.attack) || !(1...1_000_000).contains(unit.health))
      }
    }.padding(22).frame(width: 320)
  }
}
