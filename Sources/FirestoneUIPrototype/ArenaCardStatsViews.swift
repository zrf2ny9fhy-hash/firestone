import SwiftUI

struct ArenaCardStatsView: View {
    @EnvironmentObject private var backend: ArenaCardStatsBackend
    @EnvironmentObject private var library: ReferenceLibraryBackend
    @State private var subtab = "Stats"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.arenaType, options: backend.arenaOptions, width: 130)
                FSFilterMenu(selection: $backend.patchFilter, options: backend.patchOptions, width: 120)
                FSFilterMenu(selection: $backend.classFilter, options: backend.classOptions, width: 120)
                FSFilterMenu(selection: $backend.cardClassFilter, options: backend.cardClassOptions, width: 130)
                FSFilterMenu(selection: $backend.cardTypeFilter, options: backend.cardTypeOptions, width: 120)
                Toggle("Advanced stats", isOn: $backend.advancedStats).toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(12)).foregroundStyle(FS.text)
                Toggle("Use class icons", isOn: $backend.useClassIcons).toggleStyle(.switch).controlSize(.mini).font(FSFont.ui(12)).foregroundStyle(FS.text)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("Search card...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }
                .padding(.horizontal, 10).frame(width: 190, height: 30)
                .background(Color.white.opacity(0.08))
                .overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
            }.zIndex(100)

            HStack(spacing: 22) {
                ForEach(["Stats", "Assemble", "Discover", "Legendaries"], id: \.self) { t in
                    Button { subtab = t } label: {
                        Text(t).font(FSFont.ui(14, weight: subtab == t ? .semibold : .regular))
                            .foregroundStyle(subtab == t ? FS.accent : FS.textDim)
                            .padding(.vertical, 3)
                            .overlay(alignment: .bottom) { Rectangle().fill(FS.accent).frame(height: subtab == t ? 1 : 0) }
                    }.buttonStyle(.plain)
                }
                Spacer()
                if subtab == "Stats" {
                    Text("Last updated just now · Total games \(backend.totalGames.formatted()) · Total cards drafted \(backend.totalCardsDrafted.formatted())")
                        .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
                }
            }

            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if subtab == "Stats" { cardTable }
            else { Text("Nothing here yet").font(FSFont.ui(14)).foregroundStyle(FS.textDim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task {
            await library.loadIfNeeded()
            backend.attachCards(library.cards)
            await backend.loadIfNeeded()
        }
    }

    private var cardTable: some View {
        FSPageScroll {
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    sortHeader("Name", .name, 300, .leading)
                    sortHeader("Deck WR", .deckWR, 80, .trailing)
                    sortHeader("Drawn WR", .drawnWR, 80, .trailing)
                    sortHeader("Pick rate 6+ wins", .pickRate6Plus, 110, .trailing)
                    sortHeader("Mulligan WR", .mulliganWR, 95, .trailing)
                    sortHeader("Kept%", .keptPct, 70, .trailing)
                    sortHeader("Total games", .totalGames, 85, .trailing)
                    sortHeader("Total offered", .totalOffered, 95, .trailing)
                    sortHeader("Pick rate", .pickRate, 80, .trailing)
                }
                .padding(.horizontal, 14).frame(height: 34)

                ForEach(backend.filteredRows) { row in
                    HStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Text("\(row.cost)").font(FSFont.ui(13, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                                .frame(width: 24, height: 24).background(FS.accent, in: RoundedRectangle(cornerRadius: 2))
                            Text(row.name).font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.accent).lineLimit(1).minimumScaleFactor(0.72)
                        }.frame(width: 300, alignment: .leading)
                        pctCell(row.deckWR, 80)
                        pctCell(row.totalDrawn > 0 ? row.drawnWR : nil, 80)
                        pctCell(row.pickRate6Plus, 110)
                        pctCell(row.mulliganWR, 95)
                        pctCell(row.keptPct, 70)
                        Text(row.totalGames.formatted()).frame(width: 85, alignment: .trailing)
                        Text(row.totalOffered.formatted()).frame(width: 95, alignment: .trailing)
                        pctCell(row.pickRate, 80)
                    }
                    .font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.textBright)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(FS.surface.opacity(0.30))
                }
                if backend.filteredRows.isEmpty { Text("No cards match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    @ViewBuilder private func pctCell(_ v: Double?, _ width: CGFloat) -> some View {
        Text(v == nil ? "–" : String(format: "%.1f%%", v!))
            .frame(width: width, alignment: .trailing)
    }

    private func sortHeader(_ title: String, _ column: ArenaCardSort, _ width: CGFloat, _ alignment: Alignment) -> some View {
        FSSortHeader(title: title, ascending: backend.sort == column ? backend.sortAscending : false, fontSize: 12) { backend.sortBy(column) }
            .frame(width: width, alignment: alignment)
    }
}
