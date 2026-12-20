import SwiftUI

struct ArenaHighWinsView: View {
    @EnvironmentObject private var backend: ArenaHighWinsBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        Group {
            if let run = backend.selectedRun { deckDetail(run) }
            else { runsList }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
        .onAppear { backend.applyLaunchArguments() }
    }

    private var runsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.classFilter, options: backend.classOptions, width: 145)
                FSFilterMenu(selection: $backend.winsFilter, options: backend.winsOptions, width: 145)
                Spacer()
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(backend.dateGroup).font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                            .padding(.top, 8).padding(.bottom, 8)
                        ForEach(backend.filteredRows) { run in
                            runRow(run)
                        }
                        if backend.filteredRows.isEmpty {
                            Text("No high-win runs match these filters.").foregroundStyle(FS.textDim).padding(.top, 60)
                        }
                    }.padding(.bottom, 24)
                }
            }
        }
    }

    private func runRow(_ run: ArenaHighWinRun) -> some View {
        HStack(spacing: 12) {
            Image(systemName: run.wins >= 12 ? "seal.fill" : "sparkle")
                .font(.system(size: 24)).foregroundStyle(run.color).frame(width: 34)
            Text(run.scoreLabel).font(FSFont.ui(17, weight: .semibold)).monospacedDigit()
                .foregroundStyle(run.wins >= 12 ? FS.win : FS.textBright).frame(width: 74, alignment: .leading)
            Rectangle().fill(FS.line).frame(width: 1, height: 24)
            Circle().fill(LinearGradient(colors: [FS.accent, FS.surfaceRaised], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 34, height: 34)
                .overlay(Text(String(run.heroClass.prefix(1))).font(FSFont.ui(13, weight: .bold)).foregroundStyle(FS.background))
            Text(run.heroClass).font(FSFont.ui(14)).foregroundStyle(FS.text)
            Spacer()
            Button("View deck") { backend.open(run) }.buttonStyle(.plain).font(FSFont.ui(15)).foregroundStyle(FS.textBright)
            Image(systemName: "rectangle.stack.fill").font(.system(size: 16)).foregroundStyle(FS.text).frame(width: 34, height: 26)
                .overlay(RoundedRectangle(cornerRadius: 2).stroke(FS.text.opacity(0.7), lineWidth: 1))
        }
        .padding(.horizontal, 14).frame(height: 56)
        .background(FS.surface.opacity(0.42))
        .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.55)).frame(height: 1) }
    }

    private func deckDetail(_ run: ArenaHighWinRun) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { backend.closeDeck() } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.left"); Text("Back to high-win runs") }
                    .font(FSFont.ui(14)).foregroundStyle(FS.accent)
            }.buttonStyle(.plain)
            HStack(spacing: 12) {
                Text("Run overview").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                Spacer()
                Button("Copy code") { store.flash("Deck code copied to the mock clipboard") }
                    .buttonStyle(.bordered).controlSize(.small)
            }
            HStack(spacing: 12) {
                Text(run.scoreLabel).font(FSFont.ui(20, weight: .semibold)).monospacedDigit().foregroundStyle(FS.win)
                Circle().fill(FS.accent).frame(width: 30, height: 30)
                    .overlay(Text(String(run.heroClass.prefix(1))).font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.background))
                Text(run.heroClass).font(FSFont.ui(16)).foregroundStyle(FS.textBright)
                Spacer()
                Button("View run") { store.flash("Run timeline is not available for this mock deck") }.buttonStyle(.plain).foregroundStyle(FS.textBright)
                Image(systemName: "chevron.down").foregroundStyle(FS.text)
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(FS.surface.opacity(0.5))

            Text("Deck list · 30 cards").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
            FSPageScroll {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 4) {
                    ForEach(backend.deck) { card in
                        HStack(spacing: 10) {
                            Text("\(card.cost)").font(FSFont.ui(12, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                                .frame(width: 24, height: 24).background(FS.accent, in: RoundedRectangle(cornerRadius: 2))
                            Text(card.name).font(FSFont.ui(14)).foregroundStyle(FS.textBright).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).frame(height: 32)
                        .background(FS.surface.opacity(0.35))
                    }
                }.padding(.bottom, 24)
            }
        }
    }
}
