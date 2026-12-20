import AppKit
import Vision
import CoreGraphics
import ScreenCaptureKit

/// Recognises the deck currently highlighted on Hearthstone's tournament deck-select screen.
/// Decks can be switched there without any Decks.log line, so this is a screen-OCR fallback:
/// the selected deck's name appears twice (the tile + below the hero portrait), others once.
enum DeckSelectOCR {
    private static let lock = NSLock()
    private static var lastRun = Date.distantPast
    private static var inFlight = false

    static func selectedDeckName(known: [String]) async -> String? {
        lock.lock()
        let allowed = !inFlight && Date().timeIntervalSince(lastRun) >= 1.0
        if allowed { inFlight = true; lastRun = Date() }
        lock.unlock()
        guard allowed else { return nil }
        defer { lock.lock(); inFlight = false; lock.unlock() }
        return await Task.detached(priority: .utility) { await captureAndRecognize(known: known) }.value
    }

    private static func captureAndRecognize(known: [String]) async -> String? {
        guard let cg = await captureWindow() else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request]) } catch { return nil }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let normalized = lines.map(norm)
        var best: (String, Int)?
        for name in Set(known) {
            let n = norm(name); guard n.count >= 2 else { continue }
            let count = normalized.filter { $0 == n }.count
            if count >= 2, count > (best?.1 ?? 0) { best = (name, count) }
        }
        return best?.0
    }

    private static func captureWindow() async -> CGImage? {
        // Never invoke a capture attempt while the app lacks permission: repeatedly spawning
        // screencapture subprocesses caused the macOS permission prompt to reappear each second.
        guard CGPreflightScreenCaptureAccess() else { return nil }
        if #available(macOS 14.0, *) {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let windows = content.windows.filter { w in
                    (w.owningApplication?.applicationName ?? "").lowercased().contains("hearthstone")
                        && w.frame.width >= 700 && w.frame.height >= 450
                }
                guard let win = windows.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return nil }
                let filter = SCContentFilter(desktopIndependentWindow: win)
                let config = SCStreamConfiguration()
                let scale = NSScreen.main?.backingScaleFactor ?? 1
                config.width = Int(win.frame.width * scale)
                config.height = Int(win.frame.height * scale)
                config.showsCursor = false
                return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            } catch { return nil }
        }
        // Older macOS fallback, but only when permission is already granted (preflight above).
        guard let window = hearthstoneWindow() else { return nil }
        let path = NSTemporaryDirectory() + "firestone-deckocr-\(getpid()).png"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l", String(window), path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0, let image = NSImage(contentsOfFile: path),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return cg
    }

    private static func hearthstoneWindow() -> CGWindowID? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var best: (CGWindowID, CGFloat)?
        for w in list {
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            guard owner.lowercased().contains("hearthstone") else { continue }
            let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let width = (bounds["Width"] as? NSNumber)?.doubleValue ?? 0
            let height = (bounds["Height"] as? NSNumber)?.doubleValue ?? 0
            guard width >= 700, height >= 450, let n = w[kCGWindowNumber as String] as? Int else { continue }
            if best == nil || width * height > best!.1 { best = (CGWindowID(n), width * height) }
        }
        return best?.0
    }
}
