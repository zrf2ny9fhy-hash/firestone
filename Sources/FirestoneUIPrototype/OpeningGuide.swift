import SwiftUI

struct OpeningScope: Equatable {
  var rank = "All ranks"
  var opponent = ""
  var time = "All time"
  var first: Bool?
  var personalOnly = false

  func sample(_ games: [LocalGame], id: String) -> [LocalGame] {
    games.filter {
      $0.won != nil && $0.matches(time: time, rank: rank, deckID: id)
        && (opponent.isEmpty || $0.opponent == opponent)
        && (first == nil || $0.first == first)
    }
  }

  static func rates(_ games: [LocalGame]) -> [String: TrackerStatDatabase.OpeningRate] {
    var rows = [String: [Bool: [Double]]]()
    for game in games {
      guard let won = game.won else { continue }
      for (id, kept) in game.kept {
        rows[id, default: [:]][kept, default: []].append(won ? 100 : 0)
      }
    }
    return rows.mapValues { row in
      let kept = row[true] ?? []
      let swapped = row[false] ?? []
      let n = kept.count + swapped.count
      let impact =
        kept.isEmpty || swapped.isEmpty
        ? nil
        : kept.reduce(0, +) / Double(kept.count) - swapped.reduce(0, +) / Double(swapped.count)
      return .init(games: n, kept: 100 * Double(kept.count) / Double(n), impact: impact)
    }
  }
}

enum OpeningLayout {
  static func frame(in area: CGRect, lobby: Bool, count: Int, title: CGFloat) -> CGRect {
    let h = area.height - title
    let scale = min(1.6, max(0.68, min(area.width * 0.166 / 240, h / 720)))
    let w = 240 * scale
    let height = min(
      h * (lobby ? 0.89 : 0.80),
      (CGFloat(max(1, count)) * 19.4 + (lobby ? 330 : 142)) * scale)
    let x = lobby ? area.maxX - area.width * 0.057 - w : area.minX + area.width * 0.086
    let y =
      lobby
      ? area.maxY - title - h * 0.054 - height
      : area.maxY - title - min(h * 0.286, h - height) - height
    return CGRect(x: x, y: y, width: w, height: height)
  }
}

// A single component for both the pre-queue and in-match deck lists.
// Use fixed design units for the columns so the header and rows stay aligned.
struct TrackerRunes: View {
  let deck: LiveDeck
  let catalog:[String:RefCard]
  @ObservedObject private var settings = SettingsCenterBackend.shared
  var body:some View {
    if settings.flag("overlayShowDkRunes",false) {
      let cards = deck.cards.keys.compactMap { catalog[$0] }
      let runes = ConstructedDeckbuilderBackend.requiredRunes(cards.compactMap { $0.runeCosts })
      TrackerRuneIcons(runes:runes)
    }
  }
}

struct TrackerRuneIcons: View {
  let runes:[String]
  var body:some View {
    if !runes.isEmpty {
        HStack(spacing:2) {
          ForEach(0..<3,id:\.self) { i in
            let name = i < runes.count ? runes[i] : "empty"
            if let art = RuneIconStore.image(name) {
              Image(nsImage:art).resizable().scaledToFit().frame(width:16,height:16)
            } else {
              Text(["Frost":"冰","Blood":"血","Unholy":"邪"][name] ?? "·")
            }
          }
        }.help("套牌中的已知符文需求，空位表示未知")
    }
  }
}

struct OpeningGuide: View {
  @ObservedObject var model: LiveOverlay
  @ObservedObject private var official = OfficialCardCatalog.shared
  @ObservedObject private var firestone = FirestoneMulliganBackend.shared
  @ObservedObject private var hub = IndependentStats.shared
  private var fsActive: Bool { hub.uses(.constructed) && firestone.applies(to:deck) && model.openingScope == OpeningScope() }
  let lobby: Bool
  private var deck: LiveDeck? { model.selected }
  @State private var sort = 0
  @State private var ascending = false
  private var ids: [String] {
    let source = model.independentOpening
    func metric(_ id: String) -> Double? {
      if sort == 1 { return model.catalog[id]?.cost.map(Double.init) }
      let rate = source != nil ? source?.opening(id) : fsActive ? firestone.rates[id] : model.rates[id]
      return sort == 0 ? rate?.kept : rate?.impact
    }
    let ids = deck.map { Array($0.cards.keys) } ?? Array(Set(model.state.match.opening.values))
    return ids.sorted {
      let a = metric($0)
      let b = metric($1)
      if a == b { return (model.catalog[$0]?.cost ?? 0, $0) < (model.catalog[$1]?.cost ?? 0, $1) }
      guard let a, let b else { return a != nil }
      return ascending ? a < b : a > b
    }
  }
  private var opponents: [String] {
    Array(
      Set(
        LocalHistory.shared.games.filter { $0.deck.id == "live-" + (deck?.code ?? "") }.map(
          \.opponent))
    ).sorted()
  }

  var body: some View {
    GeometryReader { geo in
      let scale = max(1,geo.size.width) / 240
      VStack(spacing: 0) {
        header.frame(height: lobby ? 119 : 106)
        HStack(spacing: 0) {
          ForEach(0..<3, id: \.self) { index in
            Button {
              ascending = sort == index ? !ascending : index == 1
              sort = index
            } label: {
              HStack(spacing: 2) {
                Text(["保留率%", "卡牌", "影响"][index])
                Image(
                  systemName: sort == index
                    ? (ascending ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                    : "arrowtriangle.up.arrowtriangle.down.fill"
                )
                .font(.system(size: 6)).foregroundStyle(sort == index ? TrackerColors.gold : .white)
              }.frame(width: index == 1 ? 122 : 59).contentShape(Rectangle())
            }
          }
        }.buttonStyle(.plain).font(FSFont.ui(9.1, weight: .semibold)).foregroundStyle(
          Color(hex: 0xE9D2BB)
        ).frame(height: 28)
        ScrollView(showsIndicators: false) {
          VStack(spacing: 1.4) {
            ForEach(ids, id: \.self) { id in row(id) }
          }
        }
        if lobby {
          VStack(spacing: 9) {
            Text("套牌数据").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(TrackerColors.gold)
            if let source = model.independentOpening {
              totals(source.source+" · 天梯职业统计",games:source.games,rate:source.frame.rate(source.prefix+"all/game").map { String(format:"%.1f%%",$0) })
                .help(source.detail("all"))
            } else if hub.uses(.constructed) {
              totals("Firestone · 套牌类型",games:fsActive ? firestone.games : nil,rate:fsActive ? firestone.winrateLabel : nil)
                .help("匹配到的套牌类型汇总，覆盖同类型不同牌表")
            } else if hub.source(.constructed) == .legacy, let exact = model.exactMeta {
              totals("自定义 · 相同牌表",games:exact.games,rate:exact.winrateLabel)
            }
            let personal = model.previewTotals
            totals(
              "你的统计数据", games: personal?.games,
              rate: (personal?.games ?? 0) > 0 ? personal?.winRateLabel : nil)
          }.frame(height: 171)
        }
      }.padding(.vertical, 4)
        .frame(width: 240, height: geo.size.height / scale)
        .foregroundStyle(TrackerColors.blue).font(FSFont.ui(10))
        .background(TrackerColors.panel.opacity(0.97), in: RoundedRectangle(cornerRadius: 9))
        .scaleEffect(scale, anchor: .topLeading)
    }
    .task(id:model.openingRequest) { await model.loadOpeningStats() }
  }

  private var header: some View {
    VStack(spacing: 3) {
      HStack(spacing:5) {
        Text("卡牌起手调度总览").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(TrackerColors.gold)
        if let deck { TrackerRunes(deck:deck,catalog:model.catalog) }
      }.frame(height:17)
      if lobby {
        Menu {
          Button("自动识别") { model.manualCode = nil }
          Divider()
          ForEach(model.state.decks.decks.keys.sorted(), id: \.self) { key in
            if let d = model.state.decks.decks[key] {
              Button(d.name) { model.manualCode = d.code }
            }
          }
        } label: {
          Text(deck?.name ?? "选择套牌")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(width: 184, height: 22)
        // AppKit may redraw a borderless menu title in the system's light appearance.
        // Keep the native menu for keyboard and pointer input, with a fixed-contrast face.
        .overlay {
          HStack(spacing: 5) {
            Text(deck?.name ?? "选择套牌")
              .font(FSFont.ui(12, weight: .semibold))
              .lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
          }
          .foregroundStyle(Color(hex: 0xFFE4A1)).padding(.horizontal, 6)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(TrackerColors.panelAlt)
          .border(TrackerColors.blue.opacity(0.6))
          .allowsHitTesting(false).accessibilityHidden(true)
        }
        .help(deck?.name ?? "选择套牌")
        HStack(spacing:4) {
          ZStack {
            if let r = model.ladder { SmallLadderMedal(rank:r.rank,mode:r.format) }
          }.frame(width:23,height:23)
          Text(model.ladder?.localized ?? "段位识别中…").foregroundStyle(TrackerColors.gold)
            .font(FSFont.ui(10)).monospacedDigit().frame(width:112,alignment:.leading)
        }.frame(height:23)
      } else {
        Text(deck?.name ?? "起手牌").foregroundStyle(TrackerColors.gold).font(FSFont.ui(12))
          .frame(width:222,height:22).truncationMode(.middle)
      }
      filters.frame(height:32)
      let format = model.ladder?.format ?? deck?.format ?? model.state.match.format
      Group {
        if let source = model.independentOpening {
          Text(source.source+" · 天梯职业汇总 · "+String(source.games)+" 场 · "+source.time())
            .font(FSFont.ui(9)).help(source.label)
        } else if fsActive {
          Text("\(LadderReading(format:format,rank:nil).localized) · Firestone · \(firestone.archetype) · \(firestone.games) 场").font(
            FSFont.ui(9))
        } else {
          Text("\(LadderReading(format:format,rank:nil).localized) · 本机 · \(model.openingGames) 场对战").font(
            FSFont.ui(9))
        }
      }.frame(width:232,height:13).truncationMode(.middle)
    }.frame(width:240).lineLimit(1)
      .transaction { $0.animation = nil }
      .environment(\.colorScheme, .dark)
  }

  // Keep AppKit menu metrics out of the layout as the overlay changes focus.
  private func filterMenu<Items:View>(_ title:String, width:CGFloat,
                                      @ViewBuilder items: () -> Items) -> some View {
    Menu(content:items) { Text(title) }
      .frame(width:width,height:14)
      .overlay {
        Text(title).underline().font(FSFont.ui(9.5)).foregroundStyle(TrackerColors.blue)
          .frame(maxWidth:.infinity,maxHeight:.infinity).background(TrackerColors.panel)
          .allowsHitTesting(false).accessibilityHidden(true)
      }
  }

  private var filters: some View {
    VStack(spacing: 3) {
      HStack(spacing: 4) {
        filterMenu(fsActive ? "传说" : rankName(model.openingScope.rank), width:58) {
          ForEach(LocalGame.ranks, id: \.self) { rank in
            Button(rankName(rank)) { model.openingScope.rank = rank }
          }
        }
        Text("·")
        filterMenu("对战 " + (model.openingScope.opponent.isEmpty ? "所有职业" : model.openingScope.opponent), width:88) {
          Button("所有职业") { model.openingScope.opponent = "" }
          ForEach(opponents, id: \.self) { op in Button(op) { model.openingScope.opponent = op } }
        }
        Text("·")
        filterMenu(fsActive ? "最近补丁" : period(model.openingScope.time), width:54) {
          ForEach(["All time", "Past 7 days", "Past 30 days"], id: \.self) { t in
            Button(period(t)) { model.openingScope.time = t }
          }
        }
      }
      HStack(spacing: 5) {
        filterMenu(model.openingScope.first.map { $0 ? "先攻" : "后攻" } ?? "先后手", width:45) {
          Button("先后手") { model.openingScope.first = nil }
          Button("先攻") { model.openingScope.first = true }
          Button("后攻") { model.openingScope.first = false }
        }
        filterMenu(model.independentOpening?.source ?? (fsActive ? "Firestone" : "本机套牌"), width:78) {
          Button(hub.independentFor(.constructed) ? "跟随数据与统计 · 职业汇总" : (hub.uses(.constructed) ? "Firestone · 传说 · 最近补丁" : "本机 · 当前套牌")) { model.openingScope = OpeningScope() }
          Button("仅使用本机对局") { model.openingScope.personalOnly = true }
        }.help(hub.independentFor(.constructed) ? "默认按天梯模式和职业汇总。选择段位、时间、对手、先后手后改用当前套牌的本机对局。" : fsActive ? "按套牌类型匹配。影响为换牌后在手胜率相对该类型平均胜率的变化。" :
          "使用本机样本。筛选职业、时间、段位或先后手时仅统计本机战绩。选择社区可重置筛选。")
      }
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).controlSize(.mini).fixedSize().font(
      FSFont.ui(9.5))
  }
  private func rankName(_ rank: String) -> String {
    rank == "All ranks"
      ? "所有段位" : rank == "Unknown" ? "未知" : LadderReading(format: rank, rank: nil).localized
  }
  private func period(_ t: String) -> String {
    t == "All time" ? "全部时间" : t == "Past 7 days" ? "近7天" : "近30天"
  }

  private func row(_ id: String) -> some View {
    let source = model.independentOpening
    let rate = source != nil ? source?.opening(id) : fsActive ? firestone.rates[id] : model.rates[id]
    let card = model.catalog[id]
    let cardName = official.name(id) ?? card?.name ?? id
    let cardCost = card?.cost ?? official.cost(id) ?? 0
    let inHand = !lobby && model.state.match.opening.values.contains(id)
    return HStack(spacing: 0) {
      Text(rate.map { String(format: "%.1f%%", $0.kept) } ?? "–")
        .foregroundStyle(rate.map { mulliganKeptRateColor($0.kept) } ?? TrackerColors.loss).frame(
          width: 59)
      FirestoneDeckCardRow(
        artID: id, cost: cardCost, name: cardName, count: 1,
        isLegendary: card?.rarity?.uppercased() == "LEGENDARY", rarity: card?.rarity, height: 25, tintName: SettingsCenterBackend.shared.flag("overlayShowRarityColors",false),
        compactArena: true
      )
      .frame(width: 169.44).scaleEffect(0.72).frame(width: 122, height: 18)
      Text(rate?.impact.map { String(format: "%.2f", $0) } ?? "–")
        .foregroundStyle(rate?.impact.map(mulliganImpactColor) ?? TrackerColors.gold).frame(
          width: 59)
    }.font(FSFont.ui(10, weight: .semibold)).monospacedDigit()
      .background(inHand ? TrackerColors.blue.opacity(0.24) : .clear)
      .overlay {
        GeometryReader { geo in
          Color.clear.contentShape(Rectangle()).onHover { inside in
            model.showDetail(slot:lobby ? 0 : 8,mid:geo.frame(in:.global).midY,ref:inside ? card : nil)
          }
        }
      }
      .help(source?.detail(id) ?? "\(cardName) ×\(deck?.cards[id] ?? 1) · \(rate?.games ?? 0) 次起手")
  }
  private func totals(_ title: String, games: Int?, rate: String?) -> some View {
    VStack(spacing: 5) {
      Text(title).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(TrackerColors.gold)
      HStack(spacing: 26) {
        VStack(spacing: 2) {
          Text("总对局数")
          Text(games.map(String.init) ?? "–")
        }
        VStack(spacing: 2) {
          Text("胜率")
          Text(rate ?? "–")
        }
      }
    }
  }
}

struct OpeningTimer: View {
  @Environment(\.trackerTheme) private var theme
  @ObservedObject var model: LiveOverlay
  private func clock(_ seconds:Int) -> String {
    String(format:"%02d:%02d",seconds/60,seconds%60)
  }

  var body: some View {
    let match = model.state.match
    let me = match.me ?? 1
    let battle = match.phase == .battle
    if theme == .arena {
      TimelineView(.periodic(from:.now,by:1)) { ctx in
        let elapsed = max(0,Int(ctx.date.timeIntervalSince(match.started)))
        let total = match.elapsed.values.reduce(0,+) + elapsed
        VStack(alignment:.leading,spacing:4) {
          HStack {
            Text(battle ? "第\(max(1,(match.turn+1)/2))回合" : "起手换牌").font(FSFont.ui(15,weight:.bold))
            Text(clock(total))
          }.frame(height:23)
          HStack(spacing:4) {
            Spacer()
            Text("回合").frame(width:37)
            Text("总计").frame(width:37)
          }.font(FSFont.ui(11)).foregroundStyle(theme.text.opacity(0.8))
          ForEach([me,3-me],id:\.self) { seat in
            let active = battle && match.activePlayer == seat
            let fallback = seat == me ? "我方" : "对手"
            HStack(spacing:4) {
              Text(SettingsCenterBackend.shared.flag("global-streamer::useStreamerMode",false) ? fallback : match.displayNames[seat] ?? fallback)
                .frame(maxWidth:.infinity,alignment:.leading)
              Text(active ? clock(elapsed) : "–").foregroundStyle(active ? DraftStyle.gold : theme.text).frame(width:37)
              Text(battle ? clock((match.elapsed[seat] ?? 0)+(active ? elapsed : 0)) : "–").frame(width:37)
            }.frame(height:19)
          }
        }.font(FSFont.ui(12,weight:.semibold)).monospacedDigit().lineLimit(1)
          .padding(8).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
          .background(theme.panel,in:RoundedRectangle(cornerRadius:7))
      }
    } else {
    VStack(spacing: 5) {
      TimelineView(.periodic(from: .now, by: 1)) { ctx in
        let seconds = max(0, Int(ctx.date.timeIntervalSince(match.started)))
        let title = battle ? "第\(max(1,(match.turn+1)/2))回合" : "起手换牌"
        let total = battle && SettingsCenterBackend.shared.flag("showTurnTimerMatchLength",false)
        let time = seconds + (total ? match.elapsed.values.reduce(0,+) : 0)
        Text(title + "    " + clock(time)).monospacedDigit()
      }
      HStack(alignment: .top) {
        ForEach([me, 3 - me], id: \.self) { seat in
          VStack(spacing: 5) {
            Text(SettingsCenterBackend.shared.flag("global-streamer::useStreamerMode",false) ? (seat == me ? "玩家" : "对手") : match.displayNames[seat] ?? (seat == me ? "玩家" : "对手"))
            if battle {
              TimelineView(.periodic(from:.now,by:1)) { ctx in
                let active = match.activePlayer == seat
                let elapsed = active ? max(0,Int(ctx.date.timeIntervalSince(match.started))) : 0
                VStack(spacing:4) {
                  Text(active ? clock(elapsed) : "–").foregroundStyle(active ? .white : theme.text)
                  Text(clock((match.elapsed[seat] ?? 0)+elapsed)).font(FSFont.ui(13))
                }.monospacedDigit()
              }
            } else { Text("–").padding(.top,12) }
          }.frame(maxWidth: .infinity)
        }
      }
    }.font(FSFont.ui(15)).lineLimit(1).padding(6)
      .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
      .background(theme.panel.opacity(0.94), in: RoundedRectangle(cornerRadius: 7))
  }
  }
}
