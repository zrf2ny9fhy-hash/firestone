import Foundation

@MainActor
enum BackendSelfTest {
    static func run() async -> Bool {
        var failures: [String] = []
        let backend = ConstructedBackend()
        await backend.reload()
        if backend.decks.count != 16 { failures.append("expected 16 decks, got \(backend.decks.count)") }
        if backend.isLoading { failures.append("still loading after reload") }
        if backend.loadError != nil { failures.append("unexpected load error") }

        backend.query = "Rainbow"
        if backend.filteredDecks.count != 2 { failures.append("Rainbow search expected 2, got \(backend.filteredDecks.count)") }
        if !backend.filteredDecks.allSatisfy({ $0.deckName.contains("Rainbow") }) { failures.append("search leak") }

        backend.clearFilters()
        backend.timeFilter = "Past 30 days"
        backend.formatFilter = "Standard"
        if backend.filteredDecks.isEmpty { failures.append("time+format filter unexpectedly empty") }
        if !backend.filteredDecks.allSatisfy({ $0.daysAgo <= 30 && $0.format == "Standard" }) {
            failures.append("time+format filter returned a non-matching deck")
        }

        backend.clearFilters()
        backend.query = "__no_such_deck__"
        if !backend.filteredDecks.isEmpty { failures.append("empty query expected zero results") }
        backend.clearFilters()
        if backend.filteredDecks.count != 16 { failures.append("clearFilters did not restore 16") }

        if !failures.isEmpty {
            for failure in failures { print("FAIL: \(failure)") }
            return false
        }
        print("reload=16 decks; search(Rainbow)=2; time+format filter applied; empty query=0; clearFilters restored 16")
        return true
    }
}
