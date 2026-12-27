import AppKit
import Vision
import CoreGraphics
import ScreenCaptureKit

/// Scan promptly after a deck click or focus change. Once the lobby has
/// settled, keep a bounded fallback for keyboard navigation and missed events.
struct LobbyScanSchedule {
    private var visibleSize: CGSize?
    private var lastScan = Date.distantPast
    private var activeUntil = Date.distantPast
    private var pendingClick = false
    private(set) var generation = 0

    mutating func clicked() {
        guard visibleSize != nil else { return }
        pendingClick = true
        generation &+= 1
    }

    mutating func due(size:CGSize?, at now:Date, busy:Bool, settling:Bool, confirming:Bool) -> Bool {
        if size != visibleSize {
            visibleSize = size
            generation &+= 1
            pendingClick = false
            lastScan = .distantPast
            activeUntil = now.addingTimeInterval(3)
        }
        guard size != nil, !busy else { return false }
        let elapsed = now.timeIntervalSince(lastScan)
        // Coalesce repeated clicks. A second scan catches the end of the
        // selection animation even if the first one still saw the old name.
        let interval:TimeInterval = pendingClick ? 0.35 :
            (now < activeUntil || settling || confirming ? 0.7 : 6)
        guard elapsed >= interval else { return false }
        if pendingClick { activeUntil = now.addingTimeInterval(1.5); pendingClick = false }
        lastScan = now
        return true
    }
}

/// Recognises the deck currently highlighted on Hearthstone's tournament deck-select screen.
/// Decks can be switched there without any Decks.log line, so this is a screen-OCR fallback:
/// the selected deck's name appears twice (the tile + below the hero portrait), others once.
enum DeckSelectOCR {
    private static var permissionRequested = false

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Ask macOS once per launch for Screen Recording; without this the newly signed app
    /// never appears as a candidate in the system permission prompt.
    static func requestPermissionIfNeeded() {
        guard !CGPreflightScreenCaptureAccess(), !permissionRequested else { return }
        permissionRequested = true
        _ = CGRequestScreenCaptureAccess()
    }

    struct Scan {
        let name:String?
        let reading:LadderReading?
    }

    static func scan(known:[String]) async -> Scan? {
        await Task.detached(priority:.utility) { () -> Scan? in
            guard let cg = await captureWindow(preferMemory:true) else { return nil }
            return Scan(name:recognize(cg,known:known),reading:LobbyVision.read(cg))
        }.value
    }

    private static func recognize(_ cg:CGImage,known:[String]) -> String? {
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

    static func captureWindow(preferMemory:Bool = false) async -> CGImage? {
        // Use the proven screencapture path (ScreenCaptureKit's screenshot path aborted in this
        // app). Never attempt a capture while permission is missing: the preflight guard avoids
        // repeated prompts.
        let pre = CGPreflightScreenCaptureAccess()
        guard pre, let window = hearthstoneWindow() else { return nil }
        // Read only Hearthstone's own
        // window at Retina resolution, without launching a PNG encoder.
        // Keep the existing fallback for systems that return no usable image.
        if preferMemory, let image = CGWindowListCreateImage(.null,.optionIncludingWindow,window,.boundsIgnoreFraming),
           image.width >= 700, image.height >= 450 { return image }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png").path
        defer { try? FileManager.default.removeItem(atPath:path) }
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
