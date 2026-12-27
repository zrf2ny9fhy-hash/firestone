import SwiftUI

func firestoneManaCostBackground(_ rarity: String?) -> Color {
    switch rarity?.lowercased() {
    case "rare": return Color(hex: 0x357EE3)
    case "epic": return Color(hex: 0x6D3E92)
    case "legendary": return Color(hex: 0xAE7014)
    case "common": return Color(hex: 0xBFC1C4)
    default: return Color(hex: 0x303352)
    }
}

func firestoneManaCostForeground(_ rarity: String?) -> Color {
    switch rarity?.lowercased() {
    case "rare", "epic", "legendary", "common": return Color(hex: 0x07081F)
    default: return Color(hex: 0x9FB6D7)
    }
}

@MainActor
enum FirestoneDeckArt {
    // Local mock rows keep semantic ids (c1/d1); map the few names whose mock spelling
    // differs from the reference card data to official art ids.
    static let nameAliases: [String: String] = [
        "Rokara, the Valorous": "AV_202",
        "Fiddlfire Imp": "JAM_032",
        "The Galactic Projection": "TOY_378"
    ]

    static func cardID(for name: String, in library: ReferenceLibraryBackend) -> String? {
        if let alias = nameAliases[name] { return alias }
        return library.card(named: name)?.id
    }
}

/// Exact Firestone `card_legendary.svg` path (viewBox 0 0 13 12, fill #FFB948).
struct FirestoneLegendaryStar: View {
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 6.5, y: 0))
            p.addLine(to: CGPoint(x: 7.95934, y: 4.49139))
            p.addLine(to: CGPoint(x: 12.6819, y: 4.49139))
            p.addLine(to: CGPoint(x: 8.86126, y: 7.26722))
            p.addLine(to: CGPoint(x: 10.3206, y: 11.7586))
            p.addLine(to: CGPoint(x: 6.5, y: 8.98278))
            p.addLine(to: CGPoint(x: 2.6794, y: 11.7586))
            p.addLine(to: CGPoint(x: 4.13874, y: 7.26722))
            p.addLine(to: CGPoint(x: 0.318133, y: 4.49139))
            p.addLine(to: CGPoint(x: 5.04066, y: 4.49139))
            p.closeSubpath()
        }.fill(Color(hex: 0xFFB948))
        .frame(width: 13, height: 12)
    }
}

/// The 23x23 overlay badge from Firestone's `.number-of-copies` / `.legendary-symbol`:
/// #131010 fill, outer 1px #9fb6d7 + inner 1px #9fb6d7 border.
struct FirestoneDeckBadge<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        ZStack {
            Rectangle().fill(Color(hex: 0x131010))
            Rectangle().strokeBorder(Color(hex: 0x9FB6D7), lineWidth: 1)
            ZStack { content }
                .frame(width: 19, height: 19)
                .overlay(Rectangle().strokeBorder(Color(hex: 0x9FB6D7), lineWidth: 1))
        }
        .frame(width: 23, height: 23)
    }
}

/// Firestone decklist row (`.deck-card` from the overlay CSS): card-tile banner with
/// blurred gradient + crisp right image, 30px #303352 mana-cost chip, 13px #ffe3ba name,
/// and double-border quantity / legendary-star badges. Hover mirrors `transform: scale(1.1)`.
struct FirestoneDeckCardRow: View {
    @Environment(\.trackerTheme) private var theme
    @ObservedObject private var settings = SettingsCenterBackend.shared
    let artID: String?
    let cost: Int
    let name: String
    let count: Int
    let isLegendary: Bool
    var rarity: String? = nil
    var height: CGFloat = 30
    var tintName = false
    private var titleColor:Color {
        if tintName {
            switch rarity?.uppercased() {
            case "LEGENDARY": return Color(hex:0xFFB43A)
            case "EPIC": return Color(hex:0xDB90FF)
            case "RARE": return Color(hex:0x73BDFF)
            case "COMMON": return Color(hex:0xE1E4EC)
            default: break
            }
        }
        return theme == .arena ? DraftStyle.ink : Color(hex:0xFFE3BA)
    }
    var compactArena = false
    var secretHint: String? = nil
    var highlighted: Bool = false
    var onHoverChange: (Bool) -> Void = { _ in }
    var forceHover: Bool = false
    var marker: TrackerMarker? = nil
    @State private var hovering = false

    private var emphasized: Bool { hovering || forceHover }

    private var displayName: String {
        if let artID, let n = OfficialCardCatalog.shared.name(artID) { return n }
        return name
    }

    var body: some View {
        ZStack(alignment: .leading) {
            theme == .arena ? theme.rate : Color(hex: 0x101530)
            if let artID {
                if settings.flag("useNewCardTileStyle") {
                    DeckbuilderTileBanner(cardID: artID)
                        .frame(maxWidth: .infinity).frame(height: height).clipped()
                        .blur(radius: 8).brightness(-0.38).opacity(0.85)
                        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .leading, endPoint: .trailing))
                }
                HStack(spacing: 0) {
                    Spacer()
                    DeckbuilderTileBanner(cardID: artID)
                        .frame(width: height * 256 / 59, height: height)
                        .mask(LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: 0.15),
                            .init(color: .black, location: 0.40),
                            .init(color: .black, location: 1)
                        ], startPoint: .leading, endPoint: .trailing))
                        .overlay(Color.black.opacity(0.2))
                }
            }
            HStack(spacing: 0) {
                Text(verbatim: "\(cost)").font(FSFont.ui(compactArena ? 12 : 16, weight: .bold)).monospacedDigit().foregroundStyle(firestoneManaCostForeground(rarity))
                    .frame(width: compactArena ? 23 : theme == .arena ? height : 30, height: height).background(firestoneManaCostBackground(rarity))
                Text(displayName).font(FSFont.ui(compactArena ? 10.5 : 13)).foregroundStyle(titleColor).lineLimit(1)
                    .shadow(color: .black.opacity(0.85), radius: 0.4, x: 0, y: 0)
                    .padding(.leading, compactArena || theme == .arena ? 6 : 10)
                if let secretHint {
                    Text(secretHint).font(FSFont.ui(9,weight:.medium)).lineLimit(1).fixedSize()
                        .foregroundStyle(theme.text).padding(.horizontal,3).padding(.vertical,1)
                        .background(theme.panel.opacity(0.85),in:RoundedRectangle(cornerRadius:3))
                        .padding(.leading,4)
                }
                Spacer(minLength: 4)
                if let marker {
                    FirestoneDeckBadge {
                        if marker == .skull {
                            TrackerSkullGlyph().frame(width:14,height:14)
                        } else {
                            Image(systemName:"gift.fill").font(.system(size:12,weight:.semibold)).foregroundStyle(FS.accent)
                        }
                    }.padding(.trailing,3)
                }
                if theme == .arena && (count > 1 || isLegendary) {
                    Text(count > 1 ? "×\(count)" : "★").font(FSFont.ui(12,weight:.bold))
                        .foregroundStyle(count > 1 ? Color.white : DraftStyle.gold)
                        .frame(minWidth:22,minHeight:height).background(Color.black.opacity(0.76))
                } else if isLegendary {
                    FirestoneDeckBadge { FirestoneLegendaryStar() }
                } else if count > 1 {
                    FirestoneDeckBadge {
                        Text(verbatim: "\(count)").font(FSFont.ui(15, weight: .bold)).foregroundStyle(Color(hex: 0x9FB6D7))
                    }
                }
            }.padding(.trailing, 1)
        }
        .frame(height: height)
        .clipped()
        .overlay(
            LinearGradient(colors: [
                Color.white.opacity(highlighted || emphasized ? 0.20 : 0),
                Color.clear,
                Color.black.opacity(highlighted || emphasized ? 0.22 : 0)
            ], startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
        )
        .overlay(
            Rectangle().stroke(
                LinearGradient(colors: [Color.white.opacity(0.65), FS.accent, Color.black.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: highlighted || emphasized ? 2 : 0
            ).allowsHitTesting(false)
        )
        .shadow(color: .black.opacity(emphasized ? 0.8 : 0), radius: emphasized ? 6 : 0, x: 0, y: emphasized ? 4 : 0)
        .shadow(color: FS.accent.opacity(emphasized ? 0.45 : 0), radius: emphasized ? 6 : 0)
        .scaleEffect(emphasized ? 1.10 : 1.0)
        .offset(y: emphasized ? -2 : 0)
        .animation(.easeOut(duration: 0.12), value: emphasized)
        .zIndex(emphasized ? 9 : 0)
        // Hit-test the ORIGINAL full row, not the scaled/offset render. Attaching onHover
        // inside the transform let the bottom edge of the row move out from under the cursor:
        // hover flipped off → animation collapsed → cursor was inside again → off/on loop.
        // That made 灵魂献祭 (and whichever row the cursor fell into) jitter every few frames.
        .frame(height: height)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            onHoverChange(inside)
        }
    }
}
