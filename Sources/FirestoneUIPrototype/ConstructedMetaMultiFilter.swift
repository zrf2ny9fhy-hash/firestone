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

    @State private var isOpen = false
    @State private var search = ""
    @State private var draft: Set<String> = []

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
            search = ""
            draft = selection
            isOpen.toggle()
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
        .contentShape(Rectangle())
        .disabled(options.isEmpty && selection.isEmpty)
        .help(options.isEmpty && selection.isEmpty ? "暂无可用选项" : label)
        .popover(isPresented:$isOpen,arrowEdge:.bottom) {
            VStack(spacing: 0) {
                if options.count > 15 {
                    TextField("搜索…",text:$search).textFieldStyle(.roundedBorder).padding(6)
                }
                let matching = options.filter { search.isEmpty || $0.label.localizedCaseInsensitiveContains(search) || $0.id.localizedCaseInsensitiveContains(search) }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if matching.isEmpty { Text("无匹配项").foregroundStyle(textColor).padding(10) }
                        ForEach(matching) { opt in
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
                    Button { draft.removeAll() } label: { Text("清除").frame(width:72,height:24).contentShape(Rectangle()) }
                        .buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                        .frame(width: 72, height: 24).background(Color(hex: 0x9e3b79))
                    Spacer(minLength: 0)
                    Button {
                        selection = draft.intersection(options.map(\.id))
                        isOpen = false
                    } label: { Text("应用").frame(width:72,height:24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                    .frame(width: 72, height: 24).background(Color(hex: 0x9e3b79))
                }.padding(6)
            }
            .frame(width: menuWidth, height: min(menuHeight ?? 364, CGFloat(options.count) * rowHeight + 36), alignment: .top)
            .background(menuBackground)
            .overlay(Rectangle().stroke(borderColor, lineWidth: 1))
            .clipShape(Rectangle())
            .onExitCommand { isOpen = false }
        }
        .onDisappear { isOpen = false }
    }
}
