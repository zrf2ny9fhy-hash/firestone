import SwiftUI

struct ConstructedDeckbuilderView: View {
    @EnvironmentObject private var backend: ConstructedDeckbuilderBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text("Build your Deck").font(.system(size: 25, weight: .semibold)).foregroundStyle(FS.textBright)
                Text(backend.heroClass).font(.system(size: 15)).foregroundStyle(FS.accent)
                Text("Runes  Frost   Frost   Unholy").font(.system(size: 12)).foregroundStyle(FS.textDim)
                Spacer()
                TextField("Deck name", text: $backend.deckName)
                    .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(FS.textBright)
                    .padding(.horizontal, 10).frame(width: 260, height: 32)
                    .background(FS.background.opacity(0.4), in: RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.6), lineWidth: 1))
            }

            HStack(alignment: .top, spacing: 18) {
                sidebar.frame(width: 240)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 190), spacing: 14)], spacing: 14) {
                        ForEach(backend.filteredCards) { card in
                            builderCardTile(card)
                        }
                    }
                    .padding(.bottom, 30)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Search card...", text: $backend.query)
                .textFieldStyle(.plain).font(.system(size: 14)).foregroundStyle(FS.textBright)
                .padding(.horizontal, 10).frame(height: 31)
                .background(FS.background.opacity(0.4), in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(FS.accent.opacity(0.65), lineWidth: 1))

            Text("Selected cards  \(backend.totalCount) / \(backend.maxDeckSize)")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(FS.accent)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(backend.selectedCards, id: \.card.id) { entry in
                        HStack(spacing: 6) {
                            Text("\(entry.card.cost)").font(.system(size: 12, weight: .bold)).monospacedDigit()
                                .foregroundStyle(FS.accent).frame(width: 22, alignment: .trailing)
                            Text(entry.card.name).font(.system(size: 12)).foregroundStyle(FS.textBright).lineLimit(1)
                            Spacer(minLength: 4)
                            Text("×\(entry.count)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(FS.accent)
                            Button { backend.remove(entry.card) } label: {
                                Image(systemName: "minus.circle").foregroundStyle(FS.loss).font(.system(size: 13))
                            }.buttonStyle(.plain).help("Remove one")
                        }
                        .padding(.horizontal, 7).frame(height: 26)
                        .background(FS.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 2))
                    }
                }
            }
            .frame(maxHeight: 380)

            HStack(spacing: 8) {
                Button("Save deck") { backend.save() }.buttonStyle(.borderedProminent).tint(FS.accentDeep).controlSize(.small)
                Button("Clear") { backend.clear() }.buttonStyle(.bordered).controlSize(.small)
                Spacer()
            }
            if let message = backend.savedMessage {
                Text(message).font(.system(size: 11)).foregroundStyle(FS.win)
            }
            if backend.totalCount >= backend.maxDeckSize {
                Text("30-card limit reached").font(.system(size: 11)).foregroundStyle(FS.accent)
            }
        }
    }

    private func builderCardTile(_ card: BuilderCard) -> some View {
        let count = backend.count(of: card)
        let atLimit = count >= card.maxCopies
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(card.cost)").font(.system(size: 16, weight: .bold)).monospacedDigit()
                    .foregroundStyle(FS.background).frame(width: 26, height: 26)
                    .background(FS.accent, in: RoundedRectangle(cornerRadius: 5))
                Text(card.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(FS.accent).lineLimit(1).minimumScaleFactor(0.62)
                Spacer(minLength: 0)
            }
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [Color(hex: 0x34485e), FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(height: 62)
                .overlay(Image(systemName: card.type == "Spell" ? "sparkles" : (card.type == "Weapon" ? "shield.fill" : "person.fill"))
                    .font(.system(size: 26)).foregroundStyle(FS.accent.opacity(0.8)))
            Text(card.text).font(.system(size: 11)).foregroundStyle(FS.text).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Text(card.type).font(.system(size: 10)).foregroundStyle(FS.textDim)
                Spacer()
                Text(count == 0 ? "Click to add" : "Selected \(count) / \(card.maxCopies)")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(atLimit ? FS.textDim : FS.accent)
            }
        }
        .padding(9)
        .background(FS.surface.opacity(0.42), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(atLimit ? FS.line.opacity(0.8) : FS.accent.opacity(0.55), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { backend.add(card) }
        .contextMenu {
            Button("Add one") { backend.add(card) }
            Button("Remove one") { backend.remove(card) }
        }
        .help(count < card.maxCopies ? "Click to add card" : "Copy limit reached")
    }
}
