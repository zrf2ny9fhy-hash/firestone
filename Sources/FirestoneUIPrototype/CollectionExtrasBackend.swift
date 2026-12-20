import Foundation
import SwiftUI

struct CollectionCoinItem: Identifiable, Hashable {
    let id: Int
    let name: String
    let description: String
}

@MainActor
final class CollectionExtrasBackend: ObservableObject {
    @Published var cardBackFilter = "All"
    @Published var coinFilter = "All"
    @Published var isLoading = false

    let cardBackFilterOptions = ["All", "Owned", "Missing", "Seasonal"]
    let coinFilterOptions = ["All", "Owned", "Missing"]
    let cardBackOwned = 138
    let cardBackTotal = 258
    let coinOwned = 14
    let coinTotal = 20
    let coins: [CollectionCoinItem] = (0..<20).map { index in
        .init(id: index, name: "The Coin", description: "Gain 1 Mana Crystal this turn only.")
    }

    var cardBackCount: Int {
        switch cardBackFilter {
        case "Owned": return cardBackOwned
        case "Missing": return cardBackTotal - cardBackOwned
        default: return cardBackTotal
        }
    }

    func loadIfNeeded() async {
        guard !isLoading else { return }
        isLoading = true
        try? await Task.sleep(nanoseconds: 70_000_000)
        isLoading = false
    }
}
