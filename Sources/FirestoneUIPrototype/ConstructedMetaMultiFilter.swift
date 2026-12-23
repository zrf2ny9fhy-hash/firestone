import SwiftUI

struct MetaMultiFilterOption: Identifiable {
    let id: String          // backend value (English hero class / archetype)
    let label: String
    let icon: NSImage?
}

/// Firestone-style multi-select filter: checkbox list, class crests, 清除 / 应用.
struct MetaMultiFilterMenu: View {
    @Binding var selection: Set<String>
    let options: [MetaMultiFilterOption]
    let width: CGFloat
    let menuWidth: CGFloat
    let emptyLabel: String
    var menuHeight: CGFloat? = nil
    var iconSize: CGFloat = 24
    private var rowHeight: CGFloat { max(31, iconSize + 8) }

    @State private var menuID = UUID()
    @StateObject private var coordinator = FSFilterMenuCoordinator.shared
    @State private var draft: Set<String> = []

    private var isOpen: Bool { coordinator.openMenuID == menuID }
    private let textColor = Color(hex: 0xdfb3d3)
    private let borderColor = Color(hex: 0x841063)
    private let menuBackground = Color(hex: 0x1e0116)

    private var label: String {
        if selection.isEmpty { return emptyLabel }
        if selection.count == 1, let only = selection.first {
            return options.first(where: { $0.id == only })?.label ?? only
        }
        return "已选 \(selection.count) 项"
    }

    var body: some View {
        Button {
            if isOpen { coordinator.openMenuID = nil }
            else { draft = selection; coordinator.openMenuID = menuID }
        } label: {
            HStack(spacing: 6) {
                Text(label).font(FSFont.ui(13)).foregroundStyle(textColor).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Image(systemName: "triangle.fill").font(.system(size: 8)).foregroundStyle(textColor)
                    .rotationEffect(.degrees(isOpen ? 180 : 0)).frame(width: 30, height: 30)
            }
            .padding(.leading, 10).frame(width: width, height: 30)
            .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(borderColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if isOpen {
                VStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(options) { opt in
                                Button {
                                    if draft.contains(opt.id) { draft.remove(opt.id) } else { draft.insert(opt.id) }
                                } label: {
                                    HStack(spacing: 8) {
                                        ZStack {
                                            Rectangle().stroke(textColor.opacity(0.8), lineWidth: 1).frame(width: 15, height: 15)
                                            if draft.contains(opt.id) {
                                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color(hex: 0xce73b4))
                                            }
                                        }
                                        if let icon = opt.icon {
                                            BGRoundArt(size: iconSize) {
                                                Image(nsImage: icon).resizable().interpolation(.high).scaledToFill()
                                            }
                                        }
                                        Text(opt.label).font(FSFont.ui(13)).foregroundStyle(textColor).lineLimit(1).minimumScaleFactor(0.7)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 8).frame(height: rowHeight)
                                    .background(draft.contains(opt.id) ? Color(hex: 0x5f0b47).opacity(0.55) : Color.clear)
                                    .overlay(alignment: .bottom) { Rectangle().fill(FS.line.opacity(0.35)).frame(height: 1) }
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    HStack(spacing: 0) {
                        Button("清除") { draft.removeAll() }
                            .buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                            .frame(width: 82, height: 24).background(Color(hex: 0x9e3b79))
                        Spacer(minLength: 0)
                        Button("应用") {
                            selection = draft
                            coordinator.openMenuID = nil
                        }
                        .buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                        .frame(width: 82, height: 24).background(Color(hex: 0x9e3b79))
                    }.padding(6)
                }
                .frame(width: menuWidth, height: menuHeight ?? (CGFloat(options.count) * rowHeight + 44), alignment: .top)
                .background(menuBackground)
                .overlay(Rectangle().stroke(borderColor, lineWidth: 1))
                .clipShape(Rectangle())
                .offset(y: 29)
            }
        }
        .zIndex(isOpen ? 1000 : 0)
        .onDisappear { if isOpen { coordinator.openMenuID = nil } }
    }
}
