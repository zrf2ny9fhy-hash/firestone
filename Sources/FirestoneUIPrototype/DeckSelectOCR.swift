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
    private static var permissionRequested = false

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Ask macOS once per launch for Screen Recording; without this the newly signed app
    /// never appears as a candidate in the system permission prompt.
    static func requestPermissionIfNeeded() {
        guard !CGPreflightScreenCaptureAccess(), !permissionRequested else { return }
        permissionRequested = true
        _ = CGRequestScreenCaptureAccess()
    }

    static func debugLog(_ line: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/firestone-deckocr.log")
        let data = (ISO8601DateFormatter().string(from: Date()) + " " + line + "\n").data(using: .utf8)!
        if let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile(); fh.write(data); try? fh.close()
        } else { try? data.write(to: url) }
    }

    static func selectedDeckName(known: [String]) async -> String? {
        lock.lock()
        let allowed = !inFlight && Date().timeIntervalSince(lastRun) >= 1.0
        if allowed { inFlight = true; lastRun = Date() }
        lock.unlock()
        guard allowed else { return nil }
        defer { lock.lock(); inFlight = false; lock.unlock() }
        debugLog("start known=\(known.count) preflight=\(CGPreflightScreenCaptureAccess())")
        let r = await Task.detached(priority: .utility) { await captureAndRecognize(known: known) }.value
        debugLog("result=\(r ?? "nil")")
        return r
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
        debugLog("ocr lines=\(lines.count) best=\(best?.0 ?? "nil") count=\(best?.1 ?? 0)")
        return best?.0
    }

    private static func captureWindow() async -> CGImage? {
        // Use the proven screencapture path (ScreenCaptureKit's screenshot path aborted in this
        // app). Never attempt a capture while permission is missing: the preflight guard avoids
        // repeated prompts.
        let pre = CGPreflightScreenCaptureAccess()
        guard pre, let window = hearthstoneWindow() else { debugLog("no preflight=\(pre) or window"); return nil }
        debugLog("capture window=\(window)")
        let path = NSTemporaryDirectory() + "firestone-deckocr-\(getpid()).png"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l", String(window), path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        debugLog("screencapture exit=\(process.terminationStatus)")
        guard process.terminationStatus == 0, let image = NSImage(contentsOfFile: path),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { debugLog("capture load failed"); return nil }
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
