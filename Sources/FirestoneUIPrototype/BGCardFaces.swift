import AppKit
import SwiftUI

/// Share in-flight loads with hover, and keep decoded CN faces ready for the
/// first frame. Only prefetch visible rows, leaving capacity for cursor changes.
@MainActor final class BGCardFaces {
  static let shared = BGCardFaces()
  private let images = NSCache<NSURL, CGImage>()
  private var pending = [URL: Task<CGImage?, Never>]()
  private var retryAfter = [URL: Date]()
  private let session: URLSession

  init(session: URLSession? = nil) {
    images.totalCostLimit = 96 * 1024 * 1024
    if let session { self.session = session; return }
    let config = URLSessionConfiguration.default
    let directory = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first?
      .appendingPathComponent("FirestoneUIPrototype/bg-cn-faces",isDirectory:true)
    config.urlCache = URLCache(memoryCapacity:4*1024*1024, diskCapacity:128*1024*1024, directory:directory)
    config.timeoutIntervalForRequest = 5
    self.session = URLSession(configuration:config)
  }

  func cached(_ url:URL) -> CGImage? { images.object(forKey:url as NSURL) }

  private func request(_ url:URL) -> Task<CGImage?, Never>? {
    if let existing = pending[url] { return existing }
    guard (retryAfter[url] ?? .distantPast) <= Date() else { return nil }
    let task = Task { () -> CGImage? in
      defer { pending[url] = nil }
      if let image = await Self.decode(url,session:session) {
        images.setObject(image,forKey:url as NSURL,cost:image.bytesPerRow*image.height)
        retryAfter[url] = nil
        return image
      }
      retryAfter[url] = Date().addingTimeInterval(3)
      return nil
    }
    pending[url] = task
    return task
  }

  func load(_ url:URL) async -> CGImage? {
    if let image = cached(url) { return image }
    return await request(url)?.value
  }

  func warm(_ layout:BGPoolLayout, catalog:[String:BGTavernCard], golden:Bool) {
    guard !layout.viewport.isEmpty else { return }
    // Bound the warmed set below the cache cost limit even at tiny UI scales.
    var budget = 48
    for gold in [false,true] where !gold || golden {
      for row in layout.rows where layout.viewport.intersects(row.rect) {
        guard pending.count < 4 else { return }
        let entry = catalog[row.id] ?? BGTavernCard.bundled[row.id]
        guard !gold || entry?.kind == 4 else { continue }
        let detail = BGMinionDetailPair(entry:entry,showGolden:gold,id:row.id)
        guard let url = gold ? detail.goldenURL : detail.normalURL else { continue }
        guard budget > 0 else { return }
        budget -= 1
        guard cached(url) == nil else { continue }
        _ = request(url)
      }
    }
  }

  private nonisolated static func decode(_ url:URL, session:URLSession) async -> CGImage? {
    // The official CDN uses content hashes, so an existing file is reusable.
    let hashed = url.host == "hs.res.netease.com"
    let request = URLRequest(url:url,cachePolicy:hashed ? .returnCacheDataElseLoad : .useProtocolCachePolicy,
                             timeoutInterval:5)
    guard let (data,response) = try? await session.data(for:request),
          (response as? HTTPURLResponse)?.statusCode == 200,
          let source = CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
    let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
      kCGImageSourceThumbnailMaxPixelSize:680,kCGImageSourceShouldCacheImmediately:true]
    return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
  }
}

struct BGOfficialFace: View {
  let url: URL
  var alternate:URL? = nil
  @State private var loaded: (url:URL, image:CGImage)?
  var body: some View {
    ZStack {
      if let image = loaded?.url == url ? loaded?.image : BGCardFaces.shared.cached(url) {
        Image(decorative:image,scale:1).resizable().interpolation(.high).scaledToFit()
      } else {
        Color.clear
      }
    }.frame(width:220,height:288).shadow(color:.black.opacity(0.6),radius:5)
      .task(id:url) {
        let cache = BGCardFaces.shared
        if let alternate, let image = cache.cached(alternate), cache.cached(url) == nil {
          loaded = (url,image)
          return
        }
        var image = await cache.load(url)
        if image == nil, !Task.isCancelled, let alternate, alternate != url {
          image = await cache.load(alternate)
        }
        if let image, !Task.isCancelled { loaded = (url,image) }
      }
  }
}
