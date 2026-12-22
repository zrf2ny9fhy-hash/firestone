import SwiftUI

struct BGHeroStrategyFile: Decodable {
  struct Tip: Decodable {
    let summary: String?
    let description: String?
    let author: String?
    let language: String?
  }
  struct Hero: Decodable {
    let cardId: String
    let tips: [Tip]?
  }
  struct Curve: Decodable {
    let id: String?
    let name: String?
    let notes: String?
  }
  let heroes: [Hero]?
  let curves: [Curve]?
}

/// Firestone's batttlegrounds hero strategy tips
/// (static.zerotoheroes.com/.../bgs-hero-strategies.gz.json).
@MainActor final class BGStrategyStore: ObservableObject {
  static let shared = BGStrategyStore()
  static var fileURL: URL { ReferenceLibraryCache.directoryURL.appendingPathComponent("bgs-hero-strategies.json") }
  @Published private(set) var tips: [String: String] = [:]
  @Published private(set) var curves: [String] = []

  private init() { reload() }

  func reload() {
    guard let data = try? Data(contentsOf: Self.fileURL),
          let file = try? JSONDecoder().decode(BGHeroStrategyFile.self, from: data) else { return }
    var next = [String: String]()
    for hero in file.heroes ?? [] {
      let tip = hero.tips?.first(where: { ($0.language ?? "").lowercased().hasPrefix("en") })
        ?? hero.tips?.first
      if let s = tip?.summary, !s.isEmpty { next[hero.cardId] = s }
    }
    tips = next
    curves = (file.curves ?? []).compactMap { $0.name }
  }
}
