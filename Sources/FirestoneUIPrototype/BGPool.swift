import SwiftUI

struct TavernSpell: Identifiable, Codable {
  var id: String
  var name: String
  var tier: Int
  var cost: Int
  var text: String?
}

struct BGPool: View {
  @ObservedObject var store: BGStore
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var selectedTier: Int?
  @State private var tribe = ""
  @ObservedObject private var prefs = SettingsCenterBackend.shared
  @State private var chosen = 0
  private var modes:[Int] { [0] + (prefs.flag("bgsShowMechanicsTiers") ? [1] : []) + (prefs.flag("bgsMinionsListShowCompositions") ? [2] : []) }
  private var mode:Int { modes.contains(chosen) ? chosen : 0 }
  private var topTier:Int { prefs.flag("bgsShowTierSeven") ? 7 : 6 }
  @State private var expanded = ""
  var turn: Int
  var races: [String]
  var currentTier: Int
  private var tier: Int { min(topTier,selectedTier ?? max(1, currentTier)) }
  private var spells: [TavernSpell] {
    lib.bgSpells.filter { $0.tier == tier && tribe.isEmpty && lib.bgAllowed($0.id, duos:store.live?.game.duos ?? false) }.sorted {
      $0.name < $1.name
    }
  }
  private var pool: [RefMinion] {
    lib.minions.filter { m in
      let names = (m.races ?? []).map(BGStore.tribe)
      return m.isBaconPool && lib.bgAllowed(m.id,duos:store.live?.game.duos ?? false) && (prefs.flag("bgsShowTimewarped",false) || !(m.mechanics ?? []).contains("BACON_TIMEWARPED")) && m.tier == tier
        && (tribe.isEmpty || names.contains(tribe))
        && (races.isEmpty || names.isEmpty || names.contains("All")
          || !Set(names).isDisjoint(with: races))
    }
  }
  private var groups: [String: [RefMinion]] {
    if !prefs.flag("bgsGroupMinionsIntoTheirTribeGroup") { return ["All":pool] }
    return Dictionary(grouping: pool) { m in
      let names = (m.races ?? []).map(BGStore.tribe)
      return names.first(where: { races.contains($0) }) ?? names.first ?? "No tribe"
    }
  }
  private var mechanics: [String: [RefMinion]] {
    var grouped = [String: [RefMinion]]()
    for m in pool { for key in m.mechanics ?? [] { grouped[key, default: []].append(m) } }
    return grouped
  }
  var body: some View {
    VStack(spacing: 0) {
      if prefs.flag("bgsEnableTurnNumbertOverlay") { Text("Turn \(turn)").font(FSFont.ui(11, weight: .bold)).frame(
        maxWidth: .infinity, alignment: .leading
      ).frame(height: 19) }
      VStack(spacing: 5) {
        HStack(spacing: 0) {
          ForEach(modes, id: \.self) { i in
            Button {
              chosen = i
            } label: {
              Text(["Cards", "Mechanics", "Comps"][i]).font(FSFont.ui(10))
                .frame(maxWidth: .infinity).frame(height: 21)
                .foregroundStyle(i == mode ? BGInk.light : BGInk.muted)
                .background(i == mode ? BGInk.plum : Color.clear)
            }
          }
        }
        if mode != 2 { filters }
      }.padding(5).background(BGInk.base.opacity(0.94)).overlay(
        Rectangle().stroke(BGInk.gold.opacity(0.6)))
      if turn > 0 {
        ScrollView(showsIndicators: true) {
          LazyVStack(spacing: 0) {
            if mode == 2 {
              comps
            } else {
              let grouped = mode == 0 ? groups : mechanics
              if mode == 0 && !prefs.flag("bgsMinionListShowSpellsAtBottom") { spellRows }
              section("Tier \(tier)", pool.map(\.id))
              ForEach(
                grouped.keys.sorted {
                  ($0 == "No tribe" ? 1 : 0, $0) < ($1 == "No tribe" ? 1 : 0, $1)
                }, id: \.self
              ) { name in
                let list = grouped[name] ?? []
                section(name, list.map(\.id))
                ForEach(list.sorted { $0.name < $1.name }) { item in
                  row(item.id, lib.bgName(item.id), item.mechanics ?? [], nil, lib.bgText(item.id,fallback:item.text))
                }
              }
              if mode == 0 && prefs.flag("bgsMinionListShowSpellsAtBottom") { spellRows }
            }
          }
        }.background(Color(hex: 0x1B0112).opacity(0.94))
      }
    }.onChange(of:prefs.flag("bgsShowTribeTiers")) { if !$0 { tribe = "" } }.font(FSFont.ui(10)).foregroundStyle(Color(hex: 0xFFE2CD)).buttonStyle(.plain)
  }
  @ViewBuilder private var spellRows:some View {
    if !spells.isEmpty {
      section("Spell", spells.map(\.id))
      ForEach(spells) { spell in row(spell.id, spell.name, [], spell.cost, spell.text) }
    }
  }
  private var filters: some View {
    VStack(spacing: 6) {
      HStack(spacing: 1) {
        ForEach(1...topTier, id: \.self) { i in
          Button {
            selectedTier = selectedTier == i ? nil : i
          } label: {
            if prefs.flag("bgsUseNewTiersHeaderStyle") { BGTierShield(tier:i, size:25)
              .opacity(i == tier ? 1 : 0.78)
              .shadow(color:i == tier ? BGInk.gold : .clear,radius:2)
              .overlay(alignment:.bottom) {
                if i == tier { Capsule().fill(BGInk.gold).frame(width:15,height:1.5).offset(y:2) }
              }
              .contentShape(Rectangle())
            } else { Text(String(i)).frame(width:22,height:25).background(i == tier ? BGInk.muted : BGInk.plum,in:Circle()) }
          }.frame(maxWidth: .infinity).help("Tier \(i)").accessibilityLabel("酒馆 \(i) 星")
        }
        Button {
          selectedTier = nil
          tribe = ""
          store.pinned = []
        } label: {
          Image(systemName: "arrow.counterclockwise").frame(width: 20)
        }.help("Reset filters and pins")
      }
      let tribes = prefs.flag("bgsShowTribeTiers") ? (races.isEmpty ? BGStore.tribes : races) : []
      HStack(spacing: 2) {
        ForEach(tribes, id: \.self) { name in
          Button {
            tribe = tribe == name ? "" : name
          } label: {
            BGTribeBadge(tribe: name, size: tribes.count > 7 ? 15 : 22)
              .opacity(tribe.isEmpty || tribe == name ? 1 : 0.4)
          }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.padding(.vertical, 3)
  }
  private func section(_ name: String, _ ids: [String]) -> some View {
    let all = !ids.isEmpty && ids.allSatisfy { store.pinned.contains($0) }
    return Text(name).foregroundStyle(BGInk.light).frame(maxWidth: .infinity).frame(height: 19)
      .overlay(alignment: .trailing) {
        Button {
          var pins = store.pinned
          if all { pins.subtract(ids) } else { pins.formUnion(ids) }
          store.pinned = pins
        } label: {
          Image(systemName: all ? "pin.circle.fill" : "pin.circle")
        }.padding(.trailing, 10)
      }.background(BGInk.plum.opacity(0.88))
  }
  private func row(_ id: String, _ name: String, _ tags: [String], _ cost: Int?, _ text: String?)
    -> some View
  {
    Button {
      if !store.pinned.insert(id).inserted { store.pinned.remove(id) }
    } label: {
      HStack(spacing: 2) {
        if let cost {
          Text(String(cost)).foregroundStyle(BGInk.base).frame(width: 12, height: 12).background(
            BGInk.gold, in: Circle())
        }
        Text(name).lineLimit(1).minimumScaleFactor(0.8)
        Spacer(minLength: 1)
        if store.pinned.contains(id) { Image(systemName: "pin.fill").foregroundStyle(BGInk.gold) }
        BGPoolArt(id:id, url:BGTavernCard.imageURL(lib.bgOfficial[id]?.art))
          .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 1) {
              ForEach(Array(tags.prefix(3)), id: \.self) { tag in
                Text(String(tag.prefix(1))).font(FSFont.ui(8)).frame(width: 11, height: 11)
                  .background(BGInk.base, in: Circle()).overlay(Circle().stroke(BGInk.muted))
              }
            }
          }
      }.padding(.leading, 6).frame(height: 19).contentShape(Rectangle())
    }.font(FSFont.ui(9)).help(prefs.flag("bgsEnableMinionListMouseOver") ? refPlainText(text) + "\n" + tags.joined(separator: " · ") : "")
  }
  @ViewBuilder private var comps: some View {
    ForEach(store.external.comps ?? []) { entry in
      Button(entry.name ?? entry.id) { expanded = expanded == entry.id ? "" : entry.id }.padding(6)
      if expanded == entry.id {
        Text(entry.strategy ?? "").padding(4)
        ForEach(entry.cards ?? [], id: \.self) { row($0, lib.bgName($0), [], nil, nil) }
      }
    }
    if !store.complete.isEmpty || store.external.comps?.isEmpty != false {
      Text("Last warbands").foregroundStyle(BGInk.gold)
      ForEach(store.complete.prefix(6)) { game in
        DisclosureGroup {
          if game.last.isEmpty { Text("暂无阵容记录").foregroundStyle(BGInk.muted).padding(5) }
          ForEach(game.last) { u in
            row(u.card, lib.bgName(u.card) + "   " + String(u.attack) + "/" + String(u.health), [], nil, nil)
          }
        } label: {
          HStack(spacing: 4) {
            if BGHeroArtStore.heroImage(heroID: game.hero) != nil {
              BGPortrait(hero: game.hero, width: 28)
            } else {
              CardArtView(cardID: game.hero, height: 42).frame(width:28,height:32).clipShape(BGHeroArchShape())
            }
            Text(game.placement.map { "#\($0)" } ?? "–")
              .font(FSFont.ui(13, weight: .bold)).monospacedDigit()
              .foregroundStyle(game.placement == 1 ? BGInk.gold : BGInk.light)
              .frame(width: 19)
              .help(lib.bgName(game.hero) + " · " + game.placementLabel)
              .accessibilityLabel(lib.bgName(game.hero) + " · " + game.placementLabel)
            GeometryReader { geo in
              let lineup = Array(game.last.prefix(7))
              let count = CGFloat(max(1, lineup.count))
              let size = min(25, max(1, (geo.size.width - (count - 1) * 2) / count))
              BGLineup(units: lineup, size: size, spacing: 2)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            }
          }
          .frame(height: 38).contentShape(Rectangle())
        }.padding(.horizontal, 4)
      }
    }
  }
}
