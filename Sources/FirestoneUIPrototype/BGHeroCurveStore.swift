import SwiftUI
import Combine

/// One "recommended curve" line (e.g. Best / Most played) for a hero.
/// `turns` lists first turns reaching each tier, starting at Tier 2.
struct BGHeroCurveLine: Codable, Equatable {
  var turns: [Int]
  var vsAverage: Double?
  var playedPercent: Double?
}

/// A hero-specific recommended-curve guide. This is the public data interface:
/// the same JSON shape is accepted from the local `hero_curves.json` override
/// file and from an HTTP(S) API URL (see docs/88-HERO-CURVES-DATA-INTERFACE.md).
struct BGHeroCurveGuide: Codable, Equatable, Identifiable {
  var heroId: String
  var fromTier: Int?
  var toTier: Int?
  var best: BGHeroCurveLine?
  var mostPlayed: BGHeroCurveLine?
  /// turn (as string) -> % of games
  var reaches: [String: Double]?
  var notes: String?
  var source: String?
  var id: String {
    "\(heroId)|\(fromTier ?? 0)|\(toTier ?? 0)|\(best?.turns.map(String.init).joined(separator: "-") ?? "")"
  }
}

struct BGHeroCurveFile: Codable {
  var schemaVersion: Int?
  var updatedAt: String?
  var source: String?
  var guides: [BGHeroCurveGuide]?
}

/// Hero-specific recommended curves.
///
/// Source precedence (highest first):
/// 1. local override file  ~/Library/Application Support/FirestoneUIPrototype/hero_curves.json
/// 2. API cache             .../hero_curves.api.json   (fetched from bgHeroCurvesURL)
/// 3. local-derived         automatically computed from BGStore.shared.games (new games auto-recompute)
@MainActor final class BGHeroCurveStore: ObservableObject {
  static let shared = BGHeroCurveStore()
  static var localURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("hero_curves.json") }
  static var apiCacheURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("hero_curves.api.json") }
  static let apiURLKey = "bgHeroCurvesURL"

  @Published private(set) var derived: [String: [BGHeroCurveGuide]] = [:]
  @Published private(set) var localOverride: [String: [BGHeroCurveGuide]] = [:]
  @Published private(set) var apiOverride: [String: [BGHeroCurveGuide]] = [:]
  @Published private(set) var status = "Local games: auto-derived"
  @Published private(set) var lastError: String?

  private var cancellables = Set<AnyCancellable>()
  private var watcher: Timer?
  private var watchedStamps: [String: Date] = [:]

  private init() {
    derive(BGStore.shared.games)
    loadFile(Self.localURL, into: &localOverride)
    loadFile(Self.apiCacheURL, into: &apiOverride)
    BGStore.shared.$games.receive(on: RunLoop.main).sink { [weak self] games in
      self?.derive(games)
    }.store(in: &cancellables)
    let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.reloadIfChanged() }
    }
    RunLoop.main.add(timer, forMode: .common)
    watcher = timer
    // If the user configured an API URL, keep it fresh on store startup too.
    if !(UserDefaults.standard.string(forKey: Self.apiURLKey) ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
      Task { @MainActor [weak self] in await self?.refreshFromAPI() }
    }
  }

  var derivedHeroCount: Int { derived.keys.filter { $0 != "*" }.count }
  func guide(for heroId: String) -> BGHeroCurveGuide? {
    (localOverride[heroId] ?? apiOverride[heroId] ?? derived[heroId])?.first
  }
  func upgradeGuide(hero:String,tier:Int) -> BGHeroCurveGuide {
    for group in [localOverride[hero],apiOverride[hero],derived[hero],derived["*"]] {
      if let value = group?.first(where:{ ($0.fromTier ?? 3) == tier }) { return value }
    }
    return BGHeroCurveGuide(heroId:hero,fromTier:tier,toTier:tier+1,source:"empty")
  }
  func resetLocalOverrides() {
    localOverride = [:]
  }

  /// Watch both the local override file and the API cache. Editing either file
  /// is picked up within 3s without restarting the app.
  private func reloadIfChanged() {
    let fm = FileManager.default
    for (url, kind) in [(Self.localURL, 0), (Self.apiCacheURL, 1)] {
      let stamp = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil
      if watchedStamps[url.path] != stamp {
        watchedStamps[url.path] = stamp
        if stamp != nil {
          if kind == 0 { loadFile(url, into: &localOverride) } else { loadFile(url, into: &apiOverride) }
        } else {
          if kind == 0 { localOverride = [:] } else { apiOverride = [:] }
        }
      }
    }
  }

  private func loadFile(_ url: URL, into target: inout [String: [BGHeroCurveGuide]]) {
    guard let data = try? Data(contentsOf: url), !data.isEmpty else { target = [:]; return }
    do {
      let file = try JSONDecoder().decode(BGHeroCurveFile.self, from: data)
      var next: [String: [BGHeroCurveGuide]] = [:]
      for var g in file.guides ?? [] {
        if g.source == nil { g.source = url == Self.apiCacheURL ? "api" : "local-file" }
        next[g.heroId, default: []].append(g)
      }
      target = next
      lastError = nil
      if !next.isEmpty {
        status = (url == Self.apiCacheURL ? "API" : "Local file") + ": \(next.keys.count) heroes"
      }
    } catch {
      lastError = "\(url.lastPathComponent): \(error.localizedDescription)"
    }
  }

  /// Automatic local data: infer hero-specific tier curves from the user's own
  /// Battlegrounds records (BGStore.games) each time the games list changes.
  private func derive(_ games: [BGGame]) {
    let done = games.filter { $0.placement != nil && !$0.rounds.isEmpty }
    var out: [String: [BGHeroCurveGuide]] = [:]
    var groups = Dictionary(grouping: done, by: \.hero)
    groups["*"] = done
    for (hero, list) in groups {
      // Keep 3 → 4 first for the hero selection summary.
      for target in [4,2,3,5,6,7] {
        var paths: [[Int]: [Int]] = [:]
        var reaches: [Int: Int] = [:]
        for g in list {
          let tiers: [(Int, Int)] = g.rounds.map { r in
            (r.id, r.players.first { $0.id == g.me }?.tier ?? 0)
          }
          func first(_ t: Int) -> Int? { tiers.first { $0.1 >= t }?.0 }
          guard let reached = first(target),let placement = g.placement else { continue }
          let path = (2...target).compactMap(first)
          guard path.count == target-1 else { continue }
          paths[path, default: []].append(placement)
          reaches[reached, default: 0] += 1
        }
        let total = paths.values.reduce(0) { $0 + $1.count }
        guard total > 0 else { continue }
        let all = paths.values.flatMap { $0 }
        let heroAvg = Double(all.reduce(0, +)) / Double(all.count)
        func line(_ turns: [Int], _ places: [Int]) -> BGHeroCurveLine {
          let avg = Double(places.reduce(0, +)) / Double(max(1, places.count))
          return BGHeroCurveLine(turns: turns, vsAverage: avg - heroAvg,
                                 playedPercent: 100 * Double(places.count) / Double(total))
        }
        let most = paths.max { $0.value.count < $1.value.count }
        let best = paths.min { a, b in
          Double(a.value.reduce(0, +)) / Double(a.value.count) < Double(b.value.reduce(0, +)) / Double(b.value.count)
        }
        guard let mostKey = most?.key, let bestKey = best?.key else { continue }
        let guide = BGHeroCurveGuide(
          heroId: hero, fromTier: target-1, toTier: target,
          best: line(bestKey, best?.value ?? []),
          mostPlayed: line(mostKey, most?.value ?? []),
          reaches: Dictionary(uniqueKeysWithValues: reaches.map { (String($0.key), 100 * Double($0.value) / Double(total)) }),
          notes: "\(total) local games", source: "local-derived")
        out[hero,default:[]].append(guide)
      }
    }
    derived = out
  }

  /// Optional HTTP(S) API: GET a JSON document with the same schema as hero_curves.json.
  /// The URL is configured in Battlegrounds settings (bgHeroCurvesURL).
  func refreshFromAPI(urlOverride: String? = nil) async {
    let raw = (urlOverride ?? UserDefaults.standard.string(forKey: Self.apiURLKey) ?? "")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: raw), let scheme = url.scheme, ["http", "https"].contains(scheme) else {
      status = "No API URL configured"
      return
    }
    status = "Fetching API…"
    var req = URLRequest(url: url)
    req.timeoutInterval = 60
    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      let code = (response as? HTTPURLResponse)?.statusCode ?? -1
      guard code == 200 else { throw URLError(.badServerResponse) }
      let file = try JSONDecoder().decode(BGHeroCurveFile.self, from: data)
      try data.write(to: Self.apiCacheURL, options: .atomic)
      loadFile(Self.apiCacheURL, into: &apiOverride)
      status = "API: \(file.guides?.count ?? 0) guides loaded"
      lastError = nil
    } catch {
      lastError = "API: \(error.localizedDescription)"
      status = "API fetch failed"
    }
  }
}
