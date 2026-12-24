import SwiftUI
import AppKit

struct LiveStreamsView: View {
    @EnvironmentObject private var backend: StreamsBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if let error = backend.error { Text(error).foregroundStyle(FS.loss) }
                else if !backend.isLoading && backend.streams.isEmpty { Text("暂无直播").foregroundStyle(FS.textDim) }
                Spacer()
                Button("刷新") { Task { await backend.loadIfNeeded() } }.disabled(backend.isLoading)
            }.padding(.bottom, 8)
            if backend.isLoading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                FSPageScroll {
                    VStack(spacing: 4) {
                        ForEach(Array(backend.streams.enumerated()), id: \.element.id) { index, stream in
                            streamRow(stream, alternate: index % 2 == 1)
                        }
                    }.padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 4)
        .task { await backend.loadIfNeeded() }
    }

    private func streamRow(_ stream: LiveStreamRow, alternate: Bool) -> some View {
        Button { if let url = stream.link { NSWorkspace.shared.open(url) } } label: {
            HStack(spacing: 0) {
                ZStack {
                    Image(systemName: "seal.fill").font(.system(size: 42)).foregroundStyle(LinearGradient(colors: [FS.accent, Color(hex: 0x8b4e20)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text(stream.rating).font(FSFont.ui(13, weight: .bold)).monospacedDigit().foregroundStyle(FS.background)
                }.frame(width: 72)
                Text(stream.flag).font(FSFont.ui(19)).frame(width: 34)
                Text(stream.streamer).font(FSFont.ui(15, weight: .medium)).foregroundStyle(FS.textBright).lineLimit(1).frame(width: 160, alignment: .leading)
                Text(verbatim: "\(stream.viewers)\n观众").font(FSFont.ui(13)).monospacedDigit().multilineTextAlignment(.center).foregroundStyle(FS.text).frame(width: 86)
                Rectangle().fill(FS.line).frame(width: 1, height: 32).padding(.trailing, 14)
                HStack(spacing: 8) {
                    if !stream.leftClass.isEmpty { classIcon(stream.leftClass) }
                    if let right = stream.rightClass {
                        Text("对阵").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                        classIcon(right)
                    }
                }.frame(width: 122, alignment: .leading)
                Rectangle().fill(FS.line).frame(width: 1, height: 32).padding(.trailing, 14)
                Text(stream.title).font(FSFont.ui(15)).foregroundStyle(FS.textBright).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                twitchBadge
            }
            .padding(.horizontal, 12).frame(height: 52)
            .background(alternate ? FS.surface.opacity(0.5) : FS.surface.opacity(0.28))
            .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.5)).frame(height: 1) }
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func classIcon(_ heroClass: String) -> some View {
        if let image = ClassCrestStore.image(heroClass) { Image(nsImage:image).resizable().scaledToFit().frame(width:30,height:30) } else {
        Circle().fill(classColor(heroClass)).frame(width: 30, height: 30)
            .overlay(Text(String(heroClass.prefix(1))).font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.background))
            .overlay(Circle().stroke(FS.accent.opacity(0.75), lineWidth: 1))
    }

    }
    private func classColor(_ heroClass: String) -> Color {
        switch heroClass {
        case "Mage": return Color(hex: 0x4c92d6)
        case "Rogue": return Color(hex: 0x9a9255)
        case "Shaman": return Color(hex: 0x527bb6)
        case "Paladin": return Color(hex: 0xdbab4c)
        default: return FS.accent
        }
    }

    private var twitchBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x9146ff)).frame(width: 30, height: 32)
            HStack(spacing: 4) {
                Rectangle().fill(FS.textBright).frame(width: 5, height: 15)
                Rectangle().fill(FS.textBright).frame(width: 5, height: 15)
            }
        }
    }
}
