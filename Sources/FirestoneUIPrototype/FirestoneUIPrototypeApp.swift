import AppKit
import SwiftUI

@main
struct FirestoneUIPrototypeApp: App {
    @StateObject private var store = PrototypeStore()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Firestone UI Prototype") {
            ShellView()
                .environmentObject(store)
                .frame(minWidth: 980, minHeight: 680)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 860)
        .commands {
            CommandMenu("Navigate") {
                Button("Back") { store.back() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(store.backStack.isEmpty)
                Divider()
                ForEach(AppSection.allCases) { section in
                    Button(section.title) { store.select(section: section) }
                }
            }
        }
    }
}
