import Foundation
import SwiftUI

@MainActor
final class PrototypeStore: ObservableObject {
    struct Route: Equatable {
        let section: AppSection
        let tab: String
    }

    @Published var section: AppSection
    @Published private var selectedTabBySection: [AppSection: String]
    @Published var backStack: [Route] = []
    @Published var toast: String?
    @Published var query = ""

    init() {
        let args = CommandLine.arguments
        // Launch on the tracker client's Constructed › My Decks landing page.
        var start = AppSection.constructed
        if let index = args.firstIndex(of: "--section"), args.indices.contains(index + 1),
           let parsed = AppSection(rawValue: args[index + 1]) {
            start = parsed
        }
        var tabs: [AppSection: String] = [:]
        for section in AppSection.allCases { tabs[section] = section.preferredTab }
        if let index = args.firstIndex(of: "--tab"), args.indices.contains(index + 1) {
            let wanted = args[index + 1]
            if AppSection.allCases.contains(where: { $0.tabs.contains(where: { $0.id == wanted }) }) {
                tabs[start] = wanted
            }
        }
        self.section = start
        self.selectedTabBySection = tabs
        if args.contains("--debug-nav") {
            print("NAV DEBUG section=\(start.rawValue) tab=\(tabs[start] ?? "nil") args=\(args)")
        }
    }

    var tabs: [PageTab] { section.tabs }

    var activeTabID: String { selectedTabBySection[section] ?? section.preferredTab }

    var activeTab: PageTab {
        section.tabs.first(where: { $0.id == activeTabID }) ?? section.tabs[0]
    }

    var openSettings:(() -> Void)?
    func select(section next: AppSection) {
        if next == .general, let openSettings { openSettings(); return }
        guard next != section else { return }
        backStack.append(Route(section: section, tab: activeTabID))
        section = next
    }

    func selectTab(_ tab: PageTab) {
        guard tab.id != activeTabID else { return }
        backStack.append(Route(section: section, tab: activeTabID))
        selectedTabBySection[section] = tab.id
    }

    func back() {
        guard let previous = backStack.popLast() else { return }
        selectedTabBySection[previous.section] = previous.tab
        section = previous.section
    }

    func flash(_ message: String) {
        toast = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if toast == message { toast = nil }
        }
    }
}
