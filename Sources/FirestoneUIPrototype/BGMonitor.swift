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
        Picker("Turn", selection: $turn) {
          ForEach(game.rounds.indices, id: \.self) { Text(String(game.rounds[$0].id)).tag($0) }
        }.frame(width: 130)
        Spacer()
        Button("Close") { dismiss() }
      }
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
      if let game = store.selected {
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
                Text("Health by turn").foregroundStyle(FS.accent)
                Chart {
                  ForEach(game.rounds) { r in
                    ForEach(r.players) { p in
                      LineMark(x: .value("Turn", r.id), y: .value("Health", p.health))
                        .foregroundStyle(by: .value("Hero", lib.bgName(p.hero)))
                    }
                  }
                }.frame(height: 270)
              }
              if page != "Simulator" {
                BGSeries(values: game.rounds.map { Double($0.strength) }, label: "Warband stats")
                  .frame(height: 265)
              }
              ForEach(game.rounds.reversed()) { r in
                HStack {
                  Text("T\(r.id)")
                  BGLineup(units: r.mine, size: 34)
                  Spacer()
                  Text(bgDelta(r.damage)).foregroundStyle((r.damage ?? 0) < 0 ? FS.loss : FS.win)
                  Spacer()
                  BGLineup(units: r.theirs, size: 34)
                  Button("Simulate") { BGSimulatorWindow.open(r, me: game.me, lib: lib) }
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
  static func open(_ r: BGRound, me: Int, lib: ReferenceLibraryBackend) {
    let win =
      window
      ?? NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 1040, height: 740),
        styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.title = "Firestone · Simulator"
    win.contentView = NSHostingView(
      rootView: BGSimulator(store: .shared, seed: r, owner: me).environmentObject(lib).padding(14)
        .background(FS.background))
    if window == nil { win.center() }
    window = win
    win.makeKeyAndOrderFront(nil)
  }
}
struct BGSimulator: View {
  @ObservedObject var store: BGStore
  var seed: BGRound?
  var owner: Int?
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var round = BGRound(id: 1, rival: 2, mine: [], theirs: [], players: [], cap: 0)
  @State private var me = 1
  @State private var adding = 0
  @State private var result = BGForecast()
  @State private var running = false
  @State private var trace = false
  @State private var filter = ""
  @State private var selectedUnit: BGUnit?
  @State private var message = ""
  var body: some View {
    VStack(spacing: 14) {
      HStack {
        Stepper("Turn \(round.id)", value: $round.id, in: 1...100).fixedSize()
        Spacer()
        Text(result.count == 0 ? "" : result.engine + " · \(result.count) simulations")
        Button("Import last combat") { load() }
        Button("Reset") {
          round.mine = []
          round.theirs = []
          result = BGForecast()
        }
      }
      Spacer()
      portrait(round.rival)
      board($round.theirs, side: 2)
      HStack(spacing: 25) {
        Button(running ? "Simulating…" : "Simulate") { simulate() }.buttonStyle(.borderedProminent)
          .tint(FS.tabInactive)
          .disabled(running || round.mine.isEmpty && round.theirs.isEmpty)
        BGOddsView(odds: result)
        Button("Reposition") { round.mine.shuffle() }
        Button {
          trace = true
        } label: {
          Image(systemName: "play.rectangle")
        }.disabled(result.count == 0)
      }
      board($round.mine, side: 1)
      portrait(me)
      Spacer()
      Text(message).foregroundStyle(FS.loss)
      HStack {
        Spacer()
        Button("Import") { paste() }
        Button("Copy") {
          if let bytes = try? JSONEncoder().encode(round) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(decoding: bytes, as: UTF8.self), forType: .string)
          }
        }
      }
    }.foregroundStyle(FS.text).padding(18).background(Color.white.opacity(0.045))
      .onAppear { load() }.onChange(of: round) { _ in result = BGForecast() }
      .sheet(isPresented: Binding(get: { adding != 0 }, set: { if !$0 { adding = 0 } })) { picker }
      .sheet(isPresented: $trace) {
        VStack {
          Text("Basic combat example").foregroundStyle(FS.accent)
          ScrollView {
            ForEach(result.example.indices, id: \.self) { i in Text(result.example[i]) }
          }
          Button("Close") { trace = false }
        }.padding(20).frame(width: 510, height: 380)
      }
      .sheet(item: $selectedUnit) { unit in
        BGUnitEditor(unit: unit) { edited in
          if let i = round.mine.firstIndex(where: { $0.id == edited.id }) {
            round.mine[i] = edited
          } else if let j = round.theirs.firstIndex(where: { $0.id == edited.id }) {
            round.theirs[j] = edited
          }
          selectedUnit = nil
        }
      }
  }
  func portrait(_ seat: Int) -> some View {
    let hero = round.players.first { $0.id == seat }
    return HStack {
      Text("★ \(hero?.tier ?? 1)")
      BGPortrait(hero: hero?.hero ?? "", width: 72, hp: hero?.health ?? 30)
      Text(lib.bgName(hero?.hero ?? ""))
    }
  }
  func board(_ units: Binding<[BGUnit]>, side: Int) -> some View {
    HStack(spacing: 8) {
      ForEach(Array(units.wrappedValue.enumerated()), id: \.element.id) { i, u in
        Button {
          selectedUnit = u
        } label: {
          BGPiece(unit: u, size: 62)
        }.buttonStyle(.plain).help(lib.bgName(u.card))
          .contextMenu {
            Button("Move left") { units.wrappedValue.swapAt(i, i - 1) }.disabled(i == 0)
            Button("Move right") { units.wrappedValue.swapAt(i, i + 1) }.disabled(
              i + 1 >= units.wrappedValue.count)
            Button("Remove") { units.wrappedValue.remove(at: i) }
          }
      }
      if units.wrappedValue.count < 7 {
        Button {
          adding = side
        } label: {
          Image(systemName: "plus.circle").font(.title2)
        }.buttonStyle(.plain)
      }
    }.frame(height: 83)
  }
  var picker: some View {
    VStack {
      TextField("Search minions", text: $filter)
      List(
        lib.minions.filter {
          $0.isBaconPool && (filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter))
        }
      ) { m in
        Button("★ \(m.tier)   \(m.name)    \(m.attack)/\(m.health)") {
          let item = BGUnit(m, id: ((round.mine + round.theirs).map(\.id).max() ?? 100) + 1)
          if adding == 1 { round.mine.append(item) } else { round.theirs.append(item) }
          adding = 0
        }.buttonStyle(.plain)
      }
      Button("Close") { adding = 0 }
    }.padding().frame(width: 470, height: 530)
  }
  func load() {
    if let value = seed ?? store.selected?.rounds.last {
      round = value
      me = owner ?? store.selected?.me ?? 1
    }
  }
  func paste() {
    guard let text = NSPasteboard.general.string(forType: .string),
      let value = try? JSONDecoder().decode(BGRound.self, from: Data(text.utf8)),
      value.mine.count <= 7, value.theirs.count <= 7,
      (value.mine + value.theirs).allSatisfy({
        (0...1_000_000).contains($0.attack) && (1...1_000_000).contains($0.health)
      })
    else {
      message = "Invalid combat"
      return
    }
    round = value
    me = value.players.first { $0.id != value.rival && $0.hero == store.selected?.hero }?.id ?? me
    message = ""
  }
  func simulate() {
    let value = round
    running = true
    Task {
      let forecast = await BGEngine.shared.run(value, me: me, tribes: store.selected?.tribes ?? [])
      if value == round { result = forecast }
      running = false
    }
  }
}
struct BGUnitEditor: View {
  @State var unit: BGUnit
  var save: (BGUnit) -> Void
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading) {
      Stepper("Attack  \(unit.attack)", value: $unit.attack, in: 0...1_000_000)
      Stepper("Health  \(unit.health)", value: $unit.health, in: 1...1_000_000)
      Toggle("Taunt", isOn: $unit.taunt)
      Toggle("Divine Shield", isOn: $unit.shield)
      Toggle("Reborn", isOn: $unit.reborn)
      Toggle("Venomous", isOn: $unit.venom)
      Toggle("Windfury", isOn: $unit.windfury)
      HStack {
        Button("Cancel") { dismiss() }
        Button("Save") { save(unit) }
      }
    }.padding(22).frame(width: 320)
  }
}
