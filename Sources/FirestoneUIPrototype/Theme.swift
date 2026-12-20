import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: opacity)
    }
}

enum FS {
    static let background = Color(hex: 0x21141e)
    static let rail = Color(hex: 0x1e0116)
    static let surface = Color(hex: 0x39122e)
    static let surfaceRaised = Color(hex: 0x5f0b47)
    static let line = Color(hex: 0x4d2144)
    static let lineStrong = Color(hex: 0x841063)
    static let accent = Color(hex: 0xffb948)
    static let accentDeep = Color(hex: 0xd09010)
    static let text = Color(hex: 0xd9c3ab)
    static let textBright = Color(hex: 0xf3dcc3)
    static let textDim = Color(hex: 0xaa8da2)
    static let win = Color(hex: 0x8fcc7d)
    static let loss = Color(hex: 0xe47070)
    static let tabInactive = Color(hex: 0xce73b4)
    static let liveRed = Color(hex: 0xdd4b3f)
}

enum FSIconStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        func collect(from root: URL) {
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "svg" {
                result[url.deletingPathExtension().lastPathComponent] = url
            }
        }
        if let resourceRoot = Bundle.main.resourceURL { collect(from: resourceRoot) }
        if result.isEmpty { FSResources.roots.forEach { collect(from: $0) } }
        return result
    }()

    static func image(_ name: String) -> NSImage? {
        guard let url = index[name], let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = false
        return image
    }

    /// The app icon is normally applied by the .app bundle's Info.plist. SwiftPM
    /// debug runs do not get that treatment, so set it explicitly as well.
    static func appIconImage() -> NSImage? {
        func findIcon(in root: URL) -> NSImage? {
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
            for case let url as URL in enumerator where url.lastPathComponent == "AppIcon.icns" {
                if let image = NSImage(contentsOf: url) { return image }
            }
            return nil
        }
        if let root = Bundle.main.resourceURL, let image = findIcon(in: root) { return image }
        for root in FSResources.roots { if let image = findIcon(in: root) { return image } }
        return nil
    }
}

struct FSIcon: View {
    let name: String
    var size: CGFloat = 28

    var body: some View {
        if let image = FSIconStore.image(name) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "questionmark.circle")
                .frame(width: size, height: size)
        }
    }
}
