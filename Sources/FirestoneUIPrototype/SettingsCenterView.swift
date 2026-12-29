import SwiftUI
import AppKit

enum SC {
  static let bg = Color(hex:0x261711)
  static let panel = Color(hex:0x37231D)
  static let panel2 = Color(hex:0x4C3328)
  static let side = Color(hex:0x1F100E)
  static let gold = Color(hex:0xFBC05C)
  static let text = Color(hex:0xE6DCCE)
  static let dim = Color(hex:0xB7A696)
  static let line = Color(hex:0x766856)
}

struct SettingsCenterView: View {
  @EnvironmentObject var referenceLibrary: ReferenceLibraryBackend
  @EnvironmentObject var replays: ReplaysBackend
  @EnvironmentObject private var metaDecks: ConstructedMetaBackend
  @AppStorage("constructedMetaAPIURL") private var metaAPIURL = ""
  @StateObject private var poolUpdater = ReferenceLibraryAutoUpdater.shared
  @ObservedObject var backend = SettingsCenterBackend.shared
  @ObservedObject var cloud = CloudHistory.shared
  @AppStorage("settingsCatalogURL") private var catalogURL = ""
  @FocusState private var focused:Bool
  @State private var stats = false
  @State private var hover = ""
  @State private var helpID = ""
  @State private var hoverPage = ""
  var close:() -> Void = { SettingsWindow.window?.close() }

  private func tr(_ s:String) -> String { backend.tr(s) }
  private func cancel() {
    if !backend.search.isEmpty || backend.onlyNew { backend.clearFilters() }
    else { close() }
  }
  var body: some View {
    let pages = backend.pages.compactMap { backend.filtered($0,query:backend.search) }
    let page = pages.first(where:{ $0.id == backend.selectedPage }) ?? pages.first
    let unread = backend.unread
    VStack(spacing:0) {
      ZStack {
        Text(tr("设置")).font(FSFont.ui(14,weight:.semibold))
        HStack {
          Spacer()
          Button(action:cancel) { Color.clear.frame(width:1,height:1) }.keyboardShortcut(.cancelAction).accessibilityHidden(true)
          Button(action:close) { Image(systemName:"xmark").frame(width:30,height:29) }
            .accessibilityLabel("关闭设置").keyboardShortcut("w",modifiers:.command)
        }
      }.frame(height:30).background(SC.side)
      Rectangle().fill(SC.line).frame(height:1)
      HStack(spacing:0) {
        sidebar(pages,page?.id,unread).frame(width:210).background(SC.side)
        Rectangle().fill(SC.line).frame(width:1)
        VStack(spacing:0) {
          if !backend.notice.isEmpty {
            HStack {
              Text(backend.notice).foregroundStyle(SC.gold).lineLimit(3)
              Spacer()
              Button { backend.notice = "" } label:{ Image(systemName:"xmark.circle") }
            }.padding(8).background(SC.panel2)
          }
          if backend.advanced && backend.selectedPage == "independent-statistics" {
            StatisticsSettings()
          } else if page?.id == "general-third-parties" && !backend.onlyNew {
            ThirdPartySettings()
          } else if let page {
            Text(tr(page.title)).font(FSFont.ui(18,weight:.semibold)).foregroundStyle(SC.gold).padding(.vertical,7)
            ScrollView {
              LazyVStack(alignment:.leading,spacing:16) {
                ForEach(page.sections) { section in sectionView(section,unread) }
                if !backend.onlyNew {
                  if page.id == "global-reconnect" { BGReconnectSettings() }
                  if page.id == "general-data" { cloudPanel; dataFooterView }
                  if page.id == "manual-account" { cloudPanel }
                  if page.id == "manual-addons" { Button("打开目录") { act("refreshMods") } }
                }
              }.padding(.horizontal,14).padding(.top,6).padding(.bottom,24)
            }.id(page.id+backend.search+String(backend.onlyNew))
          } else {
            Spacer()
            Text("没有匹配的设置").foregroundStyle(SC.dim)
            Button("显示全部设置") { backend.advanced = true; backend.clearFilters() }.padding().foregroundStyle(SC.gold)
            Spacer()
          }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
      }
    }.font(FSFont.ui(13)).buttonStyle(.plain).foregroundStyle(SC.text).background(RadialGradient(colors:[SC.panel2,SC.bg],center:.center,startRadius:0,endRadius:530))
      .onChange(of:backend.search) { _ in selectFirst() }
      .onChange(of:backend.onlyNew) { v in if v { selectFirst() } }
      .onChange(of:backend.selectedPage) { _ in backend.notice = "" }
      .onChange(of:backend.choices) { _ in replays.objectWillChange.send() }
      .onChange(of:backend.bools) { _ in replays.objectWillChange.send() }
  }
  private func selectFirst() {
    if backend.advanced && !backend.onlyNew && !backend.search.isEmpty && "数据与统计 社区 贡献 来源 留牌 选将 个人报告".localizedCaseInsensitiveContains(backend.search) {
      backend.selectedPage = "independent-statistics"
      return
    }
    for id in backend.groups.flatMap(\.pageIds) {
      if let p = backend.page(id), backend.filtered(p,query:backend.search) != nil {
        backend.selectedPage = id
        return
      }
    }
  }
  private func sidebar(_ pages:[SettingsPageDef],_ current:String?,_ unread:Set<String>) -> some View {
    VStack(alignment:.leading,spacing:5) {
      HStack(spacing:4) {
        HStack(spacing:5) {
          Button { focused = true } label:{ Image(systemName:"magnifyingglass") }.keyboardShortcut("f",modifiers:.command)
          TextField(tr("搜索…"),text:$backend.search).textFieldStyle(.plain).focused($focused)
          if !backend.search.isEmpty { Button { backend.search = "" } label:{ Image(systemName:"xmark.circle.fill") } }
        }.padding(.horizontal,7).frame(height:29).overlay(Rectangle().stroke(focused ? SC.gold : SC.line))
        Button(tr("新功能")) { backend.onlyNew.toggle() }
          .padding(.horizontal,7).frame(height:29).background(backend.onlyNew ? SC.gold.opacity(0.22) : .clear)
          .border(SC.gold).foregroundStyle(SC.gold).disabled(unread.isEmpty).opacity(unread.isEmpty ? 0.45 : 1)
      }.padding(.horizontal,6).padding(.top,2)
      if !unread.isEmpty {
        Button { backend.readIDs.formUnion(unread); backend.onlyNew = false } label:{
          Text(tr("全部标记为已读")).frame(maxWidth:.infinity).frame(height:25).border(SC.gold)
        }.foregroundStyle(SC.gold).padding(.horizontal,6)
      }
      ScrollViewReader { reader in
        ScrollView {
          VStack(alignment:.leading,spacing:0) {
            if backend.advanced && !backend.onlyNew && (backend.search.isEmpty || "数据与统计 社区 贡献 来源 留牌 选将 个人报告".localizedCaseInsensitiveContains(backend.search)) {
              Button { backend.selectedPage = "independent-statistics" } label: {
                Label("数据与统计",systemImage:"chart.bar.xaxis").foregroundStyle(SC.gold)
                  .padding(.horizontal,14).frame(maxWidth:.infinity,alignment:.leading).frame(height:32)
                  .background(backend.selectedPage == "independent-statistics" ? SC.panel2 : .clear)
              }
            }
            ForEach(backend.groups) { group in
              let items = group.pageIds.compactMap { id in pages.first { $0.id == id } }
              if !items.isEmpty {
                HStack(spacing:6) {
                  Text(tr(group.label)).font(FSFont.ui(14,weight:.bold))
                  if items.contains(where:{ hasNew($0,unread) }) { dot }
                }.padding(.leading,16).padding(.top,15).padding(.bottom,6)
                ForEach(items) { p in
                  Button {
                    focused = false
                    backend.selectedPage = p.id
                  } label:{
                    HStack(spacing:6) {
                      Text(tr(p.title)).lineLimit(1).minimumScaleFactor(0.75)
                      if hasNew(p,unread) { dot }
                      Spacer(minLength:0)
                    }.padding(.horizontal,9).frame(height:29).contentShape(Rectangle())
                      .background(current == p.id && backend.selectedPage != "independent-statistics" ? SC.panel2 : hoverPage == p.id ? SC.panel : .clear)
                  }.padding(.leading,31).padding(.trailing,14).id(p.id)
                    .onHover { hoverPage = $0 ? p.id : "" }
                }
              }
            }
          }.padding(.bottom,14)
        }.onChange(of:current) { id in if let id { reader.scrollTo(id) } }
      }
      Button { backend.advanced.toggle() } label:{
        Text(tr(backend.advanced ? "隐藏高级设置" : "显示高级设置")).frame(width:148,height:23).border(SC.line)
      }.frame(maxWidth:.infinity).foregroundStyle(SC.dim)
      Text("v."+(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"))
        .font(FSFont.ui(10)).foregroundStyle(SC.dim).padding(.leading,9).padding(.bottom,6)
    }
  }
  private var dot:some View { Circle().fill(SC.gold).frame(width:6,height:6) }
  private func hasNew(_ p:SettingsPageDef,_ ids:Set<String>) -> Bool {
    p.sections.contains { $0.items.contains { ids.contains($0.id) } }
  }
  private func sectionView(_ section:SettingsSectionDef,_ unread:Set<String>) -> some View {
    VStack(alignment:.leading,spacing:6) {
      if let title = section.title,!title.isEmpty,!section.items.contains(where:{ $0.id == "editShortcuts" }) { Text(tr(title)).font(FSFont.ui(14,weight:.bold)) }
      VStack(alignment:.leading,spacing:0) {
        if section.items.contains(where:{ $0.id == "editShortcuts" }) { Text(tr("快捷键")).font(FSFont.ui(16,weight:.bold)).padding(.leading,14).padding(.top,10) }
        if let d = section.description,!d.isEmpty {
          Text(tr(d)).lineSpacing(4).fixedSize(horizontal:false,vertical:true).padding(14)
        }
        if section.id == "general-localization" {
          HStack(spacing:3) {
            Text("参与 Firestone 翻译，请查看")
            Link("此处",destination:URL(string:"https://github.com/Zero-to-Heroes/firestone-translations/blob/main/README.md")!).foregroundStyle(SC.gold).underline()
            Text("的教程。")
          }.padding(.horizontal,12)
          Text("设置语言即时生效，缺失的译文保留原文。").foregroundStyle(SC.dim).padding(12)
        }
        if section.id == "general-data-games" { Text("已加载 \(replays.records.count) 条记录，当前筛选 \(replays.filteredRecords.count) 条。").padding(12) }
        ForEach(section.items) { item in itemView(item,unread.contains(item.id)) }
      }.padding(.vertical,6).frame(maxWidth:.infinity,alignment:.leading).background(SC.panel.opacity(0.8))
    }
  }
  private func inactive(_ id:String) -> Bool {
    if id == "decktracker-your-deck::overlayShowCurrentEffectsUseEnchantmentName" { return !backend.flag("overlayShowCurrentEffects",false) }
    if id == "decktracker-opponent-deck::overlayShowCurrentEffectsUseEnchantmentName" { return !backend.flag("opponentOverlayShowCurrentEffects",false) }
    if id == "overlayCardsGoToBottom" { return backend.flag("overlayGroupByZone") }
    if id == "opponentOverlayCardsGoToBottom" { return backend.flag("opponentOverlayGroupByZone") }
    if id == "overlayShowGiftedCardsSeparateZone" {
      return !backend.flag("overlayGroupByZone") && !backend.flag("opponentOverlayGroupByZone")
    }
    if id == "arenaShowCurrentSessionWidgetInGame" { return !backend.flag("arenaShowCurrentSessionWidget") }
    if ["arenaSessionWidgetShowGroupInGame","arenaSessionWidgetShowMatchesInGame"].contains(id) {
      return !backend.flag("arenaShowCurrentSessionWidget") || !backend.flag("arenaShowCurrentSessionWidgetInGame",false)
    }
    let requirements = ["bgsMinionListShowGoldenCard":"bgsEnableMinionListMouseOver",
      "decktrackerShowWeaponPlayOrderOnBoard":"decktrackerShowMinionPlayOrderOnBoard",
      "bgsMinionsListCompositionsFadeHigherTierCards":"bgsMinionsListShowCompositions",
      "sessionWidgetNumberOfMatchesToShow":"sessionWidgetShowMatches","bgsActionCountScale":"bgsActionCountEnabled",
      "bgsOpponentBoardScale":"bgsEnableOpponentBoardMouseOver","bgsSimShowIntermediaryResults":"bgsEnableSimulation",
      "bgsSimulatorNumberOfSims":"bgsEnableSimulation","bgsSimulatorMaxDurationInMillis":"bgsEnableSimulation",
      "turnTimerWidgetScale":"showTurnTimer","turnTimerWidgetWidth":"showTurnTimer","turnTimerWidgetOpacity":"showTurnTimer",
      "groupedCountersScale":"useGroupedCounters","notificationsScale":"setAllNotifications","showXpRecapAtGameEnd":"setAllNotifications","notificationsPosition":"setAllNotifications","bgsMinionsListScale":"bgShowPool","bgsSimulatorScale":"bgShowOdds",
      "opponentOverlayScale":"opponentTracker","opponentOverlayOpacityInPercent":"opponentTracker","overlayShowRelatedCards":"overlayShowTooltipsOnHover"]
    return requirements[id].map { !backend.flag($0,$0 != "useGroupedCounters") } ?? false
  }
  @ViewBuilder private func itemView(_ i:SettingsItemDef,_ fresh:Bool) -> some View {
    let disabled = inactive(i.id)
    if i.id == "editShortcuts" {
      ShortcutRows(backend:backend).overlay(alignment:.topTrailing) {
        if fresh {
          Button("新") { backend.markRead(i.id) }.border(SC.gold).foregroundStyle(SC.gold)
            .help("标记为已读").padding(.trailing,14)
        }
      }
    }
    else if i.id == "btn09" {
      HStack {
        Button { act(i.id) } label: {
          Text(tr(i.label)).frame(width:144,height:23).border(SC.dim)
        }.help(tr(i.help ?? i.label))
        if fresh {
          Button("新") { backend.markRead(i.id) }.border(SC.gold).foregroundStyle(SC.gold).help("标记为已读")
        }
      }.padding(14)
    } else if i.kind == "note" { Text(tr(i.label)).padding(12) }
    else {
      HStack(spacing:6) {
        if i.id != "locale" {
          HStack(spacing:4) {
            Text(tr(i.label)).fixedSize(horizontal:false,vertical:true)
            if let h = i.help,!h.isEmpty {
              Button { helpID = i.id } label:{ Image(systemName:"questionmark.circle").foregroundStyle(SC.dim) }
                .help(tr(h)).popover(isPresented:Binding(get:{ helpID == i.id },set:{ if !$0 { helpID = "" } })) {
                  Text(tr(h)).font(FSFont.ui(13 * backend.factor("helpTooltipScale"))).fixedSize(horizontal:false,vertical:true).padding().frame(width:285)
                }
            }
            if !SettingsCenterBackend.supported(i) {
              Text("仅保存").font(FSFont.ui(10)).foregroundStyle(SC.dim).fixedSize().help("此选项可随设置导入导出，当前 Mac 版尚未接入对应功能。")
            }
            Spacer(minLength:0)
          }.frame(maxWidth:.infinity,alignment:.leading)
        }
        control(i).frame(width:i.id == "locale" ? 160 : 218,alignment:.leading).disabled(disabled)
        if i.id == "locale" {
          if backend.translating { ProgressView().controlSize(.small) }
          else if backend.translationFailed { Button("重试"){backend.translate()} }
          Spacer()
        }
        HStack(spacing:5) {
          if ["toggle","picker","slider"].contains(i.kind) {
            Button { backend.resetItem(i) } label:{ Image(systemName:"arrow.counterclockwise").font(.system(size:11)) }
              .help("恢复默认值").opacity(hover == i.id ? 1 : 0).allowsHitTesting(hover == i.id)
          }
          if fresh {
            Button { backend.markRead(i.id) } label:{ Text("新").font(FSFont.ui(10)).padding(2).border(SC.gold) }
              .help("标记为已读").foregroundStyle(SC.gold)
          }
        }.frame(width:fresh ? 40 : 18,alignment:.trailing)
      }.padding(.horizontal,12).padding(.vertical,4).frame(minHeight:46)
        .background(hover == i.id ? SC.panel2 : .clear).opacity(disabled ? 0.42 : 1)
        .onHover { hover = $0 ? i.id : "" }
    }
  }
  @ViewBuilder private func control(_ i:SettingsItemDef) -> some View {
    switch i.kind {
    case "toggle":
      Toggle(isOn:backend.boolBinding(i)) { EmptyView() }.toggleStyle(FirestoneSwitch())
        .accessibilityLabel(tr(i.label)).padding(.leading,12)
    case "slider":
      SettingsRange(item:i,value:backend.numberBinding(i))
    case "picker":
      SettingsChoice(backend:backend,item:i,value:backend.choiceBinding(i))
    case "button":
      if ["btn20","btn40"].contains(i.id) {
        Menu("批量设置") {
          ForEach(["全部开启","全部关闭","恢复默认"],id:\.self) { action in
            Button(action) {
              let mine = i.id == "btn20"
              let items = backend.page(mine ? "decktracker-your-deck" : "decktracker-opponent-deck")?.sections.flatMap(\.items) ?? []
              for item in items where item.kind == "toggle" && (item.id.components(separatedBy:"::").last ?? item.id).hasPrefix(mine ? "player" : "opponent") && item.id.contains("Counter") {
                backend.bools[item.id] = action == "恢复默认" ? item.defaultBool ?? false : action == "全部开启"
              }
              backend.save()
              backend.notice = "已更新"+i.label
            }
          }
        }.frame(width:128)
      } else {
        Button { act(i.id) } label:{
          Text(actionLabel(i.id)).frame(minWidth:78,minHeight:23).padding(.horizontal,5).border(SC.dim)
        }.accessibilityLabel(tr(i.label))
      }
    default: Text("不支持的控件")
    }
  }
  private func actionLabel(_ id:String) -> String {
    ["btn00":"重置","btn01":"重启","btn09":"恢复","btn11":"打开","btn12":"清理","btn21":"刷新","btn22":"重载","btn30":"导出","btn31":"导入","login":"管理","editShortcuts":"修改","refreshMods":"刷新","sendFeedback":"打开 GitHub"][id] ?? "查看"
  }
  private var cloudPanel:some View {
    VStack(alignment:.leading,spacing:12) {
      Text("Cloudflare · 私有战绩").font(.headline)
      Text(cloud.connected ? cloud.text : "未配置连接").foregroundStyle(SC.dim)
      Toggle("自动上传本机战绩",isOn:$cloud.autoSync).toggleStyle(FirestoneSwitch()).disabled(!cloud.canUpload)
      HStack(spacing:15) {
        Button("查看云端战绩") { cloud.show(referenceLibrary) }
        Button("立即同步") { Task { await cloud.update(upload:true) } }.disabled(!cloud.canUpload || cloud.busy)
        Button("战棋统计来源") { stats = true }.popover(isPresented:$stats) { BGStatsSettings(store:BGStore.shared) }
        if cloud.busy { ProgressView().controlSize(.small) }
      }.foregroundStyle(SC.gold)
    }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(SC.panel)
  }
  private var dataFooterView: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("数据源与自动更新").font(FSFont.ui(16, weight: .bold))
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("卡牌信息 · 中文官方").font(FSFont.ui(13, weight: .semibold))
          Spacer()
          Text(referenceLibrary.data?.meta.source ?? "未加载").font(FSFont.ui(11)).foregroundStyle(SC.dim).lineLimit(1)
        }
        let c = referenceLibrary.data?.meta.counts ?? [:]
        Text("cards \(c["cards"] ?? 0) · standard \(c["standard"] ?? 0) · arena \(c["arena"] ?? 0) · heroes \(c["heroes"] ?? 0) · minions \(c["minions"] ?? 0)")
          .font(FSFont.ui(11)).foregroundStyle(SC.dim)
        HStack(spacing: 10) {
          Button(poolUpdater.isUpdating ? "检查中…" : "立即检查官方卡牌池更新") { Task { await poolUpdater.checkNow(library: referenceLibrary) } }
            .buttonStyle(.plain).padding(.horizontal, 10).frame(height: 26).background(SC.panel2).overlay(Rectangle().stroke(SC.line, lineWidth: 1))
          Text(poolUpdater.statusMessage).font(FSFont.ui(11)).foregroundStyle(SC.dim).lineLimit(2)
          Spacer(minLength: 0)
        }
        if let e = poolUpdater.lastError { Text(e).font(FSFont.ui(10)).foregroundStyle(FS.loss) }

        Divider().overlay(SC.line).padding(.vertical, 3)
        Text("环境套牌数据 API（构筑选择「原有来源」后启用）").font(FSFont.ui(13, weight: .semibold))
        TextField("Constructed meta API URL (MetaDeckSnapshot JSON)", text: $metaAPIURL).textFieldStyle(.roundedBorder).font(FSFont.ui(11))
        HStack(spacing: 10) {
          Button("从 API 刷新环境套牌") { Task { await metaDecks.refreshFromAPI() } }.disabled(!metaDecks.custom)
            .buttonStyle(.plain).padding(.horizontal, 10).frame(height: 26).background(SC.panel2).overlay(Rectangle().stroke(SC.line, lineWidth: 1))
          Text(metaDecks.loadError ?? metaDecks.sourceLabel).font(FSFont.ui(11)).foregroundStyle(SC.dim).lineLimit(2)
          Spacer(minLength: 0)
        }
        Divider().overlay(SC.line).padding(.vertical, 3)
        Text("设置目录（本地文件 / API）").font(FSFont.ui(13, weight: .semibold))
        TextField("Settings catalog API URL (optional)", text: $catalogURL).textFieldStyle(.roundedBorder).font(FSFont.ui(11))
        HStack(spacing: 10) {
          Button("从 API 更新设置目录") { Task { await backend.refreshCatalogFromAPI() } }
            .buttonStyle(.plain).padding(.horizontal, 10).frame(height: 26).background(SC.panel2).overlay(Rectangle().stroke(SC.line, lineWidth: 1))
          Text("当前：\(backend.catalogSource) · \(backend.catalogUpdated)").font(FSFont.ui(11)).foregroundStyle(SC.dim)
          Spacer(minLength: 0)
        }
        HStack(spacing:18) {
          Button("导入目录…") { act("importCatalog") }
          Button("恢复内置目录") { act("bundle") }
        }.foregroundStyle(SC.gold)
        Text(backend.statusMessage).font(FSFont.ui(11)).foregroundStyle(SC.dim)
        if let e = backend.lastError { Text(e).font(FSFont.ui(10)).foregroundStyle(FS.loss) }
        Text("本地目录：settings_catalog.json（3 秒热加载）· 设置值：settings_center.json").font(FSFont.ui(10)).foregroundStyle(SC.dim)
      }
      .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(SC.panel.opacity(0.66))
    }
  }
}
