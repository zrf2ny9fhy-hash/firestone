import SwiftUI

struct CollectionCardsView: View {
    @EnvironmentObject private var backend: CollectionCardsBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        if let card = backend.selectedCard { detail(card) }
        else if let set = backend.selectedSet { setDetail(set) }
        else { setIndex }
    }

    // MARK: Set index

    private var setIndex: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                FSFilterMenu(selection: $backend.filter, options: backend.filterOptions, width: 130)
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("Search card...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }.padding(.horizontal, 10).frame(width: 220, height: 30)
                    .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                Spacer()
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 9), spacing: 8) {
                        ForEach(backend.filteredSets) { set in setTile(set) }
                    }
                    if backend.filteredSets.isEmpty { Text("No sets match this search.").foregroundStyle(FS.textDim).padding(.top, 60) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func setTile(_ set: CollectionSetSummary) -> some View {
        Button { backend.openSet(set) } label: {
            ZStack(alignment: .bottom) {
                VStack(spacing: 3) {
                    Spacer(minLength: 3)
                    Image(systemName: set.symbol).font(.system(size: 25)).foregroundStyle(FS.accent.opacity(0.9))
                    Text(set.title).font(FSFont.ui(11, weight: .semibold)).foregroundStyle(FS.accent).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                    if set.isMini { Text("Mini-Set").font(FSFont.ui(9)).foregroundStyle(FS.textDim) }
                    Spacer(minLength: 4)
                    Text(verbatim: "\(set.owned)/\(set.total)").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.textBright)
                    Text(verbatim: "\(set.goldOwned)/\(set.goldTotal)").font(FSFont.ui(11)).monospacedDigit().foregroundStyle(FS.textDim)
                    Spacer().frame(height: 5)
                }
                .padding(.horizontal, 5)
                .frame(maxWidth: .infinity, minHeight: 145)
                .background(LinearGradient(colors: [Color(hex: 0x3c2438), Color(hex: 0x2c1c30)], startPoint: .top, endPoint: .bottom))
                .overlay(Rectangle().stroke(FS.line.opacity(0.55), lineWidth: 1))
                if set.complete {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(FS.accent).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(4)
                }
            }
        }.buttonStyle(.plain)
    }

    // MARK: Set detail

    private func setDetail(_ set: CollectionSetSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Button { backend.closeSet() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.left")
                    Image(systemName: set.symbol).foregroundStyle(FS.accent)
                    Text(set.title).font(FSFont.ui(24, weight: .medium)).foregroundStyle(FS.accent)
                }
            }.buttonStyle(.plain)
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.rarityFilter, options: backend.rarityOptions, width: 150)
                FSFilterMenu(selection: $backend.classFilter, options: backend.classOptions, width: 150)
                FSFilterMenu(selection: $backend.cardTypeFilter, options: backend.typeOptions, width: 110)
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("Search card...", text: $backend.setQuery).textFieldStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.textBright)
                }.padding(.horizontal, 10).frame(width: 220, height: 30)
                    .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                Spacer()
            }
.zIndex(100)
            if backend.selectedSetCards.isEmpty {
                Text("No card list has been authored for this mock set.").foregroundStyle(FS.textDim).padding(.top, 60)
                Spacer()
            } else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 14) {
                        ForEach(backend.selectedSetCards) { card in cardGridTile(card) }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }

    private func cardGridTile(_ card: CollectionCardItem) -> some View {
        Button { backend.openCard(card) } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topLeading) {
                    LinearGradient(colors: [Color(hex: 0x52405f), Color(hex: 0x33273d)], startPoint: .top, endPoint: .bottom)
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        Text(card.name).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.textBright).lineLimit(2).multilineTextAlignment(.center)
                        Text(card.description).font(FSFont.ui(10)).foregroundStyle(FS.text).lineLimit(3).multilineTextAlignment(.center)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 12).padding(.top, 20).padding(.bottom, 8)
                    Text(verbatim: "\(card.cost)").font(FSFont.ui(20, weight: .bold)).foregroundStyle(FS.textBright)
                        .frame(width: 36, height: 36).background(FS.background.opacity(0.75), in: Circle()).padding(4)
                    VStack {
                        Spacer()
                        HStack {
                            if let attack = card.attack, let health = card.health {
                                Text(verbatim: "\(attack)").font(FSFont.ui(17, weight: .bold)).foregroundStyle(FS.textBright)
                                Spacer()
                                Text(verbatim: "\(health)").font(FSFont.ui(17, weight: .bold)).foregroundStyle(FS.loss)
                            }
                        }.padding(.horizontal, 8).padding(.bottom, 5)
                    }
                }.frame(height: 195)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(FS.accent.opacity(0.6), lineWidth: 1))
                Text(verbatim: "x\(card.owned)").font(FSFont.ui(12)).foregroundStyle(FS.text)
            }
        }.buttonStyle(.plain)
    }

    // MARK: Card detail

    private func detail(_ card: CollectionCardItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { backend.closeCard() } label: {
                HStack(spacing: 7) { Image(systemName: "chevron.left"); Text(card.setName).font(FSFont.ui(22, weight: .medium)).foregroundStyle(FS.accent) }
            }.buttonStyle(.plain)
            HStack(alignment: .top, spacing: 50) {
                VStack(spacing: 6) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 7) {
                            Spacer(minLength: 0)
                            Text(card.name).font(FSFont.ui(22, weight: .semibold)).foregroundStyle(FS.textBright)
                            Text(card.description).font(FSFont.ui(15)).foregroundStyle(FS.text).multilineTextAlignment(.center).padding(.horizontal, 22)
                            Spacer(minLength: 0)
                        }.padding(.top, 36).padding(.bottom, 24).frame(width: 340, height: 380)
                            .background(LinearGradient(colors: [Color(hex: 0x52405f), Color(hex: 0x33273d)], startPoint: .top, endPoint: .bottom))
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                            .overlay(RoundedRectangle(cornerRadius: 22).stroke(FS.accent.opacity(0.7), lineWidth: 2))
                        Text(verbatim: "\(card.cost)").font(FSFont.ui(34, weight: .bold)).foregroundStyle(FS.textBright)
                            .frame(width: 52, height: 52).background(FS.background.opacity(0.85), in: Circle()).padding(8)
                    }
                    if let attack = card.attack, let health = card.health {
                        Text(verbatim: "\(attack)  /  \(health)").font(FSFont.ui(20, weight: .bold)).foregroundStyle(FS.accent)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(card.name).font(FSFont.ui(30, weight: .medium)).foregroundStyle(FS.accent)
                    Rectangle().fill(FS.line).frame(height: 1).frame(maxWidth: 520)
                    detailRow("Class:", card.playerClass)
                    detailRow("Type:", card.cardType)
                    detailRow("Set:", card.setName)
                    detailRow("Rarity:", card.rarity)
                    Text("Flavor Text:").font(FSFont.ui(15, weight: .semibold)).foregroundStyle(FS.accent).padding(.top, 10)
                    Text(card.flavor ?? "—").font(FSFont.ui(15)).foregroundStyle(FS.text)
                    Text("Sounds:").font(FSFont.ui(21, weight: .semibold)).foregroundStyle(FS.accent).padding(.top, 18)
                    Rectangle().fill(FS.line).frame(height: 1).frame(maxWidth: 520)
                    ForEach(["Play", "Attack", "Death"], id: \.self) { sound in
                        Button { store.flash("Playing \(card.name) — \(sound) (mock)") } label: {
                            HStack(spacing: 8) { Image(systemName: "speaker.wave.2.fill"); Text(sound) }.font(FSFont.ui(14)).foregroundStyle(FS.text)
                        }.buttonStyle(.plain).padding(.vertical, 1)
                    }
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 2)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 0) {
            Text(label).foregroundStyle(FS.accent).frame(width: 66, alignment: .leading)
            Text(value).foregroundStyle(FS.text)
        }.font(FSFont.ui(15))
    }
}
