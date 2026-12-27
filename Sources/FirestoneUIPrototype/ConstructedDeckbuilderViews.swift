import AppKit
import SwiftUI

struct ConstructedDeckbuilderView: View {
    @EnvironmentObject private var backend: ConstructedDeckbuilderBackend
    @EnvironmentObject private var library: ReferenceLibraryBackend
    @State private var importing = false
    @State private var detailCard: RefCard?
    @State private var leftHoverCard: RefCard?
    @State private var pinnedHoverName: String?
    @State private var step = 0
    @State private var chosenMode = "Standard"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if step == 0 { modeSelection }
            else if step == 1 { classSelection }
            else {
            header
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
                            }.padding(.leading, 4).padding(.top, leftHoverPreviewTop).allowsHitTesting(false).transition(.opacity).shadow(radius: 20)
                        }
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
            if let i = CommandLine.arguments.firstIndex(of: "--hover-deck-card"), CommandLine.arguments.indices.contains(i + 1) {
                pinnedHoverName = CommandLine.arguments[i + 1]
                leftHoverCard = library.card(named: CommandLine.arguments[i + 1])
            }
            if let i = CommandLine.arguments.firstIndex(of: "--deckbuilder-query"), CommandLine.arguments.indices.contains(i + 1) {
                backend.query = CommandLine.arguments[i + 1]
            }
        }
        .onChange(of: library.dataGeneration) { _ in
            backend.updateCardPool(with: library.cards)
        }
        .sheet(isPresented: $importing) { PartnerDeckSheet() }
        .sheet(item: $detailCard) { MetaCardDetailSheet(card: $0) }
    }

    private func modeIcon(_ name: String) -> NSImage? {
        for root in FSResources.roots {
            if let im = NSImage(contentsOf: root.appendingPathComponent("ModeIcons/\(name).png")) { return im }
        }
        return nil
    }

    private var modeSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("选择模式").font(FSFont.ui(24, weight: .medium)).foregroundStyle(FS.accent)
                Text("或").font(FSFont.ui(18)).foregroundStyle(FS.textDim)
                Button { importing = true } label: {
                    Label("导入套牌", systemImage:"square.and.arrow.down")
                        .font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.accent)
                }.buttonStyle(.plain)
            }.padding(.top, 8)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                modeChoice(title: "标准模式", icon: "Mode_Standard_Scarab", value: "Standard").frame(maxWidth: .infinity)
                modeChoice(title: "狂野模式", icon: "Mode_Wild", value: "Wild").frame(maxWidth: .infinity)
            }.padding(.horizontal, 80).frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func modeChoice(title: String, icon: String, value: String) -> some View {
        Button { chosenMode = value; step = 1 } label: {
            VStack(spacing: 26) {
                if let im = modeIcon(icon) {
                    Image(nsImage: im).resizable().interpolation(.high).scaledToFit().frame(width: 230, height: 230)
                } else {
                    Image(systemName: "shield.fill").font(.system(size: 120)).foregroundStyle(FS.accent)
                }
                Text(title).font(FSFont.ui(22, weight: .medium)).foregroundStyle(FS.tabInactive)
            }
        }.buttonStyle(.plain)
    }

    private static let classRows: [[(String, String)]] = [
        [("Death Knight", "死亡骑士"), ("Demon Hunter", "恶魔猎手"), ("Druid", "德鲁伊"), ("Hunter", "猎人")],
        [("Mage", "法师"), ("Paladin", "圣骑士"), ("Priest", "牧师")],
        [("Rogue", "潜行者"), ("Shaman", "萨满祭司"), ("Warlock", "术士"), ("Warrior", "战士")]
    ]

    private var classSelection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("选择职业").font(FSFont.ui(24, weight: .medium)).foregroundStyle(FS.accent)
                Button { step = 0 } label: {
                    if let im = modeIcon(chosenMode == "Standard" ? "Mode_Standard_Scarab" : "Mode_Wild") {
                        Image(nsImage: im).resizable().interpolation(.high).scaledToFit().frame(width: 30, height: 30)
                    }
                }.buttonStyle(.plain)
            }.padding(.top, 8)
            Spacer(minLength: 0)
            VStack(spacing: 30) {
                ForEach(0..<Self.classRows.count, id: \.self) { r in
                    HStack(spacing: 56) {
                        ForEach(Self.classRows[r], id: \.0) { item in
                            Button { backend.selectHeroClass(item.0); step = 2 } label: {
                                VStack(spacing: 12) {
                                    if let im = ClassCrestStore.image(item.0) {
                                        Image(nsImage: im).resizable().interpolation(.high).scaledToFit().frame(width: 134, height: 134)
                                    }
                                    Text(item.1).font(FSFont.ui(19)).foregroundStyle(FS.tabInactive)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 9) {
            Button { step = 1 } label: {
                HStack(spacing: 8) {
                    Text("构筑套牌").font(FSFont.ui(27, weight: .bold)).foregroundStyle(FS.textBright)
                    if let crest = ClassCrestStore.image(backend.heroClass) {
                        Image(nsImage: crest).resizable().interpolation(.high).scaledToFit().frame(width: 34, height: 34)
                    }
                }
            }.buttonStyle(.plain)
            if backend.heroClass == "Death Knight" {
                Text("DK runes").font(FSFont.ui(15)).foregroundStyle(FS.text)
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in runeSlot(index) }
                }
            }
            Spacer()
            TextField("Unnamed deck", text: $backend.deckName)
                .textFieldStyle(.plain).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.textBright)
                .multilineTextAlignment(.center).padding(.horizontal, 12).frame(width: 300, height: 38)
                .background(FS.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line, lineWidth: 1))
        }
.zIndex(100)
        .zIndex(1000)
    }

    private func runeSlot(_ index: Int) -> some View {
        let name = backend.displayRunes[index]
        let artName = name.isEmpty ? "empty" : name
        return Group {
            if let art = RuneIconStore.image(artName) {
                Image(nsImage: art).resizable().interpolation(.high).scaledToFit().frame(width: 30, height: 30)
            } else {
                Text(name.isEmpty ? "·" : String(name.prefix(1))).font(FSFont.ui(13, weight: .bold)).foregroundStyle(FS.accent)
                    .frame(width: 30, height: 30).background(FS.surfaceRaised, in: RoundedRectangle(cornerRadius: 4))
            }
        }.help(name.isEmpty ? "Empty rune slot — runes auto-update as you add Death Knight cards" : "\(name) rune requirement from your current deck")
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            Text("Card pool \(backend.availableCount) of \(backend.cardPool.count)").font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.accent)
            if backend.heroClass == "Death Knight" {
                Text("· Runes \(backend.runes.isEmpty ? "—" : backend.runes.joined(separator: " / "))").font(FSFont.ui(11)).foregroundStyle(FS.textDim).lineLimit(1)
            }
            Spacer(minLength: 4)
            FSFilterMenu(selection: $backend.format, options: backend.formatOptions, width: 88)
            FSFilterMenu(selection: $backend.tribeFilter, options: backend.tribeOptions, width: 112)
            FSFilterMenu(selection: $backend.costFilter, options: backend.costOptions, width: 92)
        }
.zIndex(100)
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
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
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
            Text("Pool: \(library.data?.meta.source ?? "@firestone-hs/reference-data") · Standard \(library.data?.meta.counts?["standard"] ?? 0) / Wild \(library.data?.meta.counts?["cards"] ?? 0) · card faces HearthstoneJSON · row art Firestone tiles")
                .font(FSFont.ui(9)).foregroundStyle(FS.textDim).padding(.top, 3)
        }
    }


    private var selectedListHeight: CGFloat {
        let count = backend.selectedCards.count
        guard count > 0 else { return 0 }
        return min(CGFloat(count) * 38 + 8, 624)
    }


    private var leftHoverPreviewTop: CGFloat {
        guard let leftHoverCard, let index = backend.selectedCards.firstIndex(where: { $0.card.id == leftHoverCard.id }) else { return 0 }
        let rowCenterY: CGFloat = 44 + CGFloat(index) * 38 + 18
        let previewHeight: CGFloat = 300 * 776 / 512 + 22
        return rowCenterY - previewHeight / 2
    }

    private func selectedRow(_ card: RefCard, count: Int) -> some View {
        FirestoneDeckCardRow(artID: FirestoneDeckArt.cardID(for: card.name, in: library),
                             cost: card.cost ?? 0, name: card.name, count: count,
                             isLegendary: card.rarity == "Legendary", rarity: card.rarity, height: 36,
                             highlighted: leftHoverCard?.id == card.id)
            .contentShape(Rectangle())
            .onTapGesture {
                leftHoverCard = nil
                backend.remove(card)
            }
            .onHover { inside in
                if inside { leftHoverCard = card }
                else if pinnedHoverName == nil && leftHoverCard?.id == card.id { leftHoverCard = nil }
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
                } else if count > 1 {
                    Text("\(count)").font(FSFont.ui(13, weight: .bold)).foregroundStyle(FS.background).padding(.horizontal, 6).padding(.vertical, 2)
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
