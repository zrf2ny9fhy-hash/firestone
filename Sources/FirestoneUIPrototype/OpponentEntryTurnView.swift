import SwiftUI

/// Offsets from the top center of the game content in a 1732px-high reference
/// viewport. The opponent fan tightens with hand size, independently of aspect ratio.
enum OpponentHandLayout {
    private static let corners: [[(CGFloat,CGFloat)]] = [
        [],
        [(-88,110)],
        [(-176,102),(-3,111)],
        [(-247,87),(-79,111),(94,104)],
        [(-312,63),(-163,99),(-7,111),(160,96)],
        [(-325,60),(-206,91),(-84,109),(42,110),(171,96)],
        [(-332,54),(-232,83),(-132,103),(-29,112),(76,106),(181,90)],
        [(-337,46),(-256,72),(-168,95),(-81,110),(6,112),(96,104),(189,88)]
    ]

    static func corner(index:Int, count:Int, size:CGSize) -> CGPoint {
        guard (0..<count).contains(index) else { return .zero }
        let scale = min(size.height, size.width * 0.75) / 1732
        let x, y: CGFloat
        if count < corners.count {
            (x,y) = corners[count][index]
        } else {
            // Interpolate the tighter fan along its curved edge for larger hands.
            let t = CGFloat(index) / CGFloat(count-1)
            let spread = 1 - 7 / CGFloat(count)
            x = -337 - 50 * spread + (526 + 100 * spread) * t - 31 * t * (1-t)
            y = 112 - (x+28)*(x+28)*0.00068 - spread*12
        }
        return CGPoint(x:size.width/2 + x*scale, y:y*scale)
    }
}

struct OpponentHandBadge:View {
    @Environment(\.trackerTheme) private var theme
    let badge:OpponentHandEntry.Badge
    let diameter:CGFloat

    private var title:String {
        switch badge {
        case .coin: return "幸运币"
        case .kept: return "起手保留"
        case .replaced: return "起手换入"
        case .opening: return "起手牌，留换待确认"
        case .round(let n): return "第 \(n) 回合入手"
        }
    }

    var body:some View {
        ZStack {
            Circle().fill(theme.panel)
            Circle().strokeBorder(theme == .arena ? theme.border : theme.text,
                                  lineWidth:theme == .arena ? 0.6 : 1.5)
            switch badge {
            case .kept:
                Image(systemName:"checkmark").font(.system(size:diameter*0.55,weight:.bold))
            case .replaced:
                Image(systemName:"arrow.clockwise").font(.system(size:diameter*0.61,weight:.bold))
            case .coin: number("0")
            case .opening: number("M")
            case .round(let n): number(String(n))
            }
        }
        .foregroundStyle(theme.text)
        .frame(width:diameter,height:diameter)
        .overlay(alignment:.bottomTrailing) {
            if badge == .coin, let coin = MetaCardArtStore.image("GAME_005") {
                // The classic portrait has thin bands at the top and bottom.
                // Crop the display around the tilted coin without moving the 0.
                Image(nsImage:coin).resizable().interpolation(.high).scaledToFill()
                    .scaleEffect(1.25).offset(y:diameter*0.036)
                    .frame(width:diameter*0.84,height:diameter*0.84)
                    .clipShape(Circle())
                    .offset(x:diameter*0.32,y:diameter*0.57)
            }
        }
        .accessibilityElement(children:.ignore).accessibilityLabel(title)
    }

    private func number(_ text:String) -> some View {
        Text(text).font(FSFont.ui(diameter*0.52,weight:.semibold))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
    }
}

struct OpponentHandBadges: View {
    let hand: [OpponentHandEntry]
    var movable = false

    var body: some View {
        GeometryReader { geo in
            let diameter = SettingsCenterBackend.shared.factor("decktrackerOpponentHandScale") * min(23,max(10,geo.size.height * 0.0265),geo.size.height * 0.31 / CGFloat(max(1,hand.count)))
            ForEach(Array(hand.enumerated()),id:\.element.entityID) { i,entry in
                let center = OpponentHandLayout.corner(index:i,count:hand.count,size:geo.size)
                let marker = OpponentHandBadge(badge:entry.badge,diameter:diameter)
                if movable && SettingsCenterBackend.shared.flag("dectrackerShowOpponentTurnDraw") { marker.hudMarker("opponent.hand.\(i)",x:center.x,y:center.y,in:geo.size) }
                else if !movable { marker.position(center) }
            }
        }.allowsHitTesting(movable)
    }
}

/// The preview board is a fixed, scaled-to-fill image.
struct TrackerOpponentEntryMarkers: View {
    let entries: TrackerOpponentEntryTurnsSeed
    let boardSize: CGSize

    private static let sourceSize = CGSize(width: 1315, height: 700)

    var body: some View {
        ZStack(alignment: .topLeading) {
            let scale = max(boardSize.width / Self.sourceSize.width, boardSize.height / Self.sourceSize.height)
            let height = Self.sourceSize.height * scale
            OpponentHandBadges(hand:entries.hand.sorted { $0.x < $1.x }.enumerated().map {
                OpponentHandEntry(entityID:$0.offset,turn:$0.element.enteredTurn)
            })
            .frame(width:Self.sourceSize.width * scale,height:height)
            .offset(x:(boardSize.width-Self.sourceSize.width*scale)/2,y:(boardSize.height-height)/2)
            ForEach(entries.board) { e in
                marker(e, kind: "board")
                    .position(screenPoint(e))
            }
        }
        .frame(width: boardSize.width, height: boardSize.height, alignment: .topLeading)
    }

    private func screenPoint(_ e: TrackerOpponentEntryMarkerSeed) -> CGPoint {
        let scale = max(boardSize.width / Self.sourceSize.width, boardSize.height / Self.sourceSize.height)
        let offsetX = (boardSize.width - Self.sourceSize.width * scale) / 2
        let offsetY = (boardSize.height - Self.sourceSize.height * scale) / 2
        return CGPoint(x: CGFloat(e.x) * Self.sourceSize.width * scale + offsetX,
                       y: CGFloat(e.y) * Self.sourceSize.height * scale + offsetY)
    }

    private func marker(_ e: TrackerOpponentEntryMarkerSeed, kind: String) -> some View {
        let ring = Color(hex: 0x9FB6D7) // previous gray Firestone badge style
        return ZStack {
            Circle().fill(Color(hex: 0x07081F))
            Circle().stroke(ring, lineWidth: 2)
            Text("\(e.enteredRound)")
                .font(FSFont.ui(14, weight: .bold)).monospacedDigit()
                .foregroundStyle(ring)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 25, height: 25)
        .shadow(color: .black.opacity(0.55), radius: 2, x: 0, y: 1)
        .help("\(e.label ?? "Opponent card") — entered hand on personal turn \(e.enteredTurn) → Round \(e.enteredRound)")
    }
}
