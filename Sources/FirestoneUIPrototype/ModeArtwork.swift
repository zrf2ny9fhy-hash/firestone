import SwiftUI

struct ModeArtwork: View {
  var arena = false
  var body: some View {
    GeometryReader { geo in
      ZStack {
        Color(hex:0x190F17)
        AsyncImage(url:URL(string:"https://static.zerotoheroes.com/hearthstone/asset/firestone/images/backgrounds/battlegrounds.jpg")) { image in
          image.resizable().scaledToFill()
        } placeholder: { Color.clear }
        RadialGradient(colors:arena
          ? [Color(hex:0x56063F).opacity(0.78),Color(hex:0x21151E).opacity(0.94)]
          : [Color(hex:0x5E0B46).opacity(0.70),Color(hex:0x1E0116)],
          center:.center,startRadius:0,endRadius:geo.size.width * 0.34)
      }.frame(width:geo.size.width,height:geo.size.height).clipped()
    }.allowsHitTesting(false)
  }
}

struct ModeEmptyState: View {
  let arena:Bool
  let subtitle:String
  var deck = false
  private static let cards = artwork("decktracker")
  private static func artwork(_ name:String) -> NSImage? {
    for root in FSResources.roots {
      let url = root.appendingPathComponent("Icons/\(name).svg")
      guard let raw = try? String(contentsOf:url,encoding:.utf8) else { continue }
      let svg = raw.replacingOccurrences(of:"#FFB948",with:"#DFB3D3")
        .replacingOccurrences(of:"#8E5B23",with:"#CE73B4")
        .replacingOccurrences(of:"width=\"65\" height=\"60\"",with:"width=\"650\" height=\"600\"")
      if let image = NSImage(data:Data(svg.utf8)) { return image }
    }
    return nil
  }
  private static let key = artwork("arena")
  private static let stars = artwork("battlegrounds")
  var body: some View {
    VStack(spacing:0) {
      if let image = deck ? Self.cards : (arena ? Self.key : Self.stars) {
        Image(nsImage:image).resizable().scaledToFit().frame(height:200)
      }
      Text(arena ? "暂无信息" : "暂无记录").font(FSFont.ui(14,weight:.bold))
      Text(subtitle).font(FSFont.ui(13)).padding(.top,10)
    }.foregroundStyle(Color(hex:0xDFB3D3)).frame(maxWidth:.infinity,maxHeight:.infinity)
  }
}
