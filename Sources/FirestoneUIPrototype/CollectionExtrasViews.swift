import SwiftUI

struct CollectionCardBacksView: View {
    @EnvironmentObject private var backend: CollectionExtrasBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                FSFilterMenu(selection: $backend.cardBackFilter, options: backend.cardBackFilterOptions, width: 120)
                Spacer()
                Text(verbatim: "\(backend.cardBackOwned)/\(backend.cardBackTotal)").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.text)
                ZStack(alignment: .leading) {
                    Rectangle().fill(FS.line.opacity(0.5)).frame(width: 110, height: 5)
                    Rectangle().fill(FS.accent).frame(width: 110 * Double(backend.cardBackOwned) / Double(backend.cardBackTotal), height: 5)
                }
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 19), spacing: 4) {
                        ForEach(0..<backend.cardBackCount, id: \.self) { index in cardBack(index) }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func cardBack(_ index: Int) -> some View {
        let hue = Double(index % 29) / 29.0
        let hue2 = Double((index * 7 + 3) % 29) / 29.0
        let owned = index < backend.cardBackOwned
        return RoundedRectangle(cornerRadius: 5)
            .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.62, brightness: owned ? 0.55 : 0.28),
                                          Color(hue: hue2, saturation: 0.58, brightness: owned ? 0.35 : 0.18)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(height: 60)
            .overlay(
                ZStack {
                    Circle().stroke(FS.accent.opacity(owned ? 0.85 : 0.25), lineWidth: 2).frame(width: 27, height: 27)
                    Image(systemName: index % 3 == 0 ? "sparkle" : (index % 3 == 1 ? "diamond.fill" : "hexagon.fill"))
                        .font(.system(size: 11)).foregroundStyle(FS.accent.opacity(owned ? 0.9 : 0.35))
                }
            )
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(FS.line.opacity(0.8), lineWidth: 1))
            .opacity(owned ? 1 : 0.5)
    }
}

struct CollectionCoinsView: View {
    @EnvironmentObject private var backend: CollectionExtrasBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                FSFilterMenu(selection: $backend.coinFilter, options: backend.coinFilterOptions, width: 120)
                Spacer()
                Text(verbatim: "\(backend.coinOwned)/\(backend.coinTotal)").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.text)
                ZStack(alignment: .leading) {
                    Rectangle().fill(FS.line.opacity(0.5)).frame(width: 120, height: 5)
                    Rectangle().fill(FS.accent).frame(width: 120 * Double(backend.coinOwned) / Double(backend.coinTotal), height: 5)
                }
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 6), spacing: 14) {
                        ForEach(backend.coins) { coin in coinCard(coin) }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func coinCard(_ coin: CollectionCoinItem) -> some View {
        Button { store.flash("\(coin.name) — coin \(coin.id + 1) preview") } label: {
            ZStack(alignment: .topLeading) {
                VStack(spacing: 5) {
                    Spacer(minLength: 0)
                    Text(coin.name).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.textBright)
                    Text(coin.description).font(FSFont.ui(10)).foregroundStyle(FS.text).multilineTextAlignment(.center).padding(.horizontal, 14)
                    Spacer(minLength: 0)
                }.padding(.top, 26).padding(.bottom, 14).frame(maxWidth: .infinity, minHeight: 182)
                    .background(LinearGradient(colors: [Color(hue: Double(coin.id % 12) / 12.0, saturation: 0.55, brightness: 0.48), FS.surface],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(FS.accent.opacity(0.65), lineWidth: 1.5))
                Text(verbatim: "0").font(FSFont.ui(17, weight: .bold)).foregroundStyle(FS.textBright)
                    .frame(width: 30, height: 30).background(FS.background.opacity(0.8), in: Circle()).padding(5)
            }
        }.buttonStyle(.plain)
    }
}
