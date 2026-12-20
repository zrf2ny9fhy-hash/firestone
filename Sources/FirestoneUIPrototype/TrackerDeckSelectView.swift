import SwiftUI

/// Plugin page for the Hearthstone ladder deck-select screen
/// (fixture: Standard · Legend · 4 deck choices · season wins 966/1000).
struct TrackerDeckSelectView: View {
    @EnvironmentObject private var refLib: ReferenceLibraryBackend
    let state: TrackerDeckSelectSeed
    let onPick: (TrackerDeckSelectChoiceSeed) -> Void
    @State private var selectedID: String

    init(state: TrackerDeckSelectSeed, onPick: @escaping (TrackerDeckSelectChoiceSeed) -> Void) {
        self.state = state; self.onPick = onPick
        _selectedID = State(initialValue: state.choices.first(where: { $0.isSelected })?.id ?? state.choices.first?.id ?? "")
    }

    private var selected: TrackerDeckSelectChoiceSeed? { state.choices.first { $0.id == selectedID } }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x30100E), Color(hex: 0x170B10), Color(hex: 0x0D0911)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("HEARTHSTONE · DECK SELECT").font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.accent)
                    Text("· \(state.mode) Ladder").font(FSFont.ui(12, weight: .semibold)).foregroundStyle(FS.textDim)
                    Spacer()
                    Label("RANK · \(state.rank.uppercased())", systemImage: "medal.fill")
                        .font(FSFont.ui(12, weight: .bold)).foregroundStyle(Color(hex: 0xF2C654))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color(hex: 0x2A1524), in: Capsule())
                        .overlay(Capsule().stroke(Color(hex: 0x8E6C2C), lineWidth: 1))
                }
                Text("Choose Your Deck").font(FSFont.ui(30, weight: .heavy)).foregroundStyle(FS.accent)
                Text("Hearthstone is at the ladder deck-select screen · the tracker recognises this pre-match state.")
                    .font(FSFont.ui(12)).foregroundStyle(FS.textDim)
                HStack(alignment: .top, spacing: 16) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(state.choices) { c in
                            Button { selectedID = c.id } label: { choiceTile(c) }.buttonStyle(.plain)
                        }
                    }.frame(maxWidth: 640)
                    selectedPanel.frame(maxWidth: .infinity, alignment: .topLeading)
                }
                Spacer(minLength: 0)
            }
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func choiceTile(_ c: TrackerDeckSelectChoiceSeed) -> some View {
        let isSelected = c.id == selectedID
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                if let crest = ClassCrestStore.image(c.heroClass) {
                    Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: 44, height: 44)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.name).font(FSFont.ui(15, weight: .bold)).foregroundStyle(.white)
                    Text(c.heroClass).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.textDim)
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(TrackerColors.blue)
                }
            }
            if let img = HeroPortraitStore.image(c.heroClass) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                    .frame(height: 84).frame(maxWidth: .infinity).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .padding(10)
        .background(Color(hex: 0x1B1017).opacity(isSelected ? 0.95 : 0.72), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(isSelected ? TrackerColors.blue : Color(hex: 0x6A4B27), lineWidth: isSelected ? 2 : 1))
        .shadow(color: isSelected ? TrackerColors.blue.opacity(0.45) : .clear, radius: 8)
    }

    private var selectedPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SELECTED DECK").font(FSFont.ui(11, weight: .bold)).foregroundStyle(FS.textDim)
            if let s = selected {
                Text(s.name).font(FSFont.ui(24, weight: .heavy)).foregroundStyle(.white)
                Text(s.heroClass).font(FSFont.ui(13, weight: .semibold)).foregroundStyle(TrackerColors.blue)
                if let img = HeroPortraitStore.image(s.heroClass) {
                    Image(nsImage: img).resizable().interpolation(.high).scaledToFit().frame(height: 150).frame(maxWidth: .infinity)
                }
                HStack(spacing: 5) {
                    ForEach(0..<(state.rankStars ?? 5), id: \.self) { _ in
                        Image(systemName: "star.fill").foregroundStyle(Color(hex: 0xF2C654)).font(.system(size: 12))
                    }
                    Text(state.rank).font(FSFont.ui(15, weight: .bold)).foregroundStyle(Color(hex: 0xF2C654))
                }
                if let w = state.seasonWins, let goal = state.seasonGoal, goal > 0 {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Season wins") .font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                        Text("\(w) / \(goal)").font(FSFont.ui(18, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.1))
                                Capsule().fill(TrackerColors.blue).frame(width: g.size.width * min(1, Double(w) / Double(goal)))
                            }
                        }.frame(height: 5)
                    }
                }
                Button { onPick(s) } label: {
                    Text("START · 开始").font(FSFont.ui(16, weight: .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(LinearGradient(colors: [Color(hex: 0x1D6FD1), Color(hex: 0x4D21A8)], startPoint: .leading, endPoint: .trailing), in: Capsule())
                        .overlay(Capsule().stroke(Color(hex: 0x8BD6FF), lineWidth: 1))
                        .shadow(color: .blue.opacity(0.6), radius: 10)
                }.buttonStyle(.plain)
            } else {
                Text("No deck recognised").foregroundStyle(FS.textDim)
            }
            Text("Selecting a deck will read its decklist, recognise mode + rank, then open the mulligan screen.")
                .font(FSFont.ui(10)).foregroundStyle(FS.textDim)
        }
        .padding(14)
        .background(Color(hex: 0x130C12).opacity(0.9), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: 0x6A4B27), lineWidth: 1))
    }
}
