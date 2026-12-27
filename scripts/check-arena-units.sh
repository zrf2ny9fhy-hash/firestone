#!/bin/bash
# Offline test of Arena draft and match counters. All URLs are intercepted in this test process.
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
final class Offline:URLProtocol {
  override class func canInit(with request:URLRequest) -> Bool { true }
  override class func canonicalRequest(for request:URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    let data:String
    if url.path.contains("/draft/") {
      data = #"{"context":"mage-hero_08bp","lastUpdateDate":"2026-01-02T00:00:00Z","dataPoints":6,"stats":[{"cardId":"A","statsByWins":{"0":{"offered":4,"picked":1},"4":{"offered":2,"picked":1}}},{"cardId":"B","statsByWins":{"0":{"offered":2,"picked":1},"6":{"offered":2,"picked":0}}}]}"#
    } else if url.path.contains("/cards/") {
      data = #"{"context":"mage","lastUpdated":"2026-01-01T00:00:00Z","stats":[{"cardId":"A","stats":{"decksWithCard":3,"decksWithCardThenWin":1,"inStartingDeck":9,"played":2,"keptInMulligan":2,"drawnBeforeMulligan":5,"inHandAfterMulligan":4,"inHandAfterMulliganThenWin":3}}]}"#
    } else {
      client?.urlProtocol(self,didFailWithError:URLError(.notConnectedToInternet))
      return
    }
    client?.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
    let now = Date()
    let input = data.replacingOccurrences(of:"2026-01-02T00:00:00Z",with:now.ISO8601Format())
                    .replacingOccurrences(of:"2026-01-01T00:00:00Z",with:now.addingTimeInterval(-3600).ISO8601Format())
    client?.urlProtocol(self,didLoad:Data(input.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
@main @MainActor struct Units {
 static func main() async {
    precondition(URLProtocol.registerClass(Offline.self))
    _ = NSApplication.shared
    let b = ArenaCardStatsBackend(readFeed:{ try await URLSession.shared.data(for:$0) })
    b.classFilter = "Mage"
    await b.loadFirestoneStatsIfNeeded(force:true)
    precondition(b.sourceSummary.contains("提供 6 次") && b.sourceSummary.contains("选取 2 次"))
    let a = b.filteredRows.first { $0.id == "A" }!
    precondition(a.pickRate == 25 && a.pickRate6Plus == nil)
    precondition(a.totalGames == 3 && abs(a.deckWR! - 100.0/3.0) < 0.001)
    precondition(b.filteredRows.first { $0.id == "B" }!.pickRate6Plus == 0)
    precondition(!b.cardUpdated.isEmpty && b.updated != b.cardUpdated)
    let display = FirestoneDraft.adapt(label:"Firestone 普通",classes:[],classDate:"",cards:b.firestoneRows!,offersDate:b.updated,gamesDate:b.cardUpdated)
    let run = DraftRun(id:"sample",season:"",mode:"Arena",heroClass:"Mage")
    let metric = display.metrics("A",run:run)
    precondition(metric.keptPct == 40 && metric.mulliganWR == 75)
    precondition(display.metrics("B",run:run).keptPct == nil)
    precondition(metric.pickRate == 25 && metric.winRate == a.deckWR && metric.deckImpact == nil)
    precondition(display.metrics("B",run:run).sixCount == 2 && display.metrics("B",run:run).highWinPickRate == 0)
    await b.loadFirestoneStatsIfNeeded()
    precondition(b.sourceSummary.contains("提供 6 次") && b.sourceSummary.contains("选取 2 次"))
    b.classFilter = "Druid"
    await b.loadFirestoneStatsIfNeeded(force:true)
    precondition(b.firestoneRows == nil && b.sourceSummary.contains("本机对局") && b.cardUpdated.isEmpty)
    print("PASS independent offline test for draft units, win rates, class scope, date, fallback, cache and no cross-class results")
 }
}
SWIFT
swiftc -parse-as-library -target "$(uname -m)-apple-macosx13.0" -I "$bin/Modules" \
  "$tmp/Test.swift" -Xlinker -filelist -Xlinker "$tmp/objects" -o "$tmp/check"
"$tmp/check" --ui-check --integration-check "$@"
