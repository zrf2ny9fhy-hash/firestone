import AppKit

/// Exact game IDs matched by dbfId to the Chinese card browser. No name or
/// set-prefix guessing. A full Chinese face and a deck strip serve different uses.
struct OfficialArt: Codable {
    let face: String?
    let tile: String?

    private static let placeholder = "8a60b28b4a9bb70748ce68815582bbde7a0c2ebfdf70988adb51da88c5d655fc.jpg"
    private static func validated(_ path: String?) -> URL? {
        guard let url = BGTavernCard.imageURL(path), url.lastPathComponent != placeholder else { return nil }
        return url
    }

    init?(_ item: [String: Any]) {
        face = Self.validated(item["image"] as? String)?.absoluteString
        tile = Self.validated(item["crop_image"] as? String)?.absoluteString
        if face == nil && tile == nil { return nil }
    }

    private static let bundled: [String:OfficialArt] = {
        for root in FSResources.roots {
            if let data = try? Data(contentsOf:root.appendingPathComponent("OfficialArtZhCN.json")),
               let rows = try? JSONDecoder().decode([String:OfficialArt].self, from:data) { return rows }
        }
        return [:]
    }()

    @MainActor private static var updates = [String:OfficialArt]()
    @MainActor private static var tavern = [String:BGTavernCard]()

    @MainActor static func install(_ cards: [String:OfficialArt]?, tavern: [String:BGTavernCard]?) {
        updates = cards ?? [:]
        self.tavern = tavern ?? [:]
        _ = bundled
    }

    @MainActor static func url(_ id: String, face: Bool) -> URL? {
        let field: KeyPath<OfficialArt, String?> = face ? \.face : \.tile
        if let url = validated(updates[id]?[keyPath:field] ?? bundled[id]?[keyPath:field]) { return url }
        let bg = tavern[id] ?? BGTavernCard.bundled[id]
        return validated(face ? bg?.normal : bg?.art)
    }

    // Reuse the bounded CN disk cache and coalesce in-flight requests. Do not
    // store a fallback under an official key if a download fails temporarily.
    @MainActor private static let images: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.totalCostLimit = 40 * 1024 * 1024
        return cache
    }()

    @MainActor static func cached(_ url: URL) -> NSImage? {
        images.object(forKey:url as NSURL)
    }

    @MainActor static func image(_ url: URL) async -> NSImage? {
        if let hit = cached(url) { return hit }
        guard let image = await BGCardFaces.shared.load(url) else { return nil }
        let result = NSImage(cgImage:image, size:.zero)
        images.setObject(result, forKey:url as NSURL, cost:image.bytesPerRow * image.height)
        return result
    }
}
