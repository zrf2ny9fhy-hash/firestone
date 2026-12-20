import AppKit
import CoreText
import SwiftUI

enum FSFonts {
    private static var registered = false

    static func registerAll() {
        guard !registered else { return }
        registered = true
        let root = Bundle.main.resourceURL ?? Bundle.module.resourceURL
        guard let root, let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "ttf" && url.lastPathComponent.hasPrefix("OpenSans-") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func isAvailable() -> Bool { NSFont(name: "OpenSans-Regular", size: 13) != nil }
}

enum FSFont {
    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "OpenSans-Bold"
        case .semibold: name = "OpenSans-SemiBold"
        case .medium: name = "OpenSans-Medium"
        default: name = "OpenSans-Regular"
        }
        return .custom(name, size: size)
    }
}
