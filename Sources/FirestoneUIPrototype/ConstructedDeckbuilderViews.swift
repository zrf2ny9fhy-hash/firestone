import AppKit
import SwiftUI

struct ConstructedDeckbuilderView: View {
    @EnvironmentObject private var backend: ConstructedDeckbuilderBackend
    @EnvironmentObject private var library: ReferenceLibraryBackend
    @State private var detailCard: RefCard?
    @State private var leftHoverCard: RefCard?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let message = backend.runeMessage { Text(message).font(FSFont.ui(11)).foregroundStyle(FS.loss) }
            if library.data == nil {
                ProgressView("Loading all Standard and Wild cards…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = library.errorMessage {
                Text(err).foregroundStyle(FS.loss).padding(.top, 40)
            } else {
                HStack(alignment: .top, spacing: 18) {
                    sidebar.frame(width: 300)
                    ZStack(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 5) {
                            toolbar
                            FSPageScroll {
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 16) {
                                    ForEach(backend.filteredCards) { card in builderCardTile(card) }
                                }.padding(.bottom, 30)
                                if backend.filteredCards.isEmpty { Text("No cards match these filters.").foregroundStyle(FS.textDim).padding(.top, 40) }
                            }
                        }
                        if let leftHoverCard {
                            HStack(spacing: 6) {
                                VStack(alignment: .center, spacing: 4) {
                                    HearthstoneCardRender(cardID: leftHoverCard.id, size: "512x").frame(width: 300)
                                    Text(leftHoverCard.name).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.accent)
                                }
                                Spacer()
                            }.padding(.leading, 90).padding(.top, 36).allowsHitTesting(false).transition(.opacity).shadow(radius: 20)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task {
            await library.loadIfNeeded()
            backend.configure(with: library.cards)
            if let i = CommandLine.arguments.firstIndex(of: "--hero-class"), CommandLine.arguments.indices.contains(i + 1) {
                backend.selectHeroClass(CommandLine.arguments[i + 1])
            }
        }
        .sheet(item: $detailCard) { MetaCardDetailSheet(card: $0) }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 9) {
            Text("Build your Deck").font(FSFont.ui(27, weight: .bold)).foregroundStyle(FS.textBright)
            if let crest = ClassCrestStore.image(backend.heroClass) {
                Image(nsImage: crest).resizable().scaledToFit().frame(width: 35, height: 35)
            }
            FSFilterMenu(selection: Binding(get: { backend.heroClass }, set: { backend.selectHeroClass($0) }), options: backend.heroClassOptions, width: 135)
            if backend.heroClass == "Death Knight" {
                Text("DK runes").font(FSFont.ui(15)).foregroundStyle(FS.text)
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in runeButton(index) }
                }
            }
            Spacer()
            TextField("Unnamed deck", text: $backend.deckName)
                .textFieldStyle(.plain).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.textBright)
                .multilineTextAlignment(.center).padding(.horizontal, 12).frame(width: 300, height: 38)
                .background(FS.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line, lineWidth: 1))
        }
        .zIndex(1000)
    }

    private func runeButton(_ index: Int) -> some View {
        let name = backend.runes[index]
        return Button { backend.cycleRune(at: index) } label: {
            Group {
                if let art = RuneIconStore.image(name) {
                    Image(nsImage: art).resizable().interpolation(.high).scaledToFit().frame(width: 30, height: 30)
                } else {
                    Text(String(name.prefix(1))).font(FSFont.ui(13, weight: .bold)).foregroundStyle(FS.accent)
                        .frame(width: 30, height: 30).background(FS.surfaceRaised, in: RoundedRectangle(cornerRadius: 4))
                }
            }
        }.buttonStyle(.plain).help("\(name) rune — click to cycle Blood / Frost / Unholy")
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            Text("Card pool \(backend.availableCount) of \(backend.cardPool.count)").font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.accent)
            if backend.heroClass == "Death Knight" {
                Text("· Runes \(backend.runes.joined(separator: " / "))").font(FSFont.ui(11)).foregroundStyle(FS.textDim).lineLimit(1)
            }
            Spacer(minLength: 4)
            FSFilterMenu(selection: $backend.format, options: backend.formatOptions, width: 88)
            FSFilterMenu(selection: $backend.tribeFilter, options: backend.tribeOptions, width: 112)
            FSFilterMenu(selection: $backend.costFilter, options: backend.costOptions, width: 92)
        }
        .zIndex(1000)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(FS.textBright)
                TextField("Search card...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(14)).foregroundStyle(FS.textBright)
            }
            .padding(.horizontal, 9).frame(height: 33)
            .background(FS.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.35), lineWidth: 1))

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(backend.selectedCards, id: \.card.id) { entry in
                        selectedRow(entry.card, count: entry.count)
                    }
                }
            }
            .frame(height: selectedListHeight)
            .animation(.easeOut(duration: 0.16), value: backend.totalCount)

            Text("Ongoing (\(backend.totalCount) / \(backend.maxDeckSize))")
                .font(FSFont.ui(16, weight: .medium)).italic().foregroundStyle(FS.tabInactive).frame(maxWidth: .infinity).padding(.top, 6)
                .contextMenu {
                    Button("Save deck") { backend.save() }
                    Button("Clear deck") { backend.clear() }
                }

            if let message = backend.savedMessage {
                Text(message).font(FSFont.ui(11)).foregroundStyle(FS.win)
            }
            if backend.totalCount >= backend.maxDeckSize {
                Text("30-card limit reached").font(FSFont.ui(11)).foregroundStyle(FS.accent)
            }
            Text("Pool: Firestone reference-data 3.0.167 · Standard 1,420 / Wild 6,008 · card faces HearthstoneJSON · row art Firestone tiles")
                .font(FSFont.ui(9)).foregroundStyle(FS.textDim).padding(.top, 3)
        }
    }


    private var selectedListHeight: CGFloat {
        let count = backend.selectedCards.count
        guard count > 0 else { return 0 }
        return min(CGFloat(count) * 38 + 2, 620)
    }

    private func selectedRow(_ card: RefCard, count: Int) -> some View {
        ZStack(alignment: .leading) {
            DeckbuilderTileBanner(cardID: card.id).frame(maxWidth: .infinity, alignment: .trailing).frame(height: 36).clipped()
            LinearGradient(colors: [FS.background.opacity(0.96), FS.background.opacity(0.55), FS.background.opacity(0.05)], startPoint: .leading, endPoint: .trailing)
            HStack(spacing: 0) {
                Text("\(card.cost ?? 0)").font(FSFont.ui(16, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                    .frame(width: 30, height: 34).background(card.cost == 0 ? FS.accent : Color(hex: 0x4c78a8))
                Text(card.name).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1).padding(.leading, 8)
                Spacer(minLength: 4)
                if card.rarity == "Legendary" {
                    Image(systemName: "star.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(FS.accent).frame(width: 22, height: 22)
                } else {
                    Text("×\(count)").font(FSFont.ui(14, weight: .bold)).monospacedDigit().foregroundStyle(FS.accent)
                }
            }.padding(.trailing, 5)
        }
        .frame(height: 36).clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.line.opacity(0.6), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture {
            leftHoverCard = nil
            backend.remove(card)
        }
        .onHover { inside in
            if inside { leftHoverCard = card }
            else if leftHoverCard?.id == card.id { leftHoverCard = nil }
        }
        .contextMenu { Button("View card details") { detailCard = card } }
        .help("Click to remove one · hover to preview")
    }

    private func builderCardTile(_ card: RefCard) -> some View {
        let count = backend.count(of: card)
        let maxCopies = backend.maxCopies(of: card)
        let atLimit = count >= maxCopies
        return ZStack(alignment: .topTrailing) {
            HearthstoneCardRender(cardID: card.id)
                .opacity(atLimit ? 1.0 : 0.86)
            if count > 0 {
                if card.rarity == "Legendary" {
                    Image(systemName: "star.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(FS.background)
                        .frame(width: 24, height: 22).background(FS.accent, in: Capsule()).padding(4)
                } else {
                    Text("×\(count)").font(FSFont.ui(13, weight: .bold)).foregroundStyle(FS.background).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(FS.accent, in: Capsule()).padding(4)
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(count > 0 ? FS.accent : FS.line.opacity(0.45), lineWidth: count > 0 ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { backend.add(card) }
        .contextMenu {
            Button("Add one") { backend.add(card) }
            Button("Remove one") { backend.remove(card) }
            Divider()
            Button("View card details") { detailCard = card }
        }
    }
}
