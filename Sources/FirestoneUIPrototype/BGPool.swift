import SwiftUI

struct TavernSpell: Identifiable, Codable {
  var id: String
  var name: String
  var tier: Int
  var cost: Int
  var text: String?
}

extension RefMinion {
  func matchesShop(tier selected:Int,price:Int?) -> Bool {
    if let price { return timewarped && timewarpedCost == price }
    return !timewarped && tier == selected
  }
}

struct BGShopPrice: View {
  var price: Int
  var size: CGFloat = 20
  var body: some View {
    Group {
      if let art = LadderMedal.asset("timewarped_tier_"+String(price)) {
        Image(nsImage:art).resizable().interpolation(.high).scaledToFit()
      } else { Text(String(price)) }
    }.frame(width:size,height:size).accessibilityLabel("时空扭曲商店价格 \(price)")
  }
}

enum BGShopHighlights {
  static func autoTribe(_ hero:String) -> String? {
    let tribes = ["TB_BaconShop_HERO_78":"Elementals","TB_BaconShop_HERO_18":"Pirates",
      "TB_BaconShop_HERO_55":"Murlocs","TB_BaconShop_HERO_17":"Mechs","TB_BaconShop_HERO_37":"Demons"]
    return tribes[hero.components(separatedBy:"_SKIN").first ?? hero]
  }
  static func matches(_ card: RefMinion, filters: Set<String>) -> Bool {
    let races = (card.races ?? []).map(BGStore.tribe)
    return !filters.isDisjoint(with:races) || !filters.isDisjoint(with:card.mechanics ?? []) ||
      (races.contains("All") && !filters.isDisjoint(with:BGStore.tribes))
  }
}

// The game owns focus. Resolve visible rows on every overlay tick, even
// when a scroll moves a different card under a stationary pointer.
struct BGPoolLayout: Equatable, PreferenceKey {
  struct Row: Equatable {
    let id: String
    let rect: CGRect
  }
  var viewport: CGRect = .zero
  var rows: [Row] = []
  static let defaultValue = BGPoolLayout()
  static func reduce(value: inout BGPoolLayout, nextValue: () -> BGPoolLayout) {
    let next = nextValue()
    if !next.viewport.isEmpty { value.viewport = next.viewport }
    value.rows.append(contentsOf:next.rows)
  }
  @MainActor func previewFrame(width:CGFloat, anchor:CGRect, mouse:CGPoint, area:CGRect, zoom:CGFloat) -> CGRect {
    let left = anchor.minX - area.minX - 4
    let right = area.maxX - anchor.maxX - 4
    let scale = min(zoom,area.height/296,max(1,max(left,right))/width)
    let size = CGSize(width:width*scale,height:296*scale)
    let x = left >= right ? anchor.minX-4-size.width : anchor.maxX+4
    return OverlayPosition.clamp(CGRect(x:x,y:mouse.y-size.height/2,width:size.width,height:size.height),in:area)
  }
  func card(at mouse: CGPoint, in frame: CGRect) -> String? {
    guard frame.width > 0, frame.contains(mouse) else { return nil }
    let ratio = BGPool.designWidth / frame.width
    let point = CGPoint(x:(mouse.x-frame.minX)*ratio,y:(frame.maxY-mouse.y)*ratio)
    guard viewport.contains(point) else { return nil }
    return rows.first { $0.rect.contains(point) }?.id
  }
}

private extension View {
  func poolRegion(_ id: String? = nil) -> some View {
    background(GeometryReader { geo in
      let rect = geo.frame(in:.named("pool.content"))
      Color.clear.preference(key:BGPoolLayout.self, value:id.map {
        BGPoolLayout(rows:[.init(id:$0,rect:rect)])
      } ?? BGPoolLayout(viewport:rect))
    })
  }
}

struct TavernRelations: Decodable {
  let buddies:Set<String>
  let tribes:[String:[String]]
  let duos:Set<String>

  static let shared:TavernRelations = {
    for root in FSResources.roots {
      if let data = try? Data(contentsOf:root.appendingPathComponent("TavernRelations.json")),
         let result = try? JSONDecoder().decode(Self.self,from:data) { return result }
    }
    return Self(buddies:[],tribes:[:],duos:[])
  }()

  func matchesTribe(_ id:String, tribe:String, isDuos:Bool) -> Bool {
    (isDuos || !duos.contains(id)) && (tribes[id] ?? []).contains { BGStore.tribe($0) == tribe }
  }
}

struct BGPool: View {
  static let designWidth: CGFloat = 214
  static let headerHeight: CGFloat = 19
  static let dragHeaderRatio = headerHeight / designWidth
  @ObservedObject var store: BGStore
  @ObservedObject private var community = BGCommunity.shared
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var query = ""
  private var term:String { prefs.flag("bgsShowSingleTier",false) ? query.trimmingCharacters(in:.whitespacesAndNewlines) : "" }
  private func matches(_ name:String,_ text:String?) -> Bool {
    term.isEmpty || name.localizedCaseInsensitiveContains(term) || refPlainText(text).localizedCaseInsensitiveContains(term)
  }
  @State private var selectedTier: Int?
  @State private var shopPrice: Int?
  var browsing = false
  private var price: Int? { prefs.flag("bgsShowTimewarped") ? shopPrice : nil }
  @State private var tribe = ""
  @ObservedObject private var prefs = SettingsCenterBackend.shared
  @State private var chosen = 0
  private var modes:[Int] { [0] + (prefs.flag("bgsShowMechanicsTiers") ? [1] : []) + (prefs.flag("bgsMinionsListShowCompositions") ? [2] : []) + (showTrinkets ? [3] : []) + (prefs.flag("bgsShowBuddies",false) ? [4] : []) }
  private var mode:Int { modes.contains(chosen) ? chosen : 0 }
  private var topTier:Int { prefs.flag("bgsShowTierSeven") ? 7 : 6 }
  @State private var expanded = ""
  var turn: Int
  var races: [String]
  var currentTier: Int
  var layoutChanged: (BGPoolLayout) -> Void = { _ in }
  private var showTrinkets: Bool { prefs.flag("bgsShowTrinkets",false) }
  private var tier: Int { min(topTier,selectedTier ?? max(1, currentTier)) }
  private var spells: [TavernSpell] {
    guard price == nil else { return [] }
    return lib.bgSpells.filter { ($0.tier == tier || (!term.isEmpty && (1...topTier).contains($0.tier))) && tribe.isEmpty && lib.bgAllowed($0.id, duos:store.live?.game.duos ?? false) && matches($0.name,$0.text) }.sorted {
      $0.name < $1.name
    }
  }
  private var pool: [RefMinion] {
    lib.minions.filter { m in
      let names = (m.races ?? []).map(BGStore.tribe)
      return m.isBaconPool && lib.bgAllowed(m.id,duos:store.live?.game.duos ?? false) && (term.isEmpty || price != nil ? m.matchesShop(tier:tier,price:price) : !m.timewarped && (1...topTier).contains(m.tier))
        && (term.isEmpty || matches(lib.bgName(m.id),lib.bgText(m.id,fallback:m.text)))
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
    let all = prefs.flag("bgsShowAllMechanics",false)
    let common:Set<String> = ["TAUNT","BATTLECRY","DEATHRATTLE","REBORN","DIVINE_SHIELD","WINDFURY","VENOMOUS","MAGNETIC","POISONOUS","STEALTH","RALLY","AVENGE"]
    for m in pool {
      for key in m.mechanics ?? [] where key != "BACON_TIMEWARPED" && (all || common.contains(key)) {
        grouped[key,default:[]].append(m)
      }
    }
    return grouped
  }
  private var dragHeader: some View {
    let locked = prefs.flag("lockWidgetPositions",false)
    let showTurn = turn > 0 && prefs.flag("bgsEnableTurnNumbertOverlay")
    return HStack(spacing:5) {
      Text(showTurn ? "第\(turn)回合" : "卡池").font(FSFont.ui(11,weight:.bold))
      Spacer()
      Image(systemName:locked ? "lock.fill" : "arrow.up.and.down.and.arrow.left.and.right")
        .font(.system(size:10,weight:.semibold))
        .foregroundStyle(locked ? BGInk.muted : BGInk.light)
    }.padding(.horizontal,6).frame(height:Self.headerHeight)
      .background(BGInk.base.opacity(0.85)).contentShape(Rectangle())
      .help(locked ? "已锁定小组件位置，请在设置中解锁" : "拖动此栏移动卡池，双击恢复默认位置")
  }
  var body: some View {
    VStack(spacing: 0) {
      dragHeader
      VStack(spacing: 5) {
        HStack(spacing: 0) {
          ForEach(modes, id: \.self) { i in
            Button {
              chosen = i
            } label: {
              Text(["随从", "分类", "流派", "饰品", "伙伴"][i]).font(FSFont.ui(10))
                .frame(maxWidth: .infinity).frame(height: 21)
                .foregroundStyle(i == mode ? BGInk.light : BGInk.muted)
                .background(i == mode ? BGInk.plum : Color.clear)
            }
          }
        }
        if mode == 0 || mode == 1 {
          filters
          if prefs.flag("bgsShowSingleTier",false) {
            HStack {
              Image(systemName:"magnifyingglass")
              TextField(price == nil ? "按名称或描述搜索所有星级" : "搜索该价格",text:$query).textFieldStyle(.plain)
              if !query.isEmpty { Button { query = "" } label: { Image(systemName:"xmark.circle.fill") } }
            }.padding(4).background(Color.black.opacity(0.3))
          }
        }
      }.padding(5).background(BGInk.base.opacity(0.94)).overlay(
        Rectangle().stroke(BGInk.gold.opacity(0.6)))
      if turn > 0 || browsing {
        ScrollView(.vertical, showsIndicators: false) {
          LazyVStack(spacing: 0) {
            if mode == 4 {
              buddyRows
            } else if mode == 3 {
              trinketRows("")
            } else if mode == 2 {
              comps
            } else {
              let grouped = mode == 0 ? groups : mechanics
              if mode == 0 && !prefs.flag("bgsMinionListShowSpellsAtBottom") { spellRows }
              section(price.map { "时空扭曲商店 · \($0)" } ?? (term.isEmpty ? "\(tier) 星" : "所有星级 · \(pool.count)"), pool.map(\.id))
              ForEach(
                grouped.keys.sorted {
                  ($0 == "No tribe" ? 1 : 0, $0) < ($1 == "No tribe" ? 1 : 0, $1)
                }, id: \.self
              ) { name in
                let list = grouped[name] ?? []
                section(name, list.map(\.id))
                ForEach(list.sorted { $0.name < $1.name }) { item in
                  row(item.id, lib.bgName(item.id), (item.mechanics ?? []).filter { $0 != "BACON_TIMEWARPED" }, item.timewarped ? item.timewarpedCost : nil, lib.bgText(item.id,fallback:item.text))
                }
              }
              if mode == 0 && prefs.flag("bgsMinionListShowSpellsAtBottom") { spellRows }
              if mode == 0 && showTrinkets && !tribe.isEmpty && price == nil && prefs.flag("bgsIncludeTrinketsInTribeGroups") {
                trinketRows(tribe)
              }
            }
          }
        }.scrollIndicators(.never, axes:.vertical).poolRegion().background(Color(hex: 0x1B0112).opacity(0.94))
      }
    }.task(id:mode == 2 && store.statsConfig.source == .firestone) {
      if mode == 2 && store.statsConfig.source == .firestone { await community.load(.strats) }
    }.coordinateSpace(name:"pool.content").onPreferenceChange(BGPoolLayout.self,perform:layoutChanged)
      .onChange(of:prefs.flag("bgsShowTribeTiers")) { if !$0 { tribe = "" } }.font(FSFont.ui(10)).foregroundStyle(Color(hex: 0xFFE2CD)).buttonStyle(.plain)
  }
  @ViewBuilder private var buddyRows:some View {
    let cards = lib.minions.filter {
      TavernRelations.shared.buddies.contains($0.id) && lib.bgAllowed($0.id,duos:store.live?.game.duos ?? false)
    }
    let tiers = Dictionary(grouping:cards,by:\.tier)
    Text("伙伴图鉴 · "+String(cards.count)).foregroundStyle(BGInk.gold).padding(6)
    ForEach(tiers.keys.sorted(),id:\.self) { value in
      let list = (tiers[value] ?? []).sorted { ($0.name,$0.id) < ($1.name,$1.id) }
      section("伙伴 · \(value) 星",list.map(\.id))
      ForEach(list) { item in
        row(item.id,lib.bgName(item.id),(item.mechanics ?? []).filter { $0 != "BACON_BUDDY" },nil,lib.bgText(item.id,fallback:item.text))
      }
    }
  }
  @ViewBuilder private func trinketRows(_ selected:String) -> some View {
    let duos = store.live?.game.duos ?? false
    let items = lib.bgOfficial.filter { id,card in
      card.kind == 44 && card.allows(duos:duos) && (duos || !TavernRelations.shared.duos.contains(id))
        && (selected.isEmpty || (TavernRelations.shared.matchesTribe(id,tribe:selected,isDuos:duos) && matches(card.name,card.text)))
    }
      .sorted { ($0.value.name,$0.key) < ($1.value.name,$1.key) }
    if selected.isEmpty || !items.isEmpty {
      Text((selected.isEmpty ? "饰品图鉴 · " : "种族专属饰品 · ")+String(items.count)).foregroundStyle(BGInk.gold).padding(6)
    }
    ForEach(items,id:\.key) { item in
      DisclosureGroup {
        Text(refPlainText(item.value.text)).fixedSize(horizontal:false,vertical:true)
          .frame(maxWidth:.infinity,alignment:.leading).padding(5)
      } label: {
        HStack(spacing:3) {
          if let cost = item.value.cost { Text(String(cost)).foregroundStyle(BGInk.gold) }
          Text(item.value.name).lineLimit(1).minimumScaleFactor(0.8)
          Spacer(minLength:0)
          BGPoolArt(id:item.key,url:BGTavernCard.imageURL(item.value.art))
        }
      }.font(FSFont.ui(9)).padding(.horizontal,4).poolRegion(item.key)
    }
  }
  @ViewBuilder private var spellRows:some View {
    if !spells.isEmpty {
      section("法术", spells.map(\.id))
      ForEach(spells) { spell in row(spell.id, spell.name, [], spell.cost, spell.text) }
    }
  }
  private var filters: some View {
    VStack(spacing: 6) {
      HStack(spacing: 1) {
        ForEach(1...topTier, id: \.self) { i in
          Button {
            shopPrice = nil
            selectedTier = selectedTier == i ? nil : i
          } label: {
            if prefs.flag("bgsUseNewTiersHeaderStyle") { BGTierShield(tier:i, size:prefs.flag("bgsShowTimewarped") ? 18 : 24)
              .opacity(price == nil && i == tier ? 1 : 0.64)
              .shadow(color:price == nil && i == tier ? BGInk.gold : .clear,radius:2)
              .overlay(alignment:.bottom) {
                if price == nil && i == tier { Capsule().fill(BGInk.gold).frame(width:15,height:1.5).offset(y:2) }
              }
              .contentShape(Rectangle())
            } else { Text(String(i)).frame(width:17,height:25).background(price == nil && i == tier ? BGInk.muted : BGInk.plum,in:Circle()) }
          }.frame(maxWidth: .infinity).help("酒馆 \(i) 星").accessibilityLabel("酒馆 \(i) 星")
        }
        if prefs.flag("bgsShowTimewarped") {
          ForEach([1,2],id:\.self) { cost in
            Button {
              shopPrice = price == cost ? nil : cost
            } label: {
              BGShopPrice(price:cost,size:18)
                .opacity(price == cost ? 1 : 0.75)
                .shadow(color:price == cost ? BGInk.gold : .clear,radius:3)
            }.help("仅显示价格为 \(cost) 的时空扭曲随从")
          }
        }
        Button {
          shopPrice = nil
          selectedTier = nil
          query = ""
          tribe = ""
        } label: {
          Image(systemName: "arrow.counterclockwise").frame(width: 14)
        }.help("重置筛选")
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
    let labels = ["All":"全部","No tribe":"无随从类型","Beasts":"野兽","Demons":"恶魔","Dragons":"龙",
      "Elementals":"元素","Mechs":"机械","Murlocs":"鱼人","Naga":"纳迦","Pirates":"海盗","Quilboar":"野猪人",
      "Undead":"亡灵","Aberrations":"畸变怪","TAUNT":"嘲讽","BATTLECRY":"战吼","DEATHRATTLE":"亡语",
      "REBORN":"复生","DIVINE_SHIELD":"圣盾","WINDFURY":"风怒","VENOMOUS":"烈毒","MAGNETIC":"磁力"]
    return Text(labels[name] ?? name).foregroundStyle(BGInk.light).frame(maxWidth: .infinity).frame(height: 19)
      .overlay(alignment:.leading) {
        if prefs.flag("bgsShowTribesHighlight",false), !ids.isEmpty,
           BGStore.tribes.contains(name) || (mode == 1 && name == name.uppercased() && name.rangeOfCharacter(from:.uppercaseLetters) != nil) {
          Button {
            if !store.shopHighlights.insert(name).inserted { store.shopHighlights.remove(name) }
          } label: {
            Image(systemName:store.shopHighlights.contains(name) ? "eye.fill" : "eye")
              .foregroundStyle(store.shopHighlights.contains(name) ? BGInk.gold : BGInk.light)
              .frame(width:24,height:18)
          }.help("高亮酒馆中匹配此分类的随从")
        }
      }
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
        if let cost, price != nil {
          BGShopPrice(price:cost,size:15)
        } else if let cost {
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
    }.font(FSFont.ui(9))
      .frame(maxWidth:.infinity).poolRegion(id)
      .accessibilityHint(refPlainText(text))
  }
  private func compositionRows(_ title:String,_ ids:[String]) -> some View {
    VStack(spacing:0) {
      Text(title).foregroundStyle(BGInk.gold).padding(3)
      if ids.isEmpty { Text("暂无已核实卡牌").foregroundStyle(BGInk.muted).padding(4) }
      ForEach(ids,id:\.self) { id in
        let level = lib.bgOfficial[id]?.tier ?? 0
        let fade = prefs.flag("bgsMinionsListCompositionsFadeHigherTierCards",false) && currentTier > 0 && level > currentTier
        row(id,lib.bgName(id),[],nil,lib.bgText(id,fallback:nil)).opacity(fade ? 0.4 : 1)
      }
    }
  }
  @ViewBuilder private var comps: some View {
    let online = store.statsConfig.source == .firestone
    let entries = (online ? community.results[.strats]?.rows : nil) ?? store.external.comps ?? []
    if online && community.loading.contains(.strats) { Text("正在读取流派…").padding(5) }
    if online && community.failed.contains(.strats) {
      Button("流派更新失败 · 重试") { Task { await community.load(.strats,refresh:true) } }.foregroundStyle(BGInk.gold).padding(5)
    }
    // One stable child per composition in the lazy stack. Nested positional
    // IDs can otherwise reuse the first rows of a different expanded guide.
    ForEach(entries) { entry in
      VStack(spacing:0) {
        Button {
          expanded = expanded == entry.id ? "" : entry.id
        } label: {
          HStack {
            Text(entry.tier ?? "").foregroundStyle(BGInk.gold)
            Text(entry.compositionTitle).lineLimit(1).minimumScaleFactor(0.78)
            Spacer()
            Image(systemName: expanded == entry.id ? "chevron.up" : "chevron.down")
          }.padding(6).background(BGInk.base).contentShape(Rectangle())
        }
        if expanded == entry.id {
          let cards = lib.compositionCards(entry,duos:store.live?.game.duos)
          VStack(spacing:0) {
            BGCompositionGuide(entry:entry).padding(5)
            compositionRows("核心卡牌",cards.core)
            if !cards.addons.isEmpty { compositionRows("补充卡牌",cards.addons) }
            if cards.incomplete { Text("已隐藏未核实或模式不符的卡牌").foregroundStyle(BGInk.muted).padding(4) }
          }.id(entry.id)
        }
      }
    }
    if !store.complete.isEmpty || entries.isEmpty {
      Text("最近阵容").foregroundStyle(BGInk.gold)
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
              FramedHeroArt(width:28,height:32,health:nil) {
                CardArtView(cardID: game.hero,height:32)
              }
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
