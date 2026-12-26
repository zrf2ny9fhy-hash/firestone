#!/bin/bash
# Opt-in check of the public Firestone constructed decks by format, rank and period.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build >&2
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ln -s "$bin/FirestoneUIPrototype_FirestoneUIPrototype.bundle" "$tmp/"
grep -v 'FirestoneUIPrototypeApp.swift.o' "$bin/FirestoneUIPrototype.product/Objects.LinkFileList" > "$tmp/objects"
cat > "$tmp/Test.swift" <<'SWIFT'
import AppKit
@testable import FirestoneUIPrototype

@main @MainActor struct MetaScopeCheck {
  static func main() async {
    _ = NSApplication.shared
    UserDefaults.standard.register(defaults:["stats.source":"Firestone"])
    let backend = ConstructedMetaBackend()
    guard !backend.custom else { print("Configured custom source, skipping public test"); exit(2) }
    var failures = 0
    for format in backend.formatOptions {
      for rank in backend.rankOptions {
        for period in backend.patchOptions {
          backend.format = format
          backend.rank = rank
          backend.patch = period
          backend.selectedCards = []
          await backend.loadScope(force:true)
          guard !backend.rows.isEmpty, backend.loadError == nil, !backend.sourceLabel.contains("失败"),
                backend.rows.allSatisfy({ $0.detail.format == (format == "标准模式" ? "Standard" : "Wild") && (0...100).contains($0.winrate) })
          else { print("FAIL",backend.scope,backend.sourceLabel); failures += 1; fflush(stdout); continue }
          if let sample = backend.filteredRows.first {
            backend.selectedCards = Set(sample.cardIDs.prefix(2))
            precondition(!backend.selectedCards.isEmpty && backend.filteredRows.contains(sample))
            precondition(backend.filteredRows.allSatisfy { backend.selectedCards.isSubset(of:$0.cardIDs) })
            backend.conservativeWinrate = true
            precondition(backend.displayedRate(sample) <= sample.winrate)
            backend.conservativeWinrate = false
          }
          print("PASS",backend.scope,backend.rows.count,backend.cardOptions.count); fflush(stdout)
        }
      }
    }
    exit(failures == 0 ? 0 : 1)
  }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check --integration-check "$@"
