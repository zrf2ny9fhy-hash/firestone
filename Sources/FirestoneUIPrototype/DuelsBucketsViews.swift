import SwiftUI

struct DuelsBucketsView: View {
    @EnvironmentObject private var backend: DuelsBucketsBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("Search card...", text: $backend.query).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }.padding(.horizontal, 10).frame(width: 270, height: 32)
                    .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                Spacer()
                HStack(spacing: 8) {
                    ForEach(backend.classIcons, id: \.self) { heroClass in
                        Button { backend.selectedClass = heroClass } label: {
                            if let img = HeroPortraitStore.image(heroClass) {
                                Image(nsImage: img).resizable().scaledToFit().frame(width: 30, height: 30)
                                    .overlay(Circle().stroke(backend.selectedClass == heroClass ? FS.accent : Color.clear, lineWidth: 2))
                            } else {
                                Circle().fill(FS.surfaceRaised).frame(width: 30, height: 30)
                            }
                        }.buttonStyle(.plain).help(heroClass)
                    }
                }
            }
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                        ForEach(backend.filteredBuckets) { bucket in bucketCard(bucket) }
                    }
                    if backend.filteredBuckets.isEmpty { Text("No buckets match these filters.").foregroundStyle(FS.textDim).padding(.top, 60) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func bucketCard(_ bucket: DuelsBucket) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(bucket.title).font(FSFont.ui(16, weight: .medium)).foregroundStyle(FS.textBright)
                .padding(.horizontal, 6).padding(.vertical, 10)
            ForEach(bucket.cards) { card in
                HStack(spacing: 0) {
                    Text(verbatim: "\(card.cost)").font(FSFont.ui(13, weight: .semibold)).monospacedDigit().foregroundStyle(FS.textBright)
                        .frame(width: 28, alignment: .center)
                    Text(card.name).font(FSFont.ui(13, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1).minimumScaleFactor(0.72)
                        .padding(.leading, 8)
                    if card.star { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(FS.accent).padding(.leading, 3) }
                    Spacer(minLength: 3)
                    Text(card.percent).font(FSFont.ui(11)).monospacedDigit().foregroundStyle(FS.text)
                        .padding(.trailing, 5)
                }.frame(height: 28).background(Color(hex: 0x4d2d4f))
                    .overlay(Rectangle().fill(FS.line.opacity(0.3)).frame(height: 1), alignment: .bottom)
            }
        }
        .background(FS.surface.opacity(0.3))
        .overlay(Rectangle().stroke(FS.line.opacity(0.5), lineWidth: 1))
    }
}
