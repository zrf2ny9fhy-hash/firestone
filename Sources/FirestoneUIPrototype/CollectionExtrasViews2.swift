import SwiftUI

struct CollectionPortraitsView: View {
    @EnvironmentObject private var backend: CollectionExtrasBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.portraitSource, options: backend.portraitSourceOptions, width: 100)
                FSFilterMenu(selection: $backend.portraitMode, options: backend.portraitModeOptions, width: 130)
                Spacer()
                Text(verbatim: "146/379").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.text)
                ZStack(alignment: .leading) {
                    Rectangle().fill(FS.line.opacity(0.5)).frame(width: 120, height: 5)
                    Rectangle().fill(FS.accent).frame(width: 120 * 146 / 379, height: 5)
                }
            }
.zIndex(100)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(backend.portraitGroups) { group in
                            Text(group.title).font(FSFont.ui(18, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 14), spacing: 4) {
                                ForEach(group.items) { item in portraitTile(item) }
                            }
                        }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func portraitTile(_ item: CollectionPortraitItem) -> some View {
        Button { store.flash("\(item.name) — \(item.heroClass) portrait") } label: {
            VStack(spacing: 2) {
                ZStack(alignment: .bottom) {
                    UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 24)
                        .fill(LinearGradient(colors: [Color(hue: 0.75 + Double(abs(item.id.hashValue) % 20) / 100.0, saturation: 0.55, brightness: 0.50), FS.surface],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: 54)
                        .overlay(Image(systemName: heroSymbol(item.heroClass)).font(.system(size: 16)).foregroundStyle(FS.accent.opacity(0.65)), alignment: .center)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.accent.opacity(0.55), lineWidth: 1))
                    Text(item.name).font(FSFont.ui(7)).foregroundStyle(FS.textBright).lineLimit(1).minimumScaleFactor(0.65)
                        .padding(.horizontal, 2).padding(.bottom, 1)
                }
            }
        }.buttonStyle(.plain).help(item.name)
    }

    private func heroSymbol(_ heroClass: String) -> String {
        switch heroClass {
        case "death-knight": return "snowflake"
        case "demon-hunter": return "flame.fill"
        default: return "leaf.fill"
        }
    }
}

struct CollectionPacksView: View {
    @EnvironmentObject private var backend: CollectionExtrasBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text(verbatim: "All-time packs (4171)").font(FSFont.ui(19, weight: .medium)).foregroundStyle(FS.textBright)
                    Spacer()
                    Toggle("Only show main packs", isOn: $backend.packOnlyMainPacks).toggleStyle(.switch).controlSize(.small)
                        .tint(FS.lineStrong).font(FSFont.ui(13)).foregroundStyle(FS.text)
                }
                if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                else {
                    FSPageScroll {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(backend.packGroups, id: \.subtitle) { group in
                                Text(group.title).font(FSFont.ui(17, weight: .medium)).foregroundStyle(FS.accent).padding(.top, 8)
                                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 10), spacing: 9) {
                                    ForEach(group.items) { pack in packTile(pack) }
                                }
                            }
                        }.padding(.bottom, 24)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.top, 2)
            if let pack = backend.pityPack { pityPopover(pack) }
        }
        .task { await backend.loadIfNeeded() }
    }

    private func packTile(_ pack: CollectionPackItem) -> some View {
        Button { backend.pityPack = pack } label: {
            VStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: [Color(hue: pack.tint, saturation: 0.68, brightness: 0.65), Color(hue: pack.tint, saturation: 0.55, brightness: 0.28)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 74)
                    .overlay(Image(systemName: pack.symbol).font(.system(size: 24)).foregroundStyle(FS.accent.opacity(0.75)))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(FS.accent.opacity(0.55), lineWidth: 1))
                Text(verbatim: "\(pack.count)").font(FSFont.ui(12)).monospacedDigit().foregroundStyle(FS.text)
            }
        }.buttonStyle(.plain).help(pack.name)
    }

    private func pityPopover(_ pack: CollectionPackItem) -> some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: "You received \(pack.id == "p10" ? 172 : pack.count) \(pack.name) packs\nsince you started playing Hearthstone")
                    .font(FSFont.ui(17)).foregroundStyle(FS.textBright).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                HStack {
                    Image(systemName: "clock").foregroundStyle(FS.accent)
                    Text("Next guaranteed").font(FSFont.ui(13)).foregroundStyle(FS.text)
                    Spacer()
                }
                HStack(spacing: 8) {
                    Image(systemName: "diamond.fill").font(.system(size: 10)).foregroundStyle(Color(hex: 0xb965ff))
                    Text("In 7 packs").font(FSFont.ui(13)).foregroundStyle(FS.text)
                    Spacer()
                    Rectangle().fill(Color(hex: 0xb965ff)).frame(width: 84, height: 3)
                }
                HStack(spacing: 8) {
                    Image(systemName: "diamond.fill").font(.system(size: 10)).foregroundStyle(FS.accent)
                    Text("In 35 packs").font(FSFont.ui(13)).foregroundStyle(FS.text)
                    Spacer()
                    Rectangle().fill(FS.accent).frame(width: 49, height: 3)
                }
                Button("Reset timers") { backend.pityPack = nil; store.flash("Pity timers reset (mock)") }
                    .buttonStyle(.bordered).tint(FS.lineStrong).frame(maxWidth: .infinity)
                Button("Close") { backend.pityPack = nil }.buttonStyle(.plain).font(FSFont.ui(12)).foregroundStyle(FS.textDim).frame(maxWidth: .infinity)
            }
            .padding(24).frame(width: 500)
            .background(Color(hex: 0x32152e))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(FS.accent.opacity(0.8), lineWidth: 1.5))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}
