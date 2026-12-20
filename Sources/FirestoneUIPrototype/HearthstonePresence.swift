import AppKit

/// Lightweight first-pass probe for the Hearthstone client window/process.
/// This is the trigger for the deck-select plugin page; full screen-content OCR
/// (e.g. "选择套牌" vs main menu) is still a later step.
enum HearthstonePresence {
    static func isRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { app in
            let n = (app.localizedName ?? "").lowercased()
            let p = (app.bundleURL?.lastPathComponent ?? "").lowercased()
            return n == "hearthstone" || p == "hearthstone.app"
        }
    }
}
