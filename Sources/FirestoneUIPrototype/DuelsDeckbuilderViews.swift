import SwiftUI

struct DuelsDeckbuilderView: View {
    @EnvironmentObject private var backend: DuelsDeckbuilderBackend

    var body: some View {
        FSPageScroll {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Text("Build your Deck").font(FSFont.ui(22, weight: .medium)).foregroundStyle(FS.textBright)
                    HStack(spacing: 5) {
                        ForEach(["mage", "druid", "hunter"], id: \.self) { name in
                            Image(nsImage: HeroPortraitStore.image(name) ?? NSImage()).resizable().scaledToFit().frame(width: 28, height: 28)
                        }
                    }
                    TextField("Unnamed deck", text: $backend.deckName).textFieldStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
                        .multilineTextAlignment(.center).frame(width: 300, height: 34)
                        .background(FS.background.opacity(0.4)).overlay(Rectangle().stroke(FS.line, lineWidth: 1))
                    Spacer()
                    Toggle("Show buckets", isOn: $backend.showBuckets).toggleStyle(.switch).controlSize(.small).tint(FS.lineStrong)
                        .font(FSFont.ui(13)).foregroundStyle(FS.text)
                    Image(systemName: "questionmark.circle").foregroundStyle(FS.textDim)
                }
                HStack(alignment: .top, spacing: 14) {
                    builderSidebar.frame(width: 205)
                    VStack(alignment: .leading, spacing: 8) {
                        if backend.isLoading { ProgressView() } else { cardGrid }
                    }
                    if backend.showBuckets { bucketSidebar.frame(width: 225) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private var builderSidebar: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                TextField("Search card...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.textBright)
            }.padding(.horizontal, 8).frame(width: 205, height: 30)
                .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
            VStack(spacing: 2) {
                ForEach(backend.selectedCards) { card in
                    Button { backend.toggle(card) } label: {
                        HStack(spacing: 6) {
                            Text(verbatim: "\(card.cost)").font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.textBright).frame(width: 30, height: 30).background(FS.surfaceRaised)
                            Text(card.name).font(FSFont.ui(12, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1)
                            Spacer()
                        }.frame(height: 30).background(FS.surface.opacity(0.35))
                    }.buttonStyle(.plain)
                }
                Text("Ongoing (\(backend.selectedIDs.count) / \(backend.maxCards))")
                    .font(FSFont.ui(14)).monospacedDigit().foregroundStyle(FS.textBright).padding(.top, 10)
            }
            Text("Click a card to add or remove. Max 15 cards.").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.top, 4)
        }
    }

    @ViewBuilder private var cardGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
            ForEach(backend.filteredCards) { card in
                Button { backend.toggle(card) } label: { cardTile(card) }.buttonStyle(.plain)
            }
        }
        if backend.filteredCards.isEmpty { Text("No cards match this search.").foregroundStyle(FS.textDim).padding(.top, 40) }
    }

    private func cardTile(_ card: DuelsBuilderCard) -> some View {
        let selected = backend.selectedIDs.contains(card.id)
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                Text(card.name).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.textBright).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .center)
                Text(card.description).font(FSFont.ui(8)).foregroundStyle(FS.text).lineLimit(2).multilineTextAlignment(.center)
                    .padding(.top, 2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7).padding(.top, 18).padding(.bottom, 6)
            .frame(maxWidth: .infinity, minHeight: 182)
            .background(LinearGradient(colors: [selected ? FS.lineStrong : Color(hex: 0x4c3a5c), FS.surface], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(selected ? FS.accent : FS.line, lineWidth: selected ? 2 : 1))
            ZStack {
                Circle().fill(selected ? FS.accent : FS.surfaceRaised).frame(width: 26, height: 26)
                Text(verbatim: "\(card.cost)").font(FSFont.ui(13, weight: .bold)).foregroundStyle(selected ? FS.background : FS.textBright)
            }.offset(x: 5, y: 5)
            if let attack = card.attack, let health = card.health {
                HStack {
                    Text(verbatim: "\(attack)").font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.accent)
                    Spacer()
                    Text(verbatim: "\(health)").font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.loss)
                }.padding(.horizontal, 7).padding(.bottom, 4).frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    private var bucketSidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(backend.buckets) { bucket in
                Text(bucket.title).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 5)
                ForEach(bucket.rows) { row in
                    HStack(spacing: 0) {
                        Text(verbatim: "\(row.cost)").font(FSFont.ui(12)).foregroundStyle(FS.textBright).frame(width: 24)
                        Text(row.name).font(FSFont.ui(12)).foregroundStyle(FS.textBright).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.percent).font(FSFont.ui(10)).monospacedDigit().foregroundStyle(FS.text)
                    }.frame(height: 25).background(FS.surface.opacity(0.28))
                }
            }
        }
    }
}
