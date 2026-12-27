import AppKit

/// Exact game IDs matched by dbfId to the Chinese card browser. No name or
/// set-prefix guessing. A full Chinese face and a deck strip serve different uses.
struct OfficialArt: Codable {
    let face: String?
    let tile: String?

    // These CDN objects return HTTP 200 even though they contain no art.
    private static let placeholders:Set<String> = [
        "8a60b28b4a9bb70748ce68815582bbde7a0c2ebfdf70988adb51da88c5d655fc.jpg",
        "e3b2bfcbbc9adb5aaf61ad297755af8f0af0e3f8fcfaba903b885331eb156b8f.png"
    ]
    private static func validated(_ path: String?) -> URL? {
        guard let url = BGTavernCard.imageURL(path), !placeholders.contains(url.lastPathComponent) else { return nil }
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
        return face ? validated(bg?.normal) : banner(id,preferred:BGTavernCard.imageURL(bg?.art))
    }

    @MainActor static func banner(_ id:String,preferred:URL?) -> URL? {
        if let url = validated(preferred?.absoluteString) { return url }
        // Alleycat shares the illustration of its collectible version. Keep the BG
        // entity, stats, golden face and the Tabbycat token entirely separate.
        if id == "BG_CFM_315" || id == "TB_BaconUps_093" {
            return validated(updates["CFM_315"]?.tile) ?? validated(bundled["CFM_315"]?.tile)
        }
        return validated(BGTavernCard.bundled[id]?.art)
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
