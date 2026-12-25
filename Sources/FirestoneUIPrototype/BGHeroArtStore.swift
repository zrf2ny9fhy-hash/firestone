import AppKit
import SwiftUI

/// Assets downloaded from the exact Firestone CDN URLs:
///   hero portraits: https://static.zerotoheroes.com/hearthstone/cardart/256x/{heroId}.jpg
///   tribe icons:     getTribeIcon(tribe) -> cardart/256x/{referenceTribeCardId}.jpg
///   hero frame:      .../asset/firestone/images/bgs_hero_frame.png
enum BGHeroArtStore {
    private static let heroIndex: [String: URL] = collect(folder: "BGHeroPortraits", ext: "jpg")
    private static let tribeIndex: [String: URL] = collect(folder: "BGTribeIcons", ext: "jpg")
    private static let frameURL: URL? = {
        var candidate: URL?
        for root in FSResources.roots {
            if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
                while let url = e.nextObject() as? URL {
                    if url.lastPathComponent == "_hero_frame.png" { candidate = url; break }
                }
            }
            if candidate != nil { break }
        }
        return candidate
    }()

    static let heroFrame: NSImage? = frameURL.flatMap { NSImage(contentsOf: $0) }
    static let heroMask: NSImage? = frameURL.flatMap { NSImage(contentsOf: $0.deletingLastPathComponent().appendingPathComponent("_hero_mask.png")) }

    private static func collect(folder: String, ext: String) -> [String: URL] {
        var result: [String: URL] = [:]
        for root in FSResources.roots {
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            while let url = e.nextObject() as? URL {
                if url.pathExtension.lowercased() == ext, url.deletingLastPathComponent().lastPathComponent == folder {
                    result[url.deletingPathExtension().lastPathComponent] = url
                }
            }
        }
        return result
    }

    static func heroImage(heroID: String) -> NSImage? {
        // Some skins ship only with artwork for the base hero.
        if let url = heroIndex[heroID] { return NSImage(contentsOf: url) }
        guard let suffix = heroID.range(of: "_SKIN"), let url = heroIndex[String(heroID[..<suffix.lowerBound])] else { return nil }
        return NSImage(contentsOf: url)
    }

    static func tribeImage(_ tribe: String) -> NSImage? {
        guard let url = tribeIndex[tribe] else { return nil }
        return NSImage(contentsOf: url)
    }
}

// Smooth fallback for installations missing the portrait mask or frame.
struct BGHeroArchShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let shoulder = rect.minY + 0.55 * rect.height
        let crown = CGPoint(x: rect.midX, y: rect.minY)
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: shoulder))
        p.addCurve(to: crown,
                   control1: CGPoint(x: rect.minX, y: rect.minY + 0.26 * rect.height),
                   control2: CGPoint(x: rect.minX + 0.19 * rect.width, y: rect.minY + 0.07 * rect.height))
        p.addCurve(to: CGPoint(x: rect.maxX, y: shoulder),
                   control1: CGPoint(x: rect.maxX - 0.19 * rect.width, y: rect.minY + 0.07 * rect.height),
                   control2: CGPoint(x: rect.maxX, y: rect.minY + 0.26 * rect.height))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// The two 98 × 111 textures share one coordinate system, including the blood drop.
struct FramedHeroArt<Artwork: View>: View {
    let width: CGFloat
    let height: CGFloat
    let health: Int?
    @ViewBuilder var artwork: () -> Artwork

    var body: some View {
        let w = min(width, height * 98 / 111)
        let h = w * 111 / 98
        ZStack(alignment:.bottomTrailing) {
            artwork().frame(width:w,height:h).clipped().mask {
                if let mask = BGHeroArtStore.heroMask, BGHeroArtStore.heroFrame != nil {
                    Image(nsImage:mask).resizable().interpolation(.high).frame(width:w,height:h)
                } else {
                    BGHeroArchShape().scale(x:0.89,y:0.90).offset(x:-w*0.018,y:-h*0.01)
                }
            }
            if let frame = BGHeroArtStore.heroFrame {
                Image(nsImage:frame).resizable().interpolation(.high).frame(width:w,height:h)
            } else {
                BGHeroArchShape().stroke(FS.accent,lineWidth:max(1,w*0.04)).frame(width:w,height:h)
            }
            if let health, health > 0 {
                Text(String(health)).font(FSFont.ui(max(9,w*0.218),weight:.bold)).monospacedDigit()
                    .foregroundStyle(.white).fixedSize()
                    .shadow(color:.black,radius:1,x:0,y:1)
                    .shadow(color:.black,radius:1)
                    .offset(x:-w*0.055,y:-h*0.035)
            }
        }.frame(width:width,height:height)
    }
}

struct BGHeroPortraitView: View {
    let image: NSImage?
    let name: String
    var health: Int = 0
    var width: CGFloat = 58
    var height: CGFloat = 66

    var body: some View {
        FramedHeroArt(width:width,height:height,health:health) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                } else {
                    RadialGradient(colors: [Color(hex: 0x50203E), Color(hex: 0x210C20)],
                                   center: .center, startRadius: 0, endRadius: height * 0.59)
                        .overlay {
                            if !name.isEmpty {
                                Text(String(name.prefix(1)))
                                    .font(FSFont.ui(max(14, width * 0.35), weight: .bold))
                                    .foregroundStyle(FS.accent)
                            }
                        }
                }
            }
        }
    }
}

/// The supplied 256px portraits can have up to 39px of white matte on either side.
/// Keep only the central 68% inside the ring, regardless of display scale.
struct BGRoundArt<Content: View>: View {
    let size: CGFloat
    var progress: Double = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: 0x3b092d))
            content()
                .frame(width: size, height: size)
                .scaleEffect(1.3)
                .mask(Circle().scaleEffect(0.88))
            if progress > 0 {
                Circle().inset(by: size * 0.035)
                    .trim(from: 0, to: CGFloat(min(1, progress)))
                    .stroke(Color(hex: 0xd8b5d1), lineWidth: size * 0.07)
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
    }
}

struct BGTribeBadge: View {
    let tribe: String
    var size: CGFloat = 44
    var progress: Double = 0
    var impact: Double?

    var body: some View {
        let name = BGStore.tribe(tribe.uppercased())
        BGRoundArt(size: size, progress: progress) {
            if let image = BGHeroArtStore.tribeImage(name) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                ZStack {
                    Color(hex: 0x603358)
                    if name == "Aberrations" {
                        Image(systemName: "eye.fill").font(.system(size: size * 0.36))
                    } else {
                        Text(String(name.prefix(1))).font(FSFont.ui(size * 0.35, weight: .bold))
                    }
                }.foregroundStyle(Color(hex: 0xd8b5d1))
            }
        }
        .help(impact.map { name + " · Avg. placement " + bgNum($0) } ?? name)
    }
}
