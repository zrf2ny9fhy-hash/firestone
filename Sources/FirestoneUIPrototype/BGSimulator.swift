import SwiftUI

private enum BGSlot: String, CaseIterable, Identifiable {
  var id:String { rawValue }
  case spell = "法术手牌"
  case hero = "英雄", minion = "随从", power = "英雄技能", reward = "任务奖励", trinket = "饰品"
  case secret = "奥秘", hand = "手牌", enchant = "附加效果", anomaly = "畸变"
  var kind:String {
    switch self {
    case .spell: return "Battleground_spell"
    case .hero: return "Hero"
    case .minion,.hand: return "Minion"
    case .power: return "Hero_power"
    case .reward: return "Battleground_quest_reward"
    case .trinket: return "Battleground_trinket"
    case .secret: return "Spell"
    case .enchant: return "Enchantment"
    case .anomaly: return "Battleground_anomaly"
    }
  }
  var path:WritableKeyPath<BGSideEffects,[BGEffect]> {
    switch self {
    case .power: return \.powers
    case .reward: return \.rewards
    case .trinket: return \.trinkets
    case .secret: return \.secrets
    default: return \.enchantments
    }
  }
}

private struct BGSimAction:ButtonStyle {
  @Environment(\.isEnabled) var enabled
  func makeBody(configuration:Configuration) -> some View {
    configuration.label.frame(width:108,height:32)
      .foregroundStyle(Color(hex:0x300D26))
      .background(Color(hex:configuration.isPressed ? 0xE7A1D3 : 0xD47ABB))
      .opacity(enabled ? 1 : 0.64)
  }
}

struct BGSimulator: View {
  @ObservedObject var store: BGStore
  var seed: BGRound?
  var owner: Int?
  var seedTribes = [String]()
  @EnvironmentObject private var lib:ReferenceLibraryBackend
  @State private var setup = BGSimulationSetup()
  @State private var previous:BGSimulationSetup?
  @State private var result = BGForecast()
  @State private var evaluated:BGSimulationSetup?
  @State private var task:Task<Void,Never>?
  @State private var revision = UUID()
  @State private var message = ""
  @State private var catalog = [String:BGSimCard]()
  @State private var initialized = false
  @State private var libraryReady = false
  @State private var hasEngine = false

  var body: some View {
    GeometryReader { proxy in
      ScrollView {
        VStack(spacing:8) {
          side(false)
          controls
          side(true)
          footer
        }.padding(.horizontal,16).padding(.vertical,10)
          .frame(maxWidth:.infinity,minHeight:proxy.size.height)
      }
    }
    .background(RadialGradient(colors:[Color(hex:0x552044),Color(hex:0x260C21)],center:.center,startRadius:0,endRadius:590))
    .foregroundStyle(BGInk.light).font(FSFont.ui(13)).environment(\.colorScheme,.dark)
    .task {
      if !initialized {
        initialized = true
        if let seed,let owner { setup = BGSimulationSetup(me:owner,round:seed,tribes:seedTribes) }
      }
      await lib.loadIfNeeded()
      let file = ReferenceLibraryCache.directoryURL.appendingPathComponent("bg-engine/cards.json")
      var items = await Task.detached { BGSimCard.read(file) }.value
      hasEngine = !items.isEmpty && FileManager.default.fileExists(atPath:file.deletingLastPathComponent().appendingPathComponent("engine.js").path)
      for m in lib.minions where items[m.id] == nil {
        items[m.id] = BGSimCard(id:m.id,kind:"Minion",name:m.name,text:refPlainText(m.text),unit:BGUnit(m,id:0))
      }
      for h in lib.heroes {
        var item = items[h.id] ?? BGSimCard(id:h.id,kind:"Hero",name:h.name,text:"",health:h.health+h.armor)
        item.name = h.name
        item.health = h.health + h.armor
        if let text = h.heroPower?.text {
          item.text = refPlainText(text)
          if let power = item.power, var skill = items[power] {
            skill.name = h.heroPower?.name ?? skill.name
            skill.text = item.text
            items[power] = skill
          }
        }
        items[h.id] = item
      }
      for id in Array(items.keys) where id.contains("_SKIN") {
        if let parent = id.components(separatedBy:"_SKIN").first, let base = items[parent], base.kind == "Hero", base.power == items[id]?.power {
          items[id]?.health = base.health
          items[id]?.text = base.text
        }
      }
      for t in lib.trinkets where items[t.id] == nil {
        items[t.id] = BGSimCard(id:t.id,kind:"Battleground_trinket",name:t.name,text:refPlainText(t.text))
      }
      catalog = items
      libraryReady = true
    }
    .onChange(of:setup) { _ in if task != nil { cancel() }; if setup != evaluated { result = BGForecast(); if evaluated != nil { message = ""; evaluated = nil } } }
    .onDisappear { cancel() }
  }

  private func side(_ mine:Bool) -> some View {
    let teammate = mine ? 9001 : 9002
    let paired = setup.partners?.players.contains { $0.id == teammate } == true
    return VStack(spacing:7) {
      if !mine { partnerButton(mine,paired,teammate) }
      HStack(spacing:8) {
        BGSimSide(round:$setup.round, mine:mine, seat:mine ? setup.me : setup.round.rival,
                  compact:paired,catalog:catalog)
        if paired {
          Divider()
          BGSimSide(round:Binding(get:{ setup.partners ?? emptyPartners },set:{ setup.partners = $0 }),
                    mine:mine,seat:teammate,compact:true,catalog:catalog)
        }
      }
      if mine { partnerButton(mine,paired,teammate) }
    }.disabled(task != nil)
  }
  private var emptyPartners:BGRound {
    BGRound(id:setup.round.id,rival:9002,mine:[],theirs:[],players:[],cap:0)
  }
  private func partnerButton(_ mine:Bool,_ paired:Bool,_ seat:Int) -> some View {
    Button {
      var r = setup.partners ?? emptyPartners
      if paired {
        r.players.removeAll { $0.id == seat }
        if mine { r.mine = []; r.friendlyEffects = nil } else { r.theirs = []; r.enemyEffects = nil }
      } else {
        r.players.append(BGPlayer(id:seat,hero:"",health:mine ? 30 : 40,rank:0,tier:6))
      }
      setup.partners = r.players.isEmpty ? nil : r
    } label: {
      HStack(spacing:10) {
        Image(systemName:paired ? "minus" : "plus")
        Text(paired ? "移除队友" : "添加队友").padding(.horizontal,16).padding(.vertical,6).border(BGInk.light)
      }
    }.buttonStyle(.plain)
  }
  private var controls:some View {
    VStack(spacing:5) {
      HStack(spacing:25) {
        Button(task == nil ? "模拟" : "停止") { if task == nil { run(false) } else { cancel() } }
          .disabled(task == nil && setup.round.mine.isEmpty && setup.round.theirs.isEmpty)
        Divider()
        BGOddsView(odds:result)
        Divider()
        Button("寻找最优站位") { run(true) }.disabled(setup.round.mine.count < 2 || task != nil)
          .help("分别测试原站位及每对随从交换位置后的胜率，保留实测胜率最高的方案")
      }.buttonStyle(BGSimAction())
        .frame(height:48)
      Text(message.isEmpty ? helpMessage : message)
        .font(FSFont.ui(11)).foregroundStyle(BGInk.light).lineLimit(2)
    }
  }
  private var helpMessage:String {
    if !libraryReady { return "正在读取战棋卡库…" }
    if !hasEngine { return "未安装战棋引擎。请先运行项目中的 tools/bg-engine/install.sh。" }
    return "点击加号配置阵容，右键调整站位。模拟仅包含引擎支持的已知效果。"
  }
  private var footer:some View {
    HStack(spacing:14) {
      Stepper("第\(setup.round.id)回合",value:$setup.round.id,in:1...100).fixedSize()
      Menu("种族 · \(setup.tribes.count)") {
        Button("不限") { setup.tribes = [] }
        ForEach(BGStore.tribes.indices,id:\.self) { i in
          let name = BGStore.tribes[i]
          let label = ["野兽","恶魔","龙","元素","机械","鱼人","纳迦","海盗","野猪人","亡灵","畸变"][i]
          Toggle(label,isOn:Binding(get:{setup.tribes.contains(name)},set:{ active in
            setup.tribes.removeAll { $0 == name }
            if active { setup.tribes.append(name) }
          }))
        }
      }.fixedSize().help("至少选择五个种族才能限制随机卡池")
      Button("畸变") { anomalyPicker = true }
        .help((setup.round.anomalies ?? []).map {lib.bgName($0)}.joined(separator:"、"))
      Button("导入所选对局") {
        guard let game = store.selected,let r = game.rounds.last else { message = "暂无战斗记录";return }
        replace(BGSimulationSetup(me:game.me,round:r,tribes:game.tribes),"已载入第\(r.id)回合")
      }
      Spacer()
      Button("导入") { paste() }
      Button("复制") {
        if let bytes = try? JSONEncoder().encode(setup) {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(String(decoding:bytes,as:UTF8.self),forType:.string)
          message = "阵容已复制"
        }
      }
      Button("还原") { if let previous { replace(previous,"已还原") } }.disabled(previous == nil)
      Button("重置") { replace(BGSimulationSetup(),"") }
    }.disabled(task != nil).buttonStyle(.plain)
      .sheet(isPresented:$anomalyPicker) {
        BGSimPicker(slot:.anomaly,catalog:catalog) { card in
          setup.round.anomalies = card.map { [$0.id] } ?? []
        }
      }
  }
  @State private var anomalyPicker = false
  private func replace(_ new:BGSimulationSetup,_ text:String) {
    evaluated = nil
    previous = setup
    setup = new
    message = text
    result = BGForecast()
  }
  private func paste() {
    guard let raw = NSPasteboard.general.string(forType:.string),raw.utf8.count <= 2_000_000 else {
      message = "剪贴板没有可读取的阵容";return
    }
    let data = Data(raw.utf8)
    var value = try? JSONDecoder().decode(BGSimulationSetup.self,from:data)
    if value == nil,let r = try? JSONDecoder().decode(BGRound.self,from:data) {
      let others = r.players.filter { $0.id != r.rival }
      let me = others.count == 1 ? others[0].id : store.games.first { $0.rounds.contains(r) }?.me
      guard let me else { message = "旧阵容缺少己方座位，请从原回放导入";return }
      value = BGSimulationSetup(me:me,round:r)
    }
    guard let value,value.valid else { message = "阵容格式或属性无效";return }
    replace(value,"已从剪贴板导入")
  }
  private func cancel() {
    revision = UUID()
    task?.cancel()
    task = nil
    message = ""
  }
  private func run(_ search:Bool) {
    guard libraryReady && hasEngine else { message = helpMessage; return }
    guard setup.tribes.isEmpty || setup.tribes.count >= 5 else { message = "请选满五个种族，或选择不限"; return }
    let snapshot = setup, token = UUID()
    revision = token
    result = BGForecast()
    message = search ? "正在比较候选站位…" : "正在模拟…"
    task = Task {
      let (round,odds,count) = await snapshot.evaluate(search:search)
      guard revision == token,!Task.isCancelled else { return }
      task = nil
      guard snapshot.valid else { message = "阵容属性或位置无效，请检查双方场面和手牌";return }
      guard odds.count > 0 else { message = "未取得有效结果，请检查本地战棋引擎与卡库";return }
      if search && round.mine != snapshot.round.mine {
        previous = snapshot
        setup.round.mine = round.mine
      }
      message = odds.engine + (search ? " · 单次换位搜索 · 合计 \(count) 次 · 可还原" : " · \(count) 次有效推演")
      evaluated = setup
      result = odds
    }
  }
}

private struct BGSimSide:View {
  @Binding var round:BGRound
  let mine:Bool
  let seat:Int
  let compact:Bool
  let catalog:[String:BGSimCard]
  @EnvironmentObject var lib:ReferenceLibraryBackend
  @State private var tierOpen = false
  @State private var countersOpen = false
  @State private var pick:BGSlot?
  @State private var editing:BGUnit?
  @State private var slotIndex = 0
  private var player:BGPlayer {
    get { round.players.first { $0.id == seat } ?? BGPlayer(id:seat,hero:"",health:30,rank:0,tier:6) }
    nonmutating set { round.players.removeAll { $0.id == seat };round.players.append(newValue) }
  }
  private var units:[BGUnit] {
    get { mine ? round.mine : round.theirs }
    nonmutating set { if mine { round.mine = newValue } else { round.theirs = newValue } }
  }
  private var effects:BGSideEffects {
    get { (mine ? round.friendlyEffects : round.enemyEffects) ?? BGSideEffects() }
    nonmutating set { if mine { round.friendlyEffects = newValue } else { round.enemyEffects = newValue } }
  }
  private var nextID:Int {
    let all = round.mine + round.theirs + (round.friendlyEffects?.hand ?? []) + (round.enemyEffects?.hand ?? [])
    return max(seat >= 9000 ? 40000 : 500,all.map(\.id).max() ?? 0)+1
  }
  var body:some View {
    VStack(spacing:7) {
      if !mine { portrait }
      board
      if mine { portrait }
    }.frame(maxWidth:.infinity)
      .sheet(item:$pick) { slot in
        BGSimPicker(slot:slot,catalog:catalog) { select($0,for:slot) }
      }.popover(isPresented:$countersOpen) {
        VStack(alignment:.leading) {
          counter("已施放酒馆法术","TavernSpellsCastThisGame")
          counter("已施放法术","SpellsCastThisGame")
          counter("本回合已打出卡牌","CardsPlayedThisTurn")
          counter("鲜血宝石攻击加成","BloodGemAttackBonus")
          counter("鲜血宝石生命加成","BloodGemHealthBonus")
        }.padding().frame(width:270)
      }.sheet(item:$editing) { unit in
        BGUnitEditor(unit:unit) { updated in
          if let i = units.firstIndex(where: { $0.id == updated.id }) { units[i] = updated }
          editing = nil
        }
      }
  }
  private func counter(_ name:String,_ key:String) -> some View {
    let value = Binding<Int>(get:{effects.counters[key] ?? 0},set:{effects.counters[key] = min(1000000,max(0,$0))})
    return HStack {
      Text(name)
      Spacer()
      TextField(name,value:value,format:.number.grouping(.never)).frame(width:64)
      Stepper("",value:value,in:0...1000000).labelsHidden()
    }
  }
  private func choose(_ kind:BGSlot,_ i:Int = 0) { slotIndex = i; pick = kind }
  private func select(_ item:BGSimCard?,for kind:BGSlot) {
    switch kind {
    case .minion,.hand,.spell:
      guard var u = item?.unit else { return }
      u.id = nextID
      if kind == .minion && units.count < 7 { units.append(u) }
      if kind != .minion && effects.hand.count < 10 { effects.hand.append(u) }
    case .hero:
      var p = player
      p.hero = item?.id ?? ""
      p.power = item?.power
      p.health = max(1,item?.health ?? (mine ? 30 : 40))
      player = p
      effects.powers = p.power.map { [BGEffect(id:seat*100+600000,card:$0)] } ?? []
    default:
      let key = kind.path
      var selected = effects[keyPath:key]
      if selected.indices.contains(slotIndex) { selected.remove(at:slotIndex) }
      if let item {
        let code = BGSlot.allCases.firstIndex(of:kind) ?? 0
        let base = seat*100+600000+code*10
        let used = Set(selected.map(\.id))
        let id = (base...base+9).first { !used.contains($0) } ?? nextID
        selected.insert(BGEffect(id:id,card:item.id),at:min(slotIndex,selected.count))
      }
      effects[keyPath:key] = selected
      if kind == .power { player.power = item?.id }
    }
  }
  private var portrait:some View {
    HStack(spacing:compact ? 6 : 16) {
      socket(.reward,0)
      socket(.reward,1)
      VStack(spacing:2) {
        Button { choose(.hero) } label: {
          ZStack {
            if !player.hero.isEmpty { BGPortrait(hero:player.hero,width:68,hp:player.health) }
            else {
              BGHeroArchShape().stroke(BGInk.gold,lineWidth:2).frame(width:66,height:76)
                .overlay(alignment:.bottomTrailing) { Text(String(player.health)).font(.system(size:16,weight:.bold)).foregroundStyle(.white) }
            }
          }.contentShape(Rectangle()).overlay(alignment:.top) { plus.offset(y:-6) }
        }.help(player.hero.isEmpty ? "选择英雄" : lib.bgName(player.hero))
          .overlay(alignment:.topTrailing) {
            Button { tierOpen.toggle() } label: { BGTierShield(tier:player.tier,size:24) }
              .buttonStyle(.plain).help("酒馆等级").offset(x:14,y:10)
              .popover(isPresented:$tierOpen) {
                HStack {
                  ForEach(1...7,id:\.self) { n in
                    Button { player.tier = n; tierOpen = false } label: { BGTierShield(tier:n,size:32) }
                      .buttonStyle(.plain).help("\(n) 级酒馆")
                  }
                }.padding()
              }
          }
        HStack(spacing:4) {
          TextField("生命值",value:Binding(get:{player.health},set:{player.health = min(1000000,max(1,$0))}),format:.number.grouping(.never))
            .textFieldStyle(.plain).multilineTextAlignment(.center).frame(width:40).background(.white.opacity(0.08))
            .help("生命值（含护甲）")
          Menu("效果") {
            Button("对局计数器") { countersOpen = true }
            Button("英雄技能") { choose(.power) }
            if !effects.powers.isEmpty {
              Toggle("技能已使用",isOn:Binding(get:{effects.powers.first?.used == true},set:{ if !effects.powers.isEmpty {effects.powers[0].used = $0} }))
            }
            Button("添加手牌（\(effects.hand.count)/10）") { choose(.hand) }.disabled(effects.hand.count >= 10)
            Button("添加法术手牌") { choose(.spell) }.disabled(effects.hand.count >= 10)
            ForEach(effects.hand) { u in Button("移除 " + lib.bgName(u.card)) { effects.hand.removeAll { $0.id == u.id } } }
            ForEach([BGSlot.secret,.enchant],id:\.self) { kind in
              let list = effects[keyPath:kind.path]
              Button("添加" + kind.rawValue) { choose(kind,list.count) }.disabled(list.count >= 9)
              ForEach(list,id:\.id) { effect in
                Button("移除 " + lib.bgName(effect.card)) { effects[keyPath:kind.path].removeAll { $0.id == effect.id } }
              }
            }
          }.menuStyle(.borderlessButton).fixedSize().help(player.power.map { lib.bgName($0) } ?? "设置英雄技能与手牌")
        }.font(FSFont.ui(11))
      }
      socket(.trinket,0)
      socket(.trinket,1)
    }.padding(.top,7).buttonStyle(.plain)
  }
  private var plus:some View {
    Image(systemName:"plus.circle").font(.system(size:16)).background(Color(hex:0x440F34),in:Circle())
  }
  private func socket(_ kind:BGSlot,_ i:Int) -> some View {
    let list = effects[keyPath:kind.path]
    let id = list.indices.contains(i) ? list[i].card : ""
    return Button { choose(kind,i) } label: {
      Circle().fill(Color(hex:0x400B30)).frame(width:34,height:34)
        .overlay { if !id.isEmpty { CardArtView(cardID:id,height:36).frame(width:34,height:34).clipShape(Circle()) } }
        .overlay(Circle().stroke(BGInk.gold.opacity(0.65)))
        .overlay(alignment:.top) { plus.scaleEffect(0.77).offset(y:-7) }
    }.help(kind.rawValue + (id.isEmpty ? "" : " · " + lib.bgName(id)))
  }
  private var board:some View {
    HStack(spacing:compact ? 3 : 8) {
      ForEach(Array(units.enumerated()),id:\.element.id) { i,u in
        Button { editing = u } label: { BGPiece(unit:u,size:compact ? 37 : 56) }
          .help(lib.bgName(u.card)).contextMenu {
            Button("左移") { units.swapAt(i,i-1) }.disabled(i == 0)
            Button("右移") { units.swapAt(i,i+1) }.disabled(i+1 >= units.count)
            Button("移除") { units.removeAll { $0.id == u.id } }
          }
      }
      if units.count < 7 {
        Button { choose(.minion) } label: {
          Ellipse().fill(Color(hex:0x410830)).overlay(Ellipse().stroke(BGInk.light, lineWidth:1.4))
            .frame(width:compact ? 36 : 49,height:compact ? 43 : 56).contentShape(Rectangle()).overlay(alignment:.top) { plus.offset(y:-6) }
        }.help("添加随从")
      }
    }.buttonStyle(.plain).frame(height:72)
  }
}

private struct BGSimPicker:View {
  let slot: BGSlot
  let catalog:[String:BGSimCard]
  let onSelect:(BGSimCard?)->Void
  @EnvironmentObject var lib:ReferenceLibraryBackend
  @Environment(\.dismiss) var dismiss
  @State private var query = ""
  @State private var chosen:BGSimCard?
  @State private var pool = [BGSimCard]()
  @FocusState private var focus:Bool

  private var matches:[BGSimCard] {
    let key = query.trimmingCharacters(in:.whitespacesAndNewlines)
    return key.isEmpty ? pool : pool.filter {
      [$0.id,$0.name,$0.text,catalog[$0.id]?.name ?? "",$0.unit?.golden == true ? "金色" : ""]
        .contains { $0.localizedCaseInsensitiveContains(key) }
    }
  }

  @ViewBuilder private func icon(_ item:BGSimCard) -> some View {
    if slot == .hero { BGPortrait(hero:item.id,width:60) }
    else if let unit = item.unit,slot != .spell { BGPiece(unit:unit,size:55) }
    else { CardArtView(cardID:item.id,height:60).frame(width:80,height:60).clipped() }
  }

  private func tile(_ item:BGSimCard) -> some View {
    let active = chosen?.id == item.id
    let name = (item.unit?.golden == true ? "金 · " : "") + item.name
    let hint = item.name + "  " + item.id + "\n" + item.text
    return Button { chosen = item } label: {
      VStack {
        icon(item).frame(height:74)
        Text(name).lineLimit(1).truncationMode(.tail)
      }.frame(maxWidth:.infinity).frame(height:105)
        .background(Color.white.opacity(active ? 0.16 : 0.035))
        .overlay(Rectangle().stroke(active ? BGInk.gold : Color.clear))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).help(hint)
  }

  var body:some View {
    let list = matches
    VStack(spacing:14) {
      HStack {
        Text("选择" + slot.rawValue).font(FSFont.ui(19)).foregroundStyle(BGInk.gold)
        Spacer()
        Text("\(list.count) 项")
        TextField("按名称、效果或编号搜索",text:$query).focused($focus).frame(width:265)
          .onChange(of:query) { _ in chosen = nil }
      }
      HStack(spacing:15) {
        if let item = chosen {
          icon(item)
          VStack(alignment:.leading,spacing:5) {
            Text(item.name+"  ·  "+item.id).bold().foregroundStyle(BGInk.gold)
            Text(item.text).lineLimit(4).help(item.text)
          }
        } else { Text(slot == .spell ? "酒馆法术和其他法术仅作为手牌，不自动施放。" : "选择一项查看详情，卡库包含历代版本。") }
        Spacer()
      }.padding(.horizontal).frame(height:100).background(.white.opacity(0.045))
      ScrollView {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:5),spacing:7) {
          ForEach(list) { item in
            tile(item)
          }
        }
        if list.isEmpty { Text(pool.isEmpty ? "未读取到该类卡牌，请检查战棋卡库" : "未找到匹配项").padding() }
      }
      HStack {
        if ![BGSlot.hand,.minion,.spell].contains(slot) {
          Button("移除") { onSelect(nil);dismiss() }
        }
        Spacer()
        Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("确定") { if let chosen { onSelect(chosen);dismiss() } }
          .disabled(chosen == nil).keyboardShortcut(.defaultAction)
      }
    }.padding(18).frame(width:735,height:540)
      .background(Color(hex:0x2B0C23)).foregroundStyle(BGInk.light).font(FSFont.ui(13))
      .environment(\.colorScheme,.dark)
      .task(id:catalog.count) {
        focus = true
        var values = [BGSimCard]()
        for var item in catalog.values where item.kind == slot.kind || (slot == .spell && item.kind == "HandSpell") {
          let label = lib.bgName(item.id)
          if label != item.id { item.name = label }
          let power = item.power ?? ""
          let text = !power.isEmpty ? lib.bgText(power,fallback:catalog[power]?.text) : nil
          let localized = lib.bgText(item.id,fallback:nil)
          let heroText = slot == .hero && !item.text.isEmpty ? item.text : nil
          item.text = refPlainText(localized ?? heroText ?? text ?? item.text)
          values.append(item)
          if values.count.isMultiple(of:100) { await Task.yield();if Task.isCancelled { return } }
        }
        let preferred = Set(lib.bgOfficial.keys).union(lib.heroes.map(\.id))
        pool = values.sorted {
          let a = preferred.contains($0.id) ? 0 : 1
          let b = preferred.contains($1.id) ? 0 : 1
          return (a,$0.name,$0.id) < (b,$1.name,$1.id)
        }
      }
  }
}
