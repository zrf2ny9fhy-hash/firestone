import SwiftUI

/// Opponent card "entered hand round" markers, anchored to the replay board image.
/// Hand cards: top-left corner. Board minions: top-center border.
/// Anchors are normalized to the original 1315×700 background and transformed with
/// the same scaledToFill math the board background uses, so they stay attached.
struct TrackerOpponentEntryMarkers: View {
    let entries: TrackerOpponentEntryTurnsSeed
    let playerEntries: TrackerOpponentEntryTurnsSeed?
    let boardSize: CGSize

    private static let sourceSize = CGSize(width: 1315, height: 700)

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(entries.hand) { e in
                marker(e, kind: "hand", isPlayer: false)
                    .position(screenPoint(e))
            }
            ForEach(entries.board) { e in
                marker(e, kind: "board", isPlayer: false)
                    .position(screenPoint(e))
            }
            if let playerEntries {
                ForEach(playerEntries.hand) { e in
                    marker(e, kind: "hand", isPlayer: true)
                        .position(screenPoint(e))
                }
                ForEach(playerEntries.board) { e in
                    marker(e, kind: "board", isPlayer: true)
                        .position(screenPoint(e))
                }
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

    private func marker(_ e: TrackerOpponentEntryMarkerSeed, kind: String, isPlayer: Bool) -> some View {
        let ring = isPlayer ? Color(hex: 0x8CE89B) : Color(hex: 0xFF8B8B)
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
