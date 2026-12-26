#!/bin/bash
# Dispatch only within the test app. Requires a macOS desktop session.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ln -s "$bin/FirestoneUIPrototype_FirestoneUIPrototype.bundle" "$tmp/"
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" > "$tmp/objects"
cat > "$tmp/Test.swift" <<'SWIFT'
import AppKit
@testable import FirestoneUIPrototype

// Requires network access. Uses public Firestone samples without uploading local records.
@main @MainActor struct CommunityCheck {
    static func main() async throws {
        _ = NSApplication.shared
        let lib = ReferenceLibraryBackend()
        await lib.loadIfNeeded()
        let summary = CollectionSummary(lib.cards, [:], golden:false)
        precondition(summary.total.required > 0 && summary.total.owned == nil)
        for feed in BGCommunityFeed.allCases {
            let (batch,stale) = try await feed.read(refresh:true)
            let count = batch.rows.count + batch.games.count
            print("Feed",feed,count,"stale",stale); fflush(stdout)
            precondition(count > 0 && !stale)
            print("PASS",feed,count)
        }
        let tier = ArenaTierListBackend()
        for mode in ["Underground Arena","Arena"] {
            tier.arenaType = mode
            await tier.loadIfNeeded(refresh:true)
            precondition(tier.totalGames > 0 && tier.rows.count == Set(tier.rows.map(\.id)).count)
            precondition(tier.rows.allSatisfy { (0...100).contains($0.winrate) && $0.winsProfile.count == 13 })
            print("PASS",mode,tier.rows.count)
        }
        tier.community = false
        precondition(tier.updated.isEmpty)
        let decks = ArenaHighWinsBackend()
        await decks.loadIfNeeded(refresh:true)
        precondition(!decks.rows.isEmpty)
        for run in decks.rows {
            let deck = LiveDeck.decode(run.code ?? "",name:"Arena")
            precondition(deck?.cards.values.reduce(0,+) == 30)
        }
        let candidate = decks.filteredRows.first!
        let keys = LiveDeck.decode(candidate.code ?? "",name:"check")!.cards.keys
        decks.cardsFilter = Set(keys.prefix(2))
        precondition(decks.filteredRows.contains(candidate))
        precondition(decks.filteredRows.allSatisfy {
            guard let deck = LiveDeck.decode($0.code ?? "",name:"check") else { return false }
            return decks.cardsFilter.isSubset(of:deck.cards.keys)
        })
        print("PASS decks",decks.rows.count,"multi-filter",decks.filteredRows.count); fflush(stdout)
        let cards = ArenaCardStatsBackend()
        cards.attachCards(lib.cards)
        await cards.loadFirestoneStatsIfNeeded()
        let all = cards.filteredRows.count
        cards.cardClassFilter = "Only neutral"
        let neutral = cards.filteredRows.count
        cards.cardClassFilter = "Exclude neutral"
        precondition(neutral > 0 && neutral + cards.filteredRows.count == all && !cards.played.isEmpty)
        print("PASS cards",all,"neutral",neutral,"played",cards.played.count)
        let legends = ArenaLegendariesBackend()
        await legends.load(cards:lib.cards,arenaType:"Underground Arena",patch:"最近补丁",classFilter:"All classes")
        precondition(!legends.rows.isEmpty)
        print("PASS legendary packages",legends.rows.count)
    }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check
