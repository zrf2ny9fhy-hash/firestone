import AppKit
import SwiftUI

struct TavernBrawlMetaView: View {
    @EnvironmentObject private var backend: TavernBrawlMetaBackend
    @EnvironmentObject private var store: PrototypeStore
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 5)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(backend.startedLabel).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.text)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(Array(backend.entries.enumerated()), id: \.element.id) { index, entry in
                            card(entry, index: index)
                        }
                    }.padding(.bottom, 24)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 6)
        .task { await backend.loadIfNeeded() }
    }

    private func card(_ entry: TavernBrawlClassStat, index: Int) -> some View {
        Button { copy(entry) } label: {
            VStack(spacing: 12) {
                Group {
                    if let crest = ClassCrestStore.image(entry.heroClass) {
                        Image(nsImage: crest).resizable().interpolation(.high).scaledToFit()
                            .frame(width: 96, height: 96)
                    } else {
                        ZStack {
                            Circle().fill(LinearGradient(colors: [Color(hex: 0x6d5a7a), Color(hex: 0x2f2340)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 92, height: 92)
                            Image(systemName: entry.symbol).font(.system(size: 35, weight: .semibold)).foregroundStyle(FS.accent)
                        }
                    }
                }
                Text(entry.winrateLabel).font(FSFont.ui(15)).monospacedDigit().foregroundStyle(FS.textBright)
                Text(entry.gamesLabel).font(FSFont.ui(15)).monospacedDigit().foregroundStyle(FS.text)
            }
            .frame(maxWidth: .infinity, minHeight: 232)
            .background(FS.surface.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(FS.line.opacity(0.8), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("Click to copy a high-winrate deck to your clipboard")
    }

    private func copy(_ entry: TavernBrawlClassStat) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.deckCode, forType: .string)
        store.flash("Copied \(entry.heroClass) high-winrate deck code to clipboard")
    }
}
