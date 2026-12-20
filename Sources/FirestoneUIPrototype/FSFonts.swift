import AppKit
import CoreText
import SwiftUI

enum FSFonts {
    private static var registered = false

    static func registerAll() {
        guard !registered else { return }
        registered = true
        for root in FSResources.roots {
            let folder = root.appendingPathComponent("Fonts")
            guard let fonts = try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) else { continue }
            for url in fonts where url.pathExtension == "ttf" && url.lastPathComponent.hasPrefix("OpenSans-") {
                CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
            }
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
