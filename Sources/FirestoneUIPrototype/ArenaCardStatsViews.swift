import SwiftUI

struct ArenaCardStatsView: View {
    @EnvironmentObject private var backend: ArenaCardStatsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.timeFilter, options: backend.timeOptions, width: 145)
                FSFilterMenu(selection: $backend.classFilter, options: backend.classOptions, width: 140)
                FSFilterMenu(selection: $backend.cardClassFilter, options: backend.cardClassOptions, width: 160)
                FSFilterMenu(selection: $backend.cardTypeFilter, options: backend.cardTypeOptions, width: 150)
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("Search card...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }
                .padding(.horizontal, 10).frame(width: 215, height: 30)
                .background(Color.white.opacity(0.08))
                .overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
            }
.zIndex(100)
            Text("Last updated Less than an hour ago - Total games 553,255 · Total cards drafted \(backend.totalCardsDrafted)")
                .font(FSFont.ui(12)).foregroundStyle(Color(hex: 0xce73b4))
                .frame(maxWidth: .infinity, alignment: .trailing)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { cardTable }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private var cardTable: some View {
        FSPageScroll {
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    sortHeader("Name", .name, 290, .leading)
                    sortHeader("Total drawn", .totalDrawn, 90, .trailing)
                    sortHeader("Drawn WR", .drawnWR, 90, .trailing)
                    sortHeader("Pick rate Delta", .pickDelta, 110, .trailing)
                    sortHeader("Total offered", .totalOffered, 100, .trailing)
                    sortHeader("Pick rate", .pickRate, 90, .trailing)
                    sortHeader("Pick rate 6+ wins", .pickRate6Plus, 115, .trailing)
                }
                .padding(.horizontal, 14).frame(height: 34)

                ForEach(backend.filteredRows) { row in
                    HStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Text("\(row.cost)").font(FSFont.ui(13, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                                .frame(width: 24, height: 24).background(FS.accent, in: RoundedRectangle(cornerRadius: 2))
                            Text(row.name).font(FSFont.ui(14, weight: .medium)).foregroundStyle(FS.accent).lineLimit(1).minimumScaleFactor(0.72)
                        }.frame(width: 290, alignment: .leading)
                        Text(row.totalDrawn.formatted()).frame(width: 90, alignment: .trailing)
                        Text(String(format: "%.1f%%", row.drawnWR)).frame(width: 90, alignment: .trailing)
                        Text(String(format: "%.1f%%", row.pickDelta)).foregroundStyle(row.pickDelta >= 0 ? FS.win : FS.text).frame(width: 110, alignment: .trailing)
                        Text(row.totalOffered.formatted()).frame(width: 100, alignment: .trailing)
                        Text(String(format: "%.1f%%", row.pickRate)).foregroundStyle(ArenaMetricColor.rate(row.pickRate)).frame(width: 90, alignment: .trailing)
                        Text(String(format: "%.1f%%", row.pickRate6Plus)).foregroundStyle(ArenaMetricColor.rate(row.pickRate6Plus)).frame(width: 115, alignment: .trailing)
                    }
                    .font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.textBright)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(FS.surface.opacity(0.30))
                }
                if backend.filteredRows.isEmpty { Text("No cards match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
            }.padding(.bottom, 20)
        }
    }

    private func sortHeader(_ title: String, _ column: ArenaCardSort, _ width: CGFloat, _ alignment: Alignment) -> some View {
        FSSortHeader(title: title, ascending: backend.sort == column ? backend.sortAscending : false, fontSize: 12) { backend.sortBy(column) }
            .frame(width: width, alignment: alignment)
    }
}
