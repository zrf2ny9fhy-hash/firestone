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
    static let background = Color(hex: 0x201018)
    static let rail = Color(hex: 0x180A0D)
    static let surface = Color(hex: 0x352126)
    static let surfaceRaised = Color(hex: 0x422A2D)
    static let line = Color(hex: 0x573A3D)
    static let lineStrong = Color(hex: 0x735053)
    static let accent = Color(hex: 0xe6ad5d)
    static let accentDeep = Color(hex: 0xd09010)
    static let text = Color(hex: 0xd3bdaf)
    static let textBright = Color(hex: 0xf2e4d7)
    static let textDim = Color(hex: 0xb08d82)
    static let win = Color(hex: 0x8fcc7d)
    static let loss = Color(hex: 0xe47070)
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
        if result.isEmpty { collect(from: Bundle.module.resourceURL!) }
        return result
    }()

    static func image(_ name: String) -> NSImage? {
        guard let url = index[name], let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = false
        return image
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
