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
    private var folded:Bool { folding.folded }

    var body:some View {
        VStack(spacing:layout.gap) {
            Button { toggle() } label: {
                Text("计数器")
                    .frame(maxWidth:.infinity,alignment:theme == .arena ? .leading : .center)
                    .overlay(alignment:.trailing) {
                        Image(systemName:folded ? "chevron.up" : "chevron.down").font(.system(size:13))
                    }
                    .frame(height:layout.header).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !folded {
                HStack(spacing:layout.columnGap) {
                    Text(theme == .arena ? "我方" : "玩家").foregroundStyle(theme == .arena ? theme.text : TrackerColors.win).frame(width:layout.columnWidth)
                    Text("对手").foregroundStyle(theme == .arena ? theme.text : TrackerColors.loss).frame(width:layout.columnWidth)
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
                        let bounds = viewport.frame(in:.global)
                        CounterHover.shared.regions = rows.compactMap { row in
                            let frame = row.frame.intersection(bounds)
                            guard !frame.isEmpty else { return nil }
                            return CounterRegion(frame:frame,own:row.own,item:row.item)
                        }
                    }
                    .onDisappear { CounterHover.shared.regions = []; CounterHover.shared.hide() }
                }
            }
        }
        .font(FSFont.ui(15))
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
            .background(theme == .arena ? theme.panel : (own ? Color.green : Color.red).opacity(0.23),in:RoundedRectangle(cornerRadius:6))
            .background(GeometryReader { geo in
                Color.clear.preference(key:CounterRegions.self,value:[
                    CounterRegion(frame:geo.frame(in:.global),own:own,item:item)
                ])
            })
            .accessibilityHint(item.explanation)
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

private struct CounterCardArt:View {
    let id:String
    let fixedPortrait:Bool
    @State private var art:NSImage?
    var body:some View {
        Group {
            if let art {
                // Some square portraits contain a 3:4 illustration with white
                // side gutters. Fill the circle from its center, leaving wide tiles alone.
                Image(nsImage:art).resizable().interpolation(.high).scaledToFill()
                    .scaleEffect(fixedPortrait && abs(art.size.width-art.size.height) <= 1 ? (id == "BE_013" ? 1.52 : 1.42) : 1)
            } else {
                Image(systemName:"circle.hexagongrid").foregroundStyle(TrackerColors.blue)
            }
        }.task(id:id) {
            if let cached = ConstructedCardArtCache.shared.cached(id) { art = cached; return }
            if fixedPortrait, let portrait = await ConstructedCardArtCache.shared.load(id) {
                art = portrait
                return
            }
            if let url = URL(string:"https://art.hearthstonejson.com/v1/tiles/\(id).png"),
               let (data,_) = try? await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:5)),
               let tile = NSImage(data:data) { art = tile }
            else if !fixedPortrait && !Task.isCancelled { art = await ConstructedCardArtCache.shared.load(id) }
        }
    }
}
