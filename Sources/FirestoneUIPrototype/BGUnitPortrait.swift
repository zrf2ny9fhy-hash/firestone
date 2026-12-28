import SwiftUI

/// The official 243 x 64 deck strip can omit the entire minion. Use the
/// illustration inside the card frame for an oval, keeping the strip as fallback.
@MainActor enum BGUnitArt {
  static func portrait(_ face:CGImage) -> CGImage? {
    guard face.width >= 202, face.width * 558 == face.height * 404 else { return nil }
    let scale = CGFloat(face.width) / 404
    let bounds = CGRect(x:109*scale,y:72*scale,width:164*scale,height:194*scale)
    return face.cropping(to:bounds)
  }

  // Share the existing face cache with hover previews. Limit new work when
  // opening a long replay list and skip offscreen rows before issuing requests.
  private static var active = 0
  private static var waiting = [CheckedContinuation<Void,Never>]()
  private static func acquire() async {
    if active < 2 { active += 1; return }
    await withCheckedContinuation { waiting.append($0) }
  }
  private static func release() {
    if waiting.isEmpty { active -= 1 } else { waiting.removeFirst().resume() }
  }

  private static func face(_ url:URL) async -> CGImage? {
    if let cached = BGCardFaces.shared.cached(url) { return portrait(cached) }
    guard !PartnerAccess.inGame else { return nil }
    await acquire()
    defer { release() }
    guard !Task.isCancelled, !PartnerAccess.inGame,
          let image = await BGCardFaces.shared.load(url) else { return nil }
    return portrait(image)
  }

  static func load(_ id:String) async -> NSImage? {
    guard !id.isEmpty, !Task.isCancelled else { return nil }
    if let url = OfficialArt.url(id,face:true), let crop = await face(url) {
      return NSImage(cgImage:crop,size:.zero)
    }
    guard !Task.isCancelled else { return nil }
    return await ConstructedCardArtCache.shared.load(id)
  }

  static func offset(ratio:CGFloat, height:CGFloat) -> CGFloat {
    // The illustration in a deck strip is on the right. Square token art
    // and portraits from the full card must stay centered.
    ratio >= 3 ? -height * ratio * 0.17 : 0
  }
}

struct BGUnitPortrait:View {
  let card:String
  let size:CGFloat
  @State private var loaded:(id:String,image:NSImage)?

  var body:some View {
    let height = size * 1.18
    ZStack {
      LinearGradient(colors:[Color(hex:0x34485e),FS.surfaceRaised],startPoint:.topLeading,endPoint:.bottomTrailing)
      if let loaded, loaded.id == card {
        let image = loaded.image
        let ratio = image.size.width / max(1,image.size.height)
        let zoom:CGFloat = (0.98...1.02).contains(ratio) ? 1.09 : 1
        Image(nsImage:image).resizable().interpolation(.high).scaledToFill()
          .frame(width:size*zoom,height:height*zoom)
          .offset(x:BGUnitArt.offset(ratio:ratio,height:height))
      }
    }
    .frame(width:size,height:height)
    .task(id:card,priority:.utility) {
      if let image = await BGUnitArt.load(card), !Task.isCancelled { loaded = (card,image) }
    }
  }
}
