import Foundation

/// Resource lookup that mirrors the packaged-app layout used by stonedeck:
/// the SwiftPM resource bundle lives at Contents/Resources/<bundle>.bundle.
///
/// We deliberately do NOT use Bundle.module here. Its generated accessor falls back
/// to the absolute .build path inside ~/Documents when the bundle is not at the
/// .app root, which triggers the macOS "access your Documents folder" TCC prompt.
enum FSResources {
    static let roots: [URL] = {
        let fm = FileManager.default
        var urls: [URL] = []
        func add(_ url: URL?) {
            guard let url, fm.fileExists(atPath: url.path) else { return }
            if !urls.contains(url) { urls.append(url) }
        }
        add(Bundle.main.resourceURL)
        let bundleName = "FirestoneUIPrototype_FirestoneUIPrototype.bundle"
        for base in [Bundle.main.resourceURL, Bundle.main.bundleURL].compactMap({ $0 }) {
            add(base.appendingPathComponent(bundleName))
            add(base.appendingPathComponent(bundleName).appendingPathComponent("Resources"))
        }
        return urls
    }()

    static var first: URL? { roots.first }
}
