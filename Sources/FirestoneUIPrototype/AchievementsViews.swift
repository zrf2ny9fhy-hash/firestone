import AppKit
import SwiftUI

struct AchievementsCategoriesView: View {
    @EnvironmentObject private var backend: AchievementsBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Text("Categories").font(FSFont.ui(25, weight: .medium)).foregroundStyle(FS.accent)
                Text(">").font(FSFont.ui(23, weight: .medium)).foregroundStyle(FS.accent.opacity(0.75))
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 5), spacing: 14) {
                        ForEach(backend.categories) { category in
                            categoryCard(category)
                        }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 4)
        .task { await backend.loadIfNeeded() }
    }

    private func categoryCard(_ category: AchievementCategory) -> some View {
        Button {
            backend.openCategory(category)
            if let list = store.tabs.first(where: { $0.id == "list" }) { store.selectTab(list) }
        } label: {
            VStack(spacing: 10) {
                Text(category.title).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent).lineLimit(1).minimumScaleFactor(0.75)
                Group {
                    if let art = AchievementArtStore.image(category.id) {
                        Image(nsImage: art).resizable().interpolation(.high).scaledToFit()
                            .frame(width: 122, height: 122)
                    } else {
                        ZStack {
                            Circle().fill(FS.surfaceRaised.opacity(0.55)).frame(width: 100, height: 100)
                            if category.id == "battlegrounds" { BGCrown(duos:false,width:65) }
                            else { Image(systemName: category.symbol).font(.system(size: 38)).foregroundStyle(FS.accent) }
                        }.frame(width: 122, height: 122)
                    }
                }
                Text(verbatim: "\(category.completed)/\(category.total)").font(FSFont.ui(15)).monospacedDigit().foregroundStyle(FS.textBright)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(FS.line.opacity(0.6))
                        Rectangle().fill(FS.accent).frame(width: geo.size.width * category.progress)
                    }
                }.frame(height: 5).padding(.horizontal, 25)
            }
            .padding(.top, 16).padding(.bottom, 15).padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 258)
            .background(FS.surface.opacity(0.42), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.7), lineWidth: 1))
        }.buttonStyle(.plain)
    }
}

private enum AchievementArtStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL?) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" && url.deletingLastPathComponent().lastPathComponent == "AchievementCategories" {
                result[url.deletingPathExtension().lastPathComponent] = url
            }
        }
        collect(from: Bundle.main.resourceURL)
        FSResources.roots.forEach { collect(from: $0) }
        return result
    }()

    static func image(_ name: String) -> NSImage? {
        guard let url = index[name] else { return nil }
        return NSImage(contentsOf: url)
    }
}

struct AchievementsListView: View {
    @EnvironmentObject private var backend: AchievementsBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { backToCategories() } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.left"); Text(backend.listPath) }
                    .font(FSFont.ui(22, weight: .medium)).foregroundStyle(FS.accent)
            }.buttonStyle(.plain)
            if backend.subcategoryOptions.count > 1 {
                HStack(spacing: 8) {
                    ForEach(backend.subcategoryOptions) { sub in
                        Button { backend.selectSubcategory(sub.id) } label: {
                            Text(sub.title).font(FSFont.ui(14, weight: .medium))
                                .foregroundStyle(backend.selectedSubcategoryTitle == sub.title ? FS.background : FS.accent)
                                .padding(.horizontal, 12).frame(height: 28)
                                .background(backend.selectedSubcategoryTitle == sub.title ? FS.accent : FS.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.9), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                }
            }
            HStack {
                FSFilterMenu(selection: $backend.filter, options: backend.filterOptions, width: 190)
                Spacer()
                HStack(spacing: 6) {
                    Text("\(backend.listCompleted)/\(backend.listTotal)").font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.textBright)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(FS.line.opacity(0.7))
                            Rectangle().fill(FS.accent).frame(width: geo.size.width * Double(backend.listCompleted) / Double(backend.listTotal))
                        }
                    }.frame(width: 100, height: 5)
                }.frame(width: 175)
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(spacing: 10) {
                        ForEach(backend.filteredAchievements) { row in achievementRow(row) }
                        if backend.filteredAchievements.isEmpty { Text("No achievements match this filter.").foregroundStyle(FS.textDim).padding(.top, 60) }
                    }.padding(.vertical, 4).padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func achievementRow(_ row: AchievementItemRow) -> some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(FS.surfaceRaised.opacity(0.55)).frame(width: 72, height: 86)
                Image(systemName: "sparkle").font(.system(size: 30)).foregroundStyle(FS.accent)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(row.title).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.accent)
                Text(row.detail).font(FSFont.ui(14)).foregroundStyle(FS.text)
                HStack(spacing: 7) {
                    ForEach(0..<row.totalTiers, id: \.self) { tier in
                        Image(systemName: "crown.fill").font(.system(size: 17)).foregroundStyle(tier < row.filledTiers ? FS.accent : FS.textDim.opacity(0.35))
                    }
                }
            }
            Spacer()
            Button { backend.togglePin(row.id) } label: {
                Image(systemName: backend.pinnedIDs.contains(row.id) ? "pin.fill" : "pin")
                    .font(.system(size: 14)).foregroundStyle(backend.pinnedIDs.contains(row.id) ? FS.accent : FS.textDim)
            }.buttonStyle(.plain).help("Pin achievement")
        }
        .padding(.horizontal, 16).frame(minHeight: 108)
        .background(FS.surface.opacity(0.38))
        .overlay(alignment: .leading) { Rectangle().fill(FS.line.opacity(0.9)).frame(width: 2) }
    }

    private func backToCategories() {
        if let categoriesTab = store.tabs.first(where: { $0.id == "categories" }) { store.selectTab(categoriesTab) }
    }
}
