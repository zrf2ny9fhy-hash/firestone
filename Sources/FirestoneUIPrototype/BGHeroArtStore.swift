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
        guard let url = heroIndex[heroID] else { return nil }
        return NSImage(contentsOf: url)
    }

    static func tribeImage(_ tribe: String) -> NSImage? {
        guard let url = tribeIndex[tribe] else { return nil }
        return NSImage(contentsOf: url)
    }
}

/// Approximates Firestone's `clip-path: polygon(0 100%,0 56%,15% 20%,30% 7%,50% 0,70% 7%,85% 20%,100% 56%,100% 100%)`
/// from bgs-hero-portrait.component.scss.
struct BGHeroArchShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + 0.56 * h))
        p.addLine(to: CGPoint(x: rect.minX + 0.15 * w, y: rect.minY + 0.20 * h))
        p.addLine(to: CGPoint(x: rect.minX + 0.30 * w, y: rect.minY + 0.07 * h))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + 0.70 * w, y: rect.minY + 0.07 * h))
        p.addLine(to: CGPoint(x: rect.minX + 0.85 * w, y: rect.minY + 0.20 * h))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + 0.56 * h))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct BGHeroPortraitView: View {
    let image: NSImage?
    let name: String
    var health: Int = 0
    var width: CGFloat = 58
    var height: CGFloat = 66

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                    .frame(width: width, height: height)
                    .mask(
                        Group {
                            if let mask = BGHeroArtStore.heroMask {
                                Image(nsImage: mask).resizable().interpolation(.high).scaledToFit()
                            } else {
                                BGHeroArchShape().fill(Color.white)
                            }
                        }.frame(width: width, height: height)
                    )
                if let frame = BGHeroArtStore.heroFrame {
                    Image(nsImage: frame).resizable().interpolation(.high).scaledToFit()
                        .frame(width: width, height: height)
                } else {
                    BGHeroArchShape().stroke(FS.accent.opacity(0.85), lineWidth: 1.5).frame(width: width, height: height)
                }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(FS.surfaceRaised)
                    Text(String(name.prefix(1))).font(FSFont.ui(max(14, width * 0.35), weight: .bold)).foregroundStyle(FS.accent)
                }.frame(width: width, height: height)
            }
            if health > 0 {
                Text("\(health)")
                    .font(FSFont.ui(max(10, width * 0.21), weight: .bold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.95), radius: 1.4)
                    .offset(x: -width * 0.07, y: -height * 0.05)
            }
        }
        .frame(width: width, height: height)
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
