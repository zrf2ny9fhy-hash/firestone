import SwiftUI

// The AppKit window and the SwiftUI content use the same unscaled dimensions.
struct CounterPanelLayout {
    let expanded:Bool
    var width:CGFloat { expanded ? 324 : 240 }
    var iconSize:CGFloat { expanded ? 32 : 24 }
    var rowHeight:CGFloat { expanded ? 44 : 40 }
    let inset:CGFloat = 6, gap:CGFloat = 5, columnGap:CGFloat = 6
    let header:CGFloat = 20, heading:CGFloat = 18
    var columnWidth:CGFloat { (width - 2*inset - columnGap)/2 }

    func height(rows:Int,folded:Bool) -> CGFloat {
        let title = 2*inset + header
        guard !folded else { return title }
        let visible = CGFloat(min(4,max(2,rows)))
        return title + heading + gap + visible*(rowHeight+gap)
    }
}

extension Array where Element == TrackerCounterSeed {
    mutating func appendEffects(_ effects:[TrackerGlobalEffectCardSeed]) {
        for effect in effects where !contains(where:{ $0.cardID == effect.cardID }) {
            append(.init(id:"effect-"+effect.id,label:effect.label,value:"",cardID:effect.cardID,
                         icon:nil,tooltip:effect.tooltip ?? effect.effect))
        }
    }
}

extension TrackerBattleSeed {
    var previewCounters:TrackerCountersSeed {
        func column(_ items:[TrackerCounterSeed],_ effects:[TrackerGlobalEffectCardSeed],_ digs:Int?) -> [TrackerCounterSeed] {
            var rows = items
            if let digs, digs > 0 { rows.append(.excavation(digs)) }
            rows.appendEffects(effects)
            return rows
        }
        return .init(player:column(counters.player,globalEffectCards.player,excavate?.player),
                     opponent:column(counters.opponent,globalEffectCards.opponent,excavate?.opponent))
    }
}

extension TrackerCountersSeed {
    var rowCount:Int { max(player.count,opponent.count) }
}

// Only this view subscribes to folding, so a click cannot invalidate the deck lists.
final class CounterFoldState:ObservableObject {
    @Published var folded = false
}

struct LiveCounterPanel:View {
    @Environment(\.trackerTheme) private var theme
    let counters:TrackerCountersSeed
    let layout:CounterPanelLayout
    @ObservedObject var folding:CounterFoldState
    let toggle:() -> Void
    var isPreview = false
    private var folded:Bool { folding.folded }

    var body:some View {
        VStack(spacing:layout.gap) {
            Button { toggle() } label: {
                Text("计数器")
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .overlay(alignment:.trailing) {
                        Image(systemName:folded ? "chevron.up" : "chevron.down").font(.system(size:13))
                    }
                    .frame(height:layout.header).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !folded {
                HStack(spacing:layout.columnGap) {
                    Text("我方").foregroundStyle(theme.text).frame(width:layout.columnWidth)
                    Text("对手").foregroundStyle(theme.text).frame(width:layout.columnWidth)
                }.frame(height:layout.heading)
                // A single scroll origin keeps both sides aligned even on overflow.
                // Intersect with the actual scroll viewport so a scrolled-off row
                // never responds over the header or the adjacent column.
                GeometryReader { viewport in
                    ScrollView(showsIndicators:false) {
                        VStack(spacing:layout.gap) {
                            ForEach(0..<counters.rowCount,id:\.self) { index in
                                HStack(spacing:layout.columnGap) {
                                    cell(counters.player,index,own:true)
                                    cell(counters.opponent,index,own:false)
                                }
                            }
                        }
                    }
                    .onPreferenceChange(CounterRegions.self) { rows in
                        guard !isPreview else { return }
                        let bounds = viewport.frame(in:.global)
                        CounterHover.shared.regions = rows.compactMap { row in
                            let frame = row.frame.intersection(bounds)
                            guard !frame.isEmpty else { return nil }
                            return CounterRegion(frame:frame,own:row.own,item:row.item)
                        }
                    }
                    .onDisappear {
                        guard !isPreview else { return }
                        CounterHover.shared.regions = []
                        CounterHover.shared.hide()
                    }
                }
            }
        }
        .font(FSFont.ui(15))
        .foregroundStyle(theme.text)
        .padding(layout.inset)
        .frame(width:layout.width)
        .frame(maxHeight:layout.height(rows:counters.rowCount,folded:folded),alignment:.top)
        .background(theme.panel.opacity(0.94),in:RoundedRectangle(cornerRadius:7))
    }

    @ViewBuilder private func cell(_ items:[TrackerCounterSeed],_ index:Int,own:Bool) -> some View {
        if items.indices.contains(index) {
            let item = items[index]
            HStack(spacing:layout.expanded ? 5 : 3) {
                icon(item)
                    .frame(width:layout.iconSize,height:layout.iconSize)
                    .clipShape(Circle())
                Text(label(for:item))
                    .font(FSFont.ui(layout.expanded ? 13 : 11.5,weight:.medium))
                    .foregroundStyle(theme == .arena ? theme.text : Color(hex:0xE1EBFF))
                    .lineLimit(2)
                    .minimumScaleFactor(0.80)
                    .frame(maxWidth:.infinity,alignment:.leading)
                if !item.value.isEmpty {
                    Text(item.value).monospacedDigit().foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width:valueWidth(item.value),alignment:.trailing)
                        .layoutPriority(1)
                }
            }
            .padding(.horizontal,layout.expanded ? 6 : 4)
            .frame(width:layout.columnWidth,height:layout.rowHeight)
            .background(theme.panel,in:RoundedRectangle(cornerRadius:6))
            .background(GeometryReader { geo in
                Color.clear.preference(key:CounterRegions.self,value:[
                    CounterRegion(frame:geo.frame(in:.global),own:own,item:item)
                ])
            })
            .accessibilityHint(item.explanation)
            .overlay {
                if isPreview { Color.clear.contentShape(Rectangle()).help(item.explanation) }
            }
        } else {
            Color.clear.frame(width:layout.columnWidth,height:layout.rowHeight).accessibilityHidden(true)
        }
    }

    private func valueWidth(_ value:String) -> CGFloat {
        switch value.count {
        case 1: return 11
        case 2: return 19
        default: return min(layout.expanded ? 46 : 33, CGFloat(value.count)*9)
        }
    }

    private func label(for item:TrackerCounterSeed) -> String {
        guard !layout.expanded else { return item.label }
        switch item.id {
        case "argus-portal": return "阿古斯\n传送门"
        case "playerCeaselessExpanseCounter", "opponentCeaselessExpanseCounter": return "无界空宇\n观测减费"
        default: return item.label
        }
    }

    @ViewBuilder private func icon(_ item:TrackerCounterSeed) -> some View {
        if item.id == "schools" {
            SpellSchoolIcon()
        } else if let id = item.cardID {
            CounterCardArt(id:id,fixedPortrait:item.icon == "dig" || item.id == "cthun").id(id)
        } else if item.icon == "skull" {
            TrackerSkullGlyph()
        } else if item.icon == "fatigue", let image = TrackerFixedIcons.fatigue {
            Image(nsImage:image).resizable().scaledToFill()
        } else {
            let symbol = item.icon.flatMap { $0.hasPrefix("sf.") ? String($0.dropFirst(3)) : nil } ?? (item.icon == "dig" ? "hammer.fill" : "number")
            Image(systemName:symbol).font(.system(size:layout.expanded ? 17 : 14)).foregroundStyle(theme.text)
        }
    }
}

// Card art can be padded inside the bitmap. Aspect-fill alone also scales
// those margins. Inspect a small thumbnail only when the source is loaded.
@MainActor
enum CounterPortrait {
    private static let cache: NSCache<NSImage, NSImage> = {
        let result = NSCache<NSImage, NSImage>()
        result.countLimit = 96
        return result
    }()

    static func filled(_ source: NSImage) -> NSImage {
        if let cached = cache.object(forKey: source) { return cached }
        guard let image = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return source }
        let result: NSImage
        if let rect = contentRect(image), let cropped = image.cropping(to: rect) {
            result = NSImage(cgImage: cropped, size: .zero)
        } else {
            result = source
        }
        cache.setObject(result, forKey: source)
        return result
    }

    private static func contentRect(_ image: CGImage) -> CGRect? {
        let n = 96
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8,
                                      bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: format), let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        // Ignore corners and tolerate small JPEG artifacts along white borders.
        func margin(_ index: (Int, Int) -> Int) -> Int {
            for depth in 0..<(n / 3) {
                var ink = 0
                for i in (n / 4)..<(3 * n / 4) {
                    let p = index(depth, i) * 4
                    if pixels[p+3] > 220 && min(pixels[p], pixels[p+1], pixels[p+2]) < 239 {
                        ink += 1
                        if ink >= 4 { return depth == 0 ? 0 : depth + 2 }
                    }
                }
            }
            return 0
        }
        let left = margin { $1 * n + $0 }
        let right = margin { $1 * n + n - 1 - $0 }
        let top = margin { $0 * n + $1 }
        let bottom = margin { (n - 1 - $0) * n + $1 }
        guard left + right + top + bottom > 0 else { return nil }
        let dx = CGFloat(image.width) / CGFloat(n), dy = CGFloat(image.height) / CGFloat(n)
        let x = ceil(CGFloat(left) * dx), y = ceil(CGFloat(top) * dy)
        return CGRect(x: x, y: y, width: floor(CGFloat(n-right) * dx) - x,
                      height: floor(CGFloat(n-bottom) * dy) - y)
    }
}

private struct CounterCardArt:View {
    let id:String
    let fixedPortrait:Bool
    @State private var art:NSImage?
    var body:some View {
        Group {
            if let art {
                Image(nsImage:art).resizable().interpolation(.high).scaledToFill()
            } else {
                Image(systemName:"circle.hexagongrid").foregroundStyle(TrackerColors.blue)
            }
        }.task(id:id) {
            if let source = await loadArt(), !Task.isCancelled {
                art = CounterPortrait.filled(source)
            }
        }
    }

    private func loadArt() async -> NSImage? {
        // The two fixed minion icons use the illustration inside the CN card
        // face. Its portrait is taller and sharper than the 64px deck strip.
        if fixedPortrait, let url = OfficialArt.url(id, face:true),
           let face = await BGCardFaces.shared.load(url), face.width * 558 == face.height * 404 {
            let unit = CGFloat(face.width) / 404
            let bounds = CGRect(x:115*unit, y:85*unit, width:157*unit, height:157*unit)
            if let portrait = face.cropping(to:bounds) { return NSImage(cgImage:portrait,size:.zero) }
        }
        if !Task.isCancelled, let portrait = await ConstructedCardArtCache.shared.load(id) { return portrait }
        guard !Task.isCancelled else { return nil }
        return await DeckbuilderTileImageCache.shared.load(cardID:id)
    }
}
