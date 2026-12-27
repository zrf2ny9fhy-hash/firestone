import SwiftUI

// A projection of Blizzard CN's tavern response, keyed by the Power.log card ID.
// Card type 42 is a tavern spell. A missing flag on older data means either mode.
struct BGTavernCard: Codable {
  let name: String
  var text: String?
  let kind: Int
  var tier: Int?
  var cost: Int?
  var duosOnly: Bool?
  var solosOnly: Bool?
  var art: String?
  var normal: String?
  var gold: String?

  static let bundled: [String: BGTavernCard] = {
    for root in FSResources.roots {
      if let data = try? Data(contentsOf: root.appendingPathComponent("BGTavernZhCN.json")),
         let cards = try? JSONDecoder().decode([String: BGTavernCard].self, from: data) { return cards }
    }
    return [:]
  }()

  static func parse(_ item: [String: Any]) -> Self? {
    guard let bg = item["battlegrounds"] as? [String: Any],
          let type = item["card_type_id"] as? Int, [3,4,42,44].contains(type),
          let name = item["name"] as? String, !name.isEmpty else { return nil }
    return Self(name:name, text:item["text"] as? String, kind:type, tier:bg["tier"] as? Int,
      cost:item["mana_cost"] as? Int, duosOnly:bg["duosOnly"] as? Bool,
      solosOnly:bg["solosOnly"] as? Bool, art:item["crop_image"] as? String,
      normal:bg["image"] as? String, gold:bg["imageGold"] as? String)
  }
  func allows(duos: Bool) -> Bool { duos ? solosOnly != true : duosOnly != true }
  func spell(_ id: String) -> TavernSpell? {
    guard kind == 42, let tier, (1...7).contains(tier) else { return nil }
    return TavernSpell(id:id, name:name, tier:tier, cost:cost ?? 0, text:text)
  }
  // Same locale and Battlegrounds renderer as the desktop card tooltip.
  static func localizedFace(_ id:String, golden:Bool = false) -> URL? {
    guard !id.isEmpty, id.utf8.count <= 128,
          id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }) else { return nil }
    let suffix = golden ? "_golden" : ""
    return URL(string:"https://static.firestoneapp.com/cards/bgs/zhCN/256/\(id)\(suffix).png")
  }
  static func imageURL(_ path: String?) -> URL? {
    guard let path, let url = URL(string:path), url.scheme == "https",
          url.host == "hs.res.netease.com" else { return nil }
    return url
  }
}

extension ReferenceLibraryBackend {
  func bgAllowed(_ id: String, duos: Bool) -> Bool { bgOfficial[id]?.allows(duos:duos) ?? true }
  func bgName(_ id: String) -> String {
    if id.isEmpty { return "–" }
    return bgOfficial[id]?.name ?? bgNames[id] ?? OfficialCardCatalog.shared.name(id) ?? id
  }
  func bgText(_ id: String, fallback: String?) -> String? {
    guard let value = bgOfficial[id]?.text, !value.isEmpty else { return fallback }
    return value
  }
}

// Blizzard CN banners reserve the left side for the title. Some return HTTP 200
// with an entirely blank image. Check the illustrated part before caching it.
actor BGPoolBanners {
  static let shared = BGPoolBanners()
  private let cache = NSCache<NSURL, CGImage>()
  private var empty = Set<URL>()
  init() { cache.countLimit = 512 }
  func image(_ url: URL) async -> CGImage? {
    if let image = cache.object(forKey:url as NSURL) { return image }
    guard !empty.contains(url) else { return nil }
    let request = URLRequest(url:url,cachePolicy:.returnCacheDataElseLoad,timeoutInterval:5)
    guard let (data,response) = try? await URLSession.shared.data(for:request),
      (response as? HTTPURLResponse)?.statusCode == 200,
      let source = CGImageSourceCreateWithData(data as CFData,nil),
      let original = CGImageSourceCreateImageAtIndex(source,0,nil) else { return nil }
    guard let image = Self.artwork(original) else { empty.insert(url); return nil }
    cache.setObject(image, forKey:url as NSURL)
    return image
  }
  nonisolated static func artwork(_ image:CGImage) -> CGImage? {
    let w = CGFloat(image.width), h = CGFloat(image.height)
    let rect = w > 3*h ? CGRect(x:w*0.46,y:0,width:w*0.53,height:h) : CGRect(x:0,y:0,width:w,height:h)
    guard let art = image.cropping(to:rect.integral),
      let sample = CGContext(data:nil,width:16,height:8,bitsPerComponent:8,bytesPerRow:64,
                             space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
      let bytes = sample.data?.assumingMemoryBound(to:UInt8.self) else { return nil }
    sample.draw(art,in:CGRect(x:0,y:0,width:16,height:8))
    let colored = stride(from:0,to:512,by:4).filter { i in
      bytes[i+3] > 128 && min(bytes[i],bytes[i+1],bytes[i+2]) < 240
    }
    return colored.count > 12 ? art : nil
  }
}

struct BGPoolArt: View {
  let id: String
  let url: URL?
  var width: CGFloat = 48
  var height: CGFloat = 18
  @State private var loaded: (id:String, image:CGImage)?
  @State private var alternate: (id:String, image:NSImage)?
  var body: some View {
    Group {
      if let loaded, loaded.id == id {
        Image(decorative:loaded.image,scale:1).resizable().interpolation(.high).scaledToFill()
      } else if let alternate, alternate.id == id {
        let side = max(width / 0.66, height)
        Image(nsImage:alternate.image).resizable().interpolation(.high).scaledToFill()
          .frame(width:side,height:side)
      } else {
        Color.clear
      }
    }
    .frame(width:width,height:height).clipped()
    .overlay(LinearGradient(colors:[BGInk.base.opacity(0.62),.clear,.clear],
                            startPoint:.leading,endPoint:.trailing))
    .task(id:id + "|" + (url?.absoluteString ?? "")) {
      let bannerURL = OfficialArt.banner(id,preferred:url)
      if let bannerURL, let image = await BGPoolBanners.shared.image(bannerURL) {
        if !Task.isCancelled { loaded = (id,image) }
        return
      }
      guard !Task.isCancelled else { return }
      // The generic cache may otherwise return the same blank banner we just rejected.
      let fallback = OfficialArt.url(id,face:false)
      if (fallback == nil || fallback != bannerURL), let image = await ConstructedCardArtCache.shared.load(id),
         let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil),
         let art = BGPoolBanners.artwork(cg), !Task.isCancelled {
        if cg.width > 3 * cg.height { loaded = (id,art) } else { alternate = (id,image) }
      } else if !Task.isCancelled, let image = await DeckbuilderTileImageCache.shared.load(cardID:id),
                let cg = image.cgImage(forProposedRect:nil,context:nil,hints:nil),
                let art = BGPoolBanners.artwork(cg), !Task.isCancelled {
        loaded = (id,art)
      }
    }
    .accessibilityHidden(true)
  }
}

extension ReferenceLibraryBackend {
  func bgCatalog(type:String,all:Bool,duos:Bool) -> [RefMinion] {
    if type == "Spells" {
      return bgSpells.filter { bgAllowed($0.id,duos:duos) }.map {
        RefMinion(id:$0.id,name:$0.name,text:$0.text,tier:$0.tier,attack:0,health:0,
                  races:[],isBaconPool:true,mechanics:[])
      }
    }
    return minions.compactMap { card in
      let warped = card.mechanics?.contains("BACON_TIMEWARPED") == true
      guard !card.id.hasSuffix("_G"), !card.id.hasPrefix("TB_BaconUps_"),
            (all || card.isBaconPool || (type == "Timewarped cards" && warped)),
            (type == "Timewarped cards") == warped, bgAllowed(card.id,duos:duos) else { return nil }
      guard let official = bgOfficial[card.id] else { return card }
      return RefMinion(id:card.id,name:official.name,text:bgText(card.id,fallback:card.text),
        tier:official.tier ?? card.tier,attack:card.attack,health:card.health,
        races:card.races,isBaconPool:card.isBaconPool,mechanics:card.mechanics,timewarpedCost:card.timewarpedCost)
    }
  }
}
