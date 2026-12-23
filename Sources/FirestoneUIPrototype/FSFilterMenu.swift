import SwiftUI

/// Mirrors Firestone's `filter-dropdown` CSS:
/// Open Sans 13, 30px height, rgba(255,255,255,0.08) background,
/// 1px #841063 border, 30px right caret in #dfb3d3.
@MainActor final class FSFilterMenuCoordinator: ObservableObject {
    static let shared = FSFilterMenuCoordinator()
    @Published var openMenuID: UUID?
}

struct FSFilterMenu: View {
    @Binding var selection: String
    let options: [String]
    var width: CGFloat = 155
    var iconProvider: ((String) -> NSImage?)? = nil
    @State private var menuID = UUID()
    @StateObject private var coordinator = FSFilterMenuCoordinator.shared
    private var isOpen: Bool { coordinator.openMenuID == menuID }

    private let textColor = Color(hex: 0xdfb3d3)
    private let borderColor = Color(hex: 0x841063)
    private let menuBackground = Color(hex: 0x1e0116)

    var body: some View {
        Button {
            coordinator.openMenuID = isOpen ? nil : menuID
        } label: {
            HStack(spacing: 6) {
                if let icon = iconProvider?(selection) {
                    Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 20, height: 20)
                }
                Text(selection)
                    .font(FSFont.ui(13))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Image(systemName: "triangle.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(textColor)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .frame(width: 30, height: 30)
            }
            .padding(.leading, 10)
            .frame(width: width, height: 30)
            .background(Color.white.opacity(0.08))
            .overlay(Rectangle().stroke(borderColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if isOpen {
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(menuBackground)
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(options, id: \.self) { option in
                                Button {
                                    selection = option
                                    coordinator.openMenuID = nil
                                } label: {
                                    HStack {
                                        if let icon = iconProvider?(option) {
                                            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 18, height: 18)
                                        }
                                        Text(option)
                                            .font(FSFont.ui(13))
                                            .foregroundStyle(textColor)
                                            .lineLimit(1).minimumScaleFactor(0.72)
                                        Spacer(minLength: 0)
                                        if option == selection {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(Color(hex: 0xce73b4))
                                        }
                                    }
                                    .padding(.horizontal, 9)
                                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                                    .background(option == selection ? Color(hex: 0x5f0b47) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(width: width, height: min(CGFloat(max(1, options.count)) * 30, 360), alignment: .topLeading)
                .overlay(Rectangle().stroke(borderColor, lineWidth: 1))
                .clipShape(Rectangle())
                .offset(y: 29)
            }
        }
        .zIndex(isOpen ? 1000 : 0)
        .onDisappear { if isOpen { coordinator.openMenuID = nil } }
        .onExitCommand { if isOpen { coordinator.openMenuID = nil } }
    }
}

/// Firestone-style sortable column heading: title + stacked up/down carets.
struct FSSortHeader: View {
    let title: String
    let ascending: Bool
    var fontSize: CGFloat = 14
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(FSFont.ui(fontSize)).foregroundStyle(FS.text)
                VStack(spacing: 1) {
                    Image(systemName: "triangle.fill").font(.system(size: 5))
                        .rotationEffect(.degrees(0))
                        .foregroundStyle(FS.textBright.opacity(0.85))
                    Image(systemName: "triangle.fill").font(.system(size: 5))
                        .rotationEffect(.degrees(180))
                        .foregroundStyle(FS.textBright.opacity(0.85))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) sort \(ascending ? "ascending" : "descending")")
    }
}
