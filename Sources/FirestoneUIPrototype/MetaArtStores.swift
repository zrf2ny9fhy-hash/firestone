import AppKit
import SwiftUI

enum ClassCrestStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL?) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" && url.deletingLastPathComponent().lastPathComponent == "ClassIcons" {
                result[url.deletingPathExtension().lastPathComponent.lowercased()] = url
            }
        }
        collect(from: Bundle.main.resourceURL)
        FSResources.roots.forEach { collect(from: $0) }
        return result
    }()

    static func image(_ heroClass: String) -> NSImage? {
        let key = heroClass.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
        guard let url = index[key] else { return nil }
        return NSImage(contentsOf: url)
    }
}

enum MetaCardArtStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL?) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where ["jpg", "jpeg", "png"].contains(url.pathExtension.lowercased()) && url.deletingLastPathComponent().lastPathComponent == "CardArt" {
                result[url.deletingPathExtension().lastPathComponent] = url
            }
        }
        collect(from: Bundle.main.resourceURL)
        FSResources.roots.forEach { collect(from: $0) }
        return result
    }()
    private static var cache: [String: NSImage] = [:]

    static func image(_ cardID: String) -> NSImage? {
        if let cached = cache[cardID] { return cached }
        guard let url = index[cardID], let image = NSImage(contentsOf: url) else { return nil }
        cache[cardID] = image
        return image
    }
}

struct CardArtView: View {
    let cardID: String
    var height: CGFloat = 62
    @State private var loaded: (id:String, image:NSImage)?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x34485e), FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let loaded, loaded.id == cardID {
                Image(nsImage:loaded.image).resizable().interpolation(.high).scaledToFill()
            }
        }
        .task(id:cardID) {
            guard !cardID.isEmpty, let image = await ConstructedCardArtCache.shared.load(cardID),
                  !Task.isCancelled else { return }
            loaded = (cardID, image)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
    }
}


func metaRarityRingColor(_ rarity: String?) -> Color {
    switch (rarity ?? "").lowercased() {
    case "legendary": return Color(hex: 0xf4c23f)
    case "epic": return Color(hex: 0xa56bdb)
    case "rare": return Color(hex: 0x4a96e8)
    case "free": return Color(hex: 0x55c979)
    default: return Color.white
    }
}

/// Meta deck-facing little card circle: the same BGRoundArt mask as Battlegrounds,
/// with the outer ring tinted by card rarity.
struct MetaCardCircle: View {
    let artID: String?
    let rarity: String?
    var size: CGFloat = 32
    var body: some View {
        BGRoundArt(size: size) { CardArtView(cardID: artID ?? "", height: size) }
            .overlay(Circle().stroke(metaRarityRingColor(rarity), lineWidth: 1))
    }
}

struct MetaCardDetailSheet: View {
    let card: RefCard
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 18) {
                    CardArtView(cardID: card.id, height: 230).frame(width: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(FS.accent.opacity(0.7), lineWidth: 2))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.name).font(FSFont.ui(24, weight: .semibold)).foregroundStyle(FS.accent)
                        Text(card.type + (card.rarity.map { " · \($0)" } ?? "")).font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                        if let attack = card.attack, let health = card.health {
                            Text(verbatim: "\(attack) / \(health)").font(FSFont.ui(22, weight: .bold)).foregroundStyle(FS.textBright)
                        }
                        Text(refPlainText(card.text)).font(FSFont.ui(14)).foregroundStyle(FS.text).padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                }
                Rectangle().fill(FS.line).frame(height: 1)
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 7) {
                    GridRow { detailLabel("Class"); Text((card.classes ?? []).map(refClassLabel).joined(separator: " / ")).foregroundStyle(FS.text) }
                    GridRow { detailLabel("Set"); Text(card.setName ?? card.set).foregroundStyle(FS.text) }
                    GridRow { detailLabel("Type"); Text(card.type).foregroundStyle(FS.text) }
                    GridRow { detailLabel("Rarity"); Text(card.rarity ?? "—").foregroundStyle(FS.text) }
                    if let school = card.spellSchool { GridRow { detailLabel("Spell school"); Text(school).foregroundStyle(FS.text) } }
                    if let races = card.races, !races.isEmpty { GridRow { detailLabel("Tribe"); Text(races.map(refTribeLabel).joined(separator: ", ")).foregroundStyle(FS.text) } }
                    if let mechanics = card.mechanics, !mechanics.isEmpty { GridRow { detailLabel("Mechanics"); Text(mechanics.joined(separator: ", ")).foregroundStyle(FS.text) } }
                    GridRow { detailLabel("Card ID"); Text(card.id).foregroundStyle(FS.text) }
                }.font(FSFont.ui(13))
                HStack(spacing: 6) {
                    if card.isStandard { miniBadge("STANDARD") }
                    if card.isWild { miniBadge("WILD") }
                    if card.isArena { miniBadge("ARENA") }
                    Spacer()
                    Button("Close") { dismiss() }.buttonStyle(.bordered).controlSize(.small)
                }
            }.padding(22)
        }.frame(width: 520, height: 540).background(FS.background)
    }

    private func detailLabel(_ text: String) -> some View {
        Text(text).font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.accent).frame(width: 95, alignment: .leading)
    }
    private func miniBadge(_ text: String) -> some View {
        Text(text).font(FSFont.ui(9, weight: .bold)).foregroundStyle(FS.background).padding(.horizontal, 5).padding(.vertical, 2).background(FS.accent, in: Capsule())
    }
}

@MainActor
final class HearthstoneCardImageCache {
    static let shared = HearthstoneCardImageCache()
    private let images = NSCache<NSString, NSImage>()
    private var loading = [String: Task<NSImage?, Never>]()

    func cached(cardID: String, size: String) -> NSImage? {
        if let url = OfficialArt.url(cardID, face:true) { return OfficialArt.cached(url) }
        return images.object(forKey: "\(size)|\(cardID)" as NSString)
    }

    func load(cardID: String, size: String) async -> NSImage? {
        if let url = OfficialArt.url(cardID, face:true), let image = await OfficialArt.image(url) { return image }
        let key = "\(size)|\(cardID)"
        if let hit = images.object(forKey: key as NSString) { return hit }
        if let running = loading[key] { return await running.value }
        guard let url = URL(string: "https://art.hearthstonejson.com/v1/render/latest/zhCN/\(size)/\(cardID).png") else { return nil }
        let task = Task { () -> NSImage? in
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let image = NSImage(data: data) else { return nil }
            return image
        }
        loading[key] = task
        let image = await task.value
        loading[key] = nil
        if let image { images.setObject(image, forKey: key as NSString) }
        return image
    }
}

/// Shared, cached card art used by the card detail and related-card panels.
/// Replaces AsyncImage so switching hover / pin does not refetch and briefly show an empty purple panel.
struct HearthstoneCardRender: View {
    @ObservedObject private var prefs = SettingsCenterBackend.shared
    let cardID: String
    var size = "256x"
    private var renderSize:String { prefs.flag("collectionUseHighResImages",false) ? "512x" : size }
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else if failed {
                ZStack { FS.surface; Image(systemName: "photo").font(.system(size: 30)).foregroundStyle(FS.accent.opacity(0.65)) }
            } else {
                ZStack { FS.surface; ProgressView().controlSize(.small) }
            }
        }
        .aspectRatio(512.0 / 776.0, contentMode: .fit)
        .task(id: "\(renderSize)|\(cardID)") {
            let size = renderSize
            if let hit = HearthstoneCardImageCache.shared.cached(cardID: cardID, size: size) {
                image = hit; failed = false; return
            }
            image = nil
            failed = false
            var loaded = await HearthstoneCardImageCache.shared.load(cardID: cardID, size: size)
            if loaded == nil && size == "512x" && !Task.isCancelled {
                loaded = await HearthstoneCardImageCache.shared.load(cardID: cardID, size: "256x")
            }
            if Task.isCancelled { return }
            image = loaded
            failed = loaded == nil
        }
    }
}

@MainActor
final class DeckbuilderTileImageCache {
    static let shared = DeckbuilderTileImageCache()
    private let images = NSCache<NSString, NSImage>()
    private var loading = [String: Task<NSImage?, Never>]()

    func cached(cardID: String) -> NSImage? {
        if let url = OfficialArt.url(cardID, face:false) { return OfficialArt.cached(url) }
        return images.object(forKey:cardID as NSString)
    }

    func load(cardID: String) async -> NSImage? {
        if let url = OfficialArt.url(cardID, face:false), let image = await OfficialArt.image(url) { return image }
        if let hit = images.object(forKey: cardID as NSString) { return hit }
        if let running = loading[cardID] { return await running.value }
        guard let url = URL(string: "https://static.zerotoheroes.com/hearthstone/cardart/tiles/\(cardID).png") else { return nil }
        let task = Task { () -> NSImage? in
            var request = URLRequest(url: url); request.timeoutInterval = 20
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let image = NSImage(data: data) else { return nil }
            return image
        }
        loading[cardID] = task
        let image = await task.value
        loading[cardID] = nil
        if let image { images.setObject(image, forKey: cardID as NSString) }
        return image
    }
}

struct DeckbuilderTileBanner: View {
    let cardID: String
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() }
            else { Color.clear }
        }
        .task(id: cardID) {
            if let hit = DeckbuilderTileImageCache.shared.cached(cardID: cardID) { image = hit; return }
            image = nil
            let result = await DeckbuilderTileImageCache.shared.load(cardID: cardID)
            if !Task.isCancelled { image = result }
        }
    }
}

enum RuneIconStore {
    private static let names: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL?) {
            guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "png" && url.deletingLastPathComponent().lastPathComponent == "RuneIcons" {
                result[url.deletingPathExtension().lastPathComponent] = url
            }
        }
        collect(from: Bundle.main.resourceURL)
        FSResources.roots.forEach { collect(from: $0) }
        return result
    }()

    static func image(_ rune: String) -> NSImage? {
        guard let url = names[rune.lowercased() + "rune"] else { return nil }
        return NSImage(contentsOf: url)
    }
}
