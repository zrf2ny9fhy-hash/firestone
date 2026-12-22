import SwiftUI
import AppKit

private enum SC {
  static let bg = Color(hex: 0x221712)
  static let panel = Color(hex: 0x2d2118)
  static let panel2 = Color(hex: 0x36281c)
  static let side = Color(hex: 0x20150f)
  static let gold = Color(hex: 0xdaa64a)
  static let text = Color(hex: 0xe6d2b8)
  static let dim = Color(hex: 0xa78d75)
  static let line = Color(hex: 0x553b29)
}

struct SettingsCenterView: View {
  @EnvironmentObject private var store: PrototypeStore
  @EnvironmentObject private var referenceLibrary: ReferenceLibraryBackend
  @EnvironmentObject private var metaDecks: ConstructedMetaBackend
  @AppStorage("constructedMetaAPIURL") private var metaAPIURL = ""
  @StateObject private var poolUpdater = ReferenceLibraryAutoUpdater.shared
  @ObservedObject private var backend = SettingsCenterBackend.shared
  @AppStorage("settingsCatalogURL") private var catalogURL = ""

  private var page: SettingsPageDef? {
    backend.page(backend.selectedPage) ?? backend.pages.first
  }

  var body: some View {
    ZStack {
      LinearGradient(colors: [Color(hex: 0x1d130e), Color(hex: 0x2a1d14), Color(hex: 0x1e130e)],
                     startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
      VStack(spacing: 0) {
        titleBar
        HStack(spacing: 0) {
          sidebar.frame(width: 286)
          Rectangle().fill(SC.line.opacity(0.8)).frame(width: 1)
          content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
    }
    .foregroundStyle(SC.text)
    .font(FSFont.ui(13))
  }

  private var titleBar: some View {
    ZStack {
      Text("设置").font(FSFont.ui(16, weight: .semibold)).foregroundStyle(SC.text)
      HStack {
        Spacer()
        Button { store.back() } label: {
          Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
            .foregroundStyle(SC.text).frame(width: 34, height: 30)
        }.buttonStyle(.plain)
      }.padding(.trailing, 6)
    }
    .frame(height: 30)
    .background(SC.bg.opacity(0.85))
    .overlay(alignment: .bottom) { Rectangle().fill(SC.line).frame(height: 1) }
  }

  // MARK: sidebar

  private func matches(_ page: SettingsPageDef, _ q: String) -> Bool {
    if q.isEmpty { return true }
    if page.title.localizedCaseInsensitiveContains(q) { return true }
    for s in page.sections {
      if (s.title ?? "").localizedCaseInsensitiveContains(q) || (s.description ?? "").localizedCaseInsensitiveContains(q) { return true }
      if s.items.contains(where: { $0.label.localizedCaseInsensitiveContains(q) || ($0.help ?? "").localizedCaseInsensitiveContains(q) }) { return true }
    }
    return false
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 6) {
        HStack(spacing: 5) {
          Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(SC.dim)
          TextField("搜索…", text: $backend.search).textFieldStyle(.plain).font(FSFont.ui(13))
        }.padding(.horizontal, 8).frame(height: 30)
          .background(SC.bg.opacity(0.7)).overlay(Rectangle().stroke(SC.line, lineWidth: 1))
        Button { store.flash("新功能：设置与构筑界面已同步 Firestone 19.5.15 目录") } label: {
          Text("新功能").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(SC.gold)
            .padding(.horizontal, 10).frame(height: 30)
            .background(SC.bg.opacity(0.7)).overlay(Rectangle().stroke(SC.gold.opacity(0.55), lineWidth: 1))
        }.buttonStyle(.plain)
      }.padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 4)

      ScrollView(showsIndicators: false) {
        VStack(alignment: .leading, spacing: 1) {
          ForEach(backend.groups) { group in
            let pages = group.pageIds.compactMap { backend.page($0) }.filter { matches($0, backend.search) }
            if !pages.isEmpty {
              Text(group.label).font(FSFont.ui(15, weight: .bold)).foregroundStyle(SC.text)
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 3)
              ForEach(pages) { p in
                Button { backend.selectedPage = p.id } label: {
                  Text(p.title).font(FSFont.ui(13, weight: backend.selectedPage == p.id ? .semibold : .regular))
                    .foregroundStyle(SC.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).frame(height: 26)
                    .background(backend.selectedPage == p.id ? SC.panel2 : Color.clear)
                }.buttonStyle(.plain)
              }
            }
          }
        }.padding(.bottom, 16)
      }
      VStack(alignment: .leading, spacing: 6) {
        Button { store.flash("高级设置已展开 / 隐藏") } label: {
          Text("隐藏高级设置").font(FSFont.ui(12)).foregroundStyle(SC.dim)
        }.buttonStyle(.plain).padding(.leading, 14)
        Text("v." + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.3.73"))
          .font(FSFont.ui(11)).foregroundStyle(SC.dim).padding(.leading, 14).padding(.bottom, 8)
      }
    }
    .background(SC.side.opacity(0.84))
  }

  // MARK: content

  private var content: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10) {
        if let page {
          Text(page.title).font(FSFont.ui(23, weight: .semibold)).foregroundStyle(SC.gold)
            .frame(maxWidth: .infinity, alignment: .center).padding(.top, 4).padding(.bottom, 2)
          ForEach(page.sections) { section in sectionView(section) }
          if page.id == "data" { dataFooterView }
        } else {
          Text("没有可显示的设置").foregroundStyle(SC.dim).padding(40)
        }
        Spacer(minLength: 30)
      }.padding(.horizontal, 26).padding(.top, 6)
    }
  }

  private func sectionView(_ section: SettingsSectionDef) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      if let title = section.title, !title.isEmpty {
        Text(title).font(FSFont.ui(16, weight: .bold)).foregroundStyle(SC.text).padding(.top, 6)
      }
      VStack(alignment: .leading, spacing: 6) {
        if let d = section.description, !d.isEmpty {
          Text(d).font(FSFont.ui(12)).foregroundStyle(SC.text.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(section.items) { item in itemView(item) }
      }
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(SC.panel.opacity(0.66))
    }
  }

  @ViewBuilder private func itemView(_ item: SettingsItemDef) -> some View {
    switch item.kind {
    case "toggle":
      HStack(alignment: .center, spacing: 6) {
        VStack(alignment: .leading, spacing: 1) {
          Text(item.label).font(FSFont.ui(13)).foregroundStyle(SC.text)
          if let h = item.help, !h.isEmpty { Text(h).font(FSFont.ui(10)).foregroundStyle(SC.dim).fixedSize(horizontal: false, vertical: true) }
        }
        Spacer(minLength: 8)
        sToggle(backend.boolBinding(item))
      }
    case "slider":
      HStack(spacing: 8) {
        Text(item.label).font(FSFont.ui(13))
        if item.help != nil { Image(systemName: "questionmark.circle").font(.system(size: 11)).foregroundStyle(SC.dim) }
        Slider(value: backend.numberBinding(item), in: (item.min ?? 0)...(item.max ?? 100)).frame(width: 260).tint(SC.gold)
        Text(formatNumber(backend.numberBinding(item).wrappedValue, item)).font(FSFont.ui(12)).foregroundStyle(SC.gold).monospacedDigit().frame(width: 58, alignment: .trailing)
      }
    case "picker":
      HStack(spacing: 8) {
        Text(item.label).font(FSFont.ui(13))
        Spacer(minLength: 8)
        Menu {
          ForEach(item.options ?? [], id: \.self) { o in
            Button { backend.choiceBinding(item).wrappedValue = o } label: { Text(o) }
          }
        } label: {
          HStack(spacing: 5) { Text(backend.choiceBinding(item).wrappedValue); Image(systemName: "arrowtriangle.down.fill").font(.system(size: 8)) }
            .font(FSFont.ui(12)).foregroundStyle(SC.gold)
            .padding(.horizontal, 10).frame(height: 27)
            .background(SC.panel2).overlay(Rectangle().stroke(SC.line, lineWidth: 1))
        }.menuStyle(.borderlessButton)
      }
    case "button":
      Button { act(item.id) } label: {
        Text(item.label).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(SC.text)
          .padding(.horizontal, 12).frame(height: 28)
          .background(SC.panel2).overlay(Rectangle().stroke(SC.line, lineWidth: 1))
      }.buttonStyle(.plain)
    default:
      Text(item.label).font(FSFont.ui(12)).foregroundStyle(SC.text.opacity(0.86))
        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 1)
    }
  }

  private func sToggle(_ b: Binding<Bool>) -> some View {
    Button { b.wrappedValue.toggle() } label: {
      ZStack {
        Circle().stroke(SC.gold.opacity(0.75), lineWidth: 1.5).frame(width: 20, height: 20)
        if b.wrappedValue { Circle().fill(SC.gold).frame(width: 10, height: 10) }
      }.frame(width: 32, height: 24)
    }.buttonStyle(.plain)
  }

  private func formatNumber(_ v: Double, _ item: SettingsItemDef) -> String {
    if item.unit == "%" { return "\(Int(v.rounded()))%" }
    if let u = item.unit, !u.isEmpty { return "\(Int(v.rounded()))\(u)" }
    return String(format: "%.0f", v)
  }

  private func act(_ id: String) {
    switch id {
    case "resetPrefs":
      backend.resetAll()
      store.flash("已重置设置偏好")
    case "openLocalCache":
      NSWorkspace.shared.open(ReferenceLibraryCache.directoryURL)
    case "clearAllCache":
      store.flash("缓存清理入口已触发（本地参考库保留）")
    case "restart", "exit":
      store.flash("在原型中无需重启应用")
    default:
      store.flash("已执行：\(id)")
    }
  }

  // MARK: data page footer (backend / data sources)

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
        Text("环境套牌数据 API（可选）").font(FSFont.ui(13, weight: .semibold))
        TextField("Constructed meta API URL (MetaDeckSnapshot JSON)", text: $metaAPIURL).textFieldStyle(.roundedBorder).font(FSFont.ui(11))
        HStack(spacing: 10) {
          Button("从 API 刷新环境套牌") { Task { await metaDecks.refreshFromAPI() } }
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
        Text(backend.statusMessage).font(FSFont.ui(11)).foregroundStyle(SC.dim)
        if let e = backend.lastError { Text(e).font(FSFont.ui(10)).foregroundStyle(FS.loss) }
        Text("本地目录：settings_catalog.json（3 秒热加载）· 设置值：settings_center.json").font(FSFont.ui(10)).foregroundStyle(SC.dim)
      }
      .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(SC.panel.opacity(0.66))
    }
  }
}
