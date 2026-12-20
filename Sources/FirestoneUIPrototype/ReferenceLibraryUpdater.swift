import CryptoKit
import Foundation
import SwiftUI

enum ReferenceLibraryCache {
    static let directoryURL: URL = {
        if CommandLine.arguments.contains("--backend-self-test") || CommandLine.arguments.contains("--integration-check") {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Firestone-check-"+UUID().uuidString)
            try? FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
            return temp
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let dir = base.appendingPathComponent("FirestoneUIPrototype", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var libraryURL: URL { directoryURL.appendingPathComponent("reference_library.json") }
}

enum ReferencePoolBuildError: LocalizedError {
    case invalidSetData(String)
    case invalidCards(String)
    case emptyPool(String)

    var errorDescription: String? {
        switch self {
        case .invalidSetData(let detail): return "Invalid reference-data set data: \(detail)"
        case .invalidCards(let detail): return "Invalid cards_enUS data: \(detail)"
        case .emptyPool(let name): return "Updated \(name) pool was empty; keeping the previous snapshot."
        }
    }
}

/// Swift port of tools/build_reference_library.py, using the latest
/// @firestone-hs/reference-data sets + cards_enUS instead of a bundled snapshot.
enum ReferencePoolBuilder {
    struct SetLayout {
        let names: [String: String]
        let wild: [String]
        let standard: [String]
        let arena: [String]
    }

    struct RawCard: Decodable {
        let id: String
        let dbfId: Int?
        let name: String?
        let set: String?
        let type: String?
        let cost: Int?
        let attack: Int?
        let health: Int?
        let armor: Int?
        let text: String?
        let rarity: String?
        let classes: [String]?
        let spellSchool: String?
        let races: [String]?
        let mechanics: [String]?
        let additionalCosts: [String: Int]?
        let collectible: Bool?
        let battlegroundsHero: Bool?
        let battlegroundsHeroSkin: Bool?
        let techLevel: Int?
        let isBaconPool: Bool?
        let tags: [String: Int]?
    }

    private static let allowedTypes: Set<String> = ["Minion", "Spell", "Weapon", "Location"]

    private static func firstGroup(_ pattern: String, in text: String,
                                   options: NSRegularExpression.Options = [.dotMatchesLineSeparators]) -> String? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let ns = text as NSString
        guard let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        let r = m.range(at: 1)
        guard r.location != NSNotFound else { return nil }
        return ns.substring(with: r)
    }

    private static func allGroups(_ pattern: String, in text: String,
                                  options: NSRegularExpression.Options = [.dotMatchesLineSeparators]) -> [String] {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        return rx.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return nil }
            return ns.substring(with: m.range(at: 1))
        }
    }

    private static func stringLiterals(_ body: String) -> [String] {
        allGroups("['\"`]([^'\"`]+)['\"`]", in: body)
    }

    /// reference-sets.js defines standardBaseSets / arenaBaseSets and expands each base with
    /// the set whose miniSetFor points at it. wildSets is the id of every entry in exports.sets.
    static func parseSetLayout(_ js: String) throws -> SetLayout {
        guard let start = js.range(of: "exports.sets = [") else {
            throw ReferencePoolBuildError.invalidSetData("exports.sets not found")
        }
        guard let end = js.range(of: "];", range: start.upperBound..<js.endIndex) else {
            throw ReferencePoolBuildError.invalidSetData("exports.sets closing bracket not found")
        }
        let block = String(js[start.upperBound..<end.lowerBound])
        guard let rx = try? NSRegularExpression(pattern: "\\{([^{}]*)\\}", options: [.dotMatchesLineSeparators]) else {
            throw ReferencePoolBuildError.invalidSetData("set object regex")
        }
        let ns = block as NSString
        var names: [String: String] = [:]
        var ids: [String] = []
        var children: [String: [String]] = [:]
        for m in rx.matches(in: block, range: NSRange(location: 0, length: ns.length)) {
            guard m.numberOfRanges > 1 else { continue }
            let inner = ns.substring(with: m.range(at: 1))
            guard let id = firstGroup("id:\\s*['\"]([^'\"]+)['\"]", in: inner) else { continue }
            if let name = firstGroup("name:\\s*'([^']*)'", in: inner)
                ?? firstGroup("name:\\s*\"([^\"]*)\"", in: inner)
                ?? firstGroup("name:\\s*`([^`]*)`", in: inner) {
                names[id] = name
            }
            if !ids.contains(id) { ids.append(id) }
            if let base = firstGroup("miniSetFor:\\s*['\"]([^'\"]+)['\"]", in: inner) {
                children[base, default: []].append(id)
            }
        }
        guard !ids.isEmpty else { throw ReferencePoolBuildError.invalidSetData("no set objects parsed") }

        guard let standardBody = firstGroup("const standardBaseSets = \\[(.*?)\\];", in: js) else {
            throw ReferencePoolBuildError.invalidSetData("standardBaseSets not found")
        }
        guard let arenaBody = firstGroup("const arenaBaseSets = \\[(.*?)\\];", in: js) else {
            throw ReferencePoolBuildError.invalidSetData("arenaBaseSets not found")
        }
        let standardBases = stringLiterals(standardBody)
        let arenaBases = stringLiterals(arenaBody)

        func expand(_ bases: [String]) -> [String] {
            var result: [String] = []
            var seen = Set<String>()
            for base in bases {
                if seen.insert(base).inserted { result.append(base) }
                for mini in children[base] ?? [] where seen.insert(mini).inserted { result.append(mini) }
            }
            return result
        }
        return SetLayout(names: names, wild: ids, standard: expand(standardBases), arena: expand(arenaBases))
    }

    static func build(cardsData: Data, setsJS: String, version: String,
                      existingSetNames: [String: String]) throws -> RefLibrary {
        let layout = try parseSetLayout(setsJS)
        let raw: [RawCard]
        do { raw = try JSONDecoder().decode([RawCard].self, from: cardsData) }
        catch { throw ReferencePoolBuildError.invalidCards(error.localizedDescription) }

        var byDbf: [Int: RawCard] = [:]
        for c in raw { if let d = c.dbfId { byDbf[d] = c } }

        var setNames = existingSetNames
        for (id, name) in layout.names { setNames[id] = name }
        let wild = Set(layout.wild)
        let standard = Set(layout.standard)
        let arena = Set(layout.arena)

        var cards: [RefCard] = []
        var seenCards = Set<String>()
        for c in raw {
            guard c.collectible == true, let type = c.type, allowedTypes.contains(type) else { continue }
            let st = (c.set ?? "").lowercased()
            guard wild.contains(st), seenCards.insert(c.id).inserted else { continue }
            cards.append(RefCard(
                id: c.id, name: c.name ?? c.id, set: st, setName: setNames[st] ?? c.set ?? st,
                type: type, cost: c.cost, attack: c.attack, health: c.health, text: c.text,
                rarity: c.rarity, classes: c.classes, spellSchool: c.spellSchool, races: c.races,
                mechanics: c.mechanics, runeCosts: c.additionalCosts,
                isStandard: standard.contains(st), isWild: true, isArena: arena.contains(st)))
        }

        var heroes: [RefHero] = []
        for c in raw {
            guard c.set == "Battlegrounds", c.type == "Hero", c.battlegroundsHero == true,
                  c.battlegroundsHeroSkin != true else { continue }
            var hp: RefHeroPower? = nil
            if let hpDbf = c.tags?["HERO_POWER"], let power = byDbf[hpDbf] {
                hp = RefHeroPower(name: power.name, text: power.text ?? "", cost: power.cost)
            }
            heroes.append(RefHero(id: c.id, name: c.name ?? c.id, health: c.health ?? 30,
                                  armor: c.armor ?? 0, classes: c.classes ?? ["NEUTRAL"], heroPower: hp))
        }

        var trinkets: [RefTrinket] = []
        for c in raw where c.set == "Battlegrounds" && c.type == "Battleground_trinket" {
            trinkets.append(RefTrinket(id: c.id, name: c.name ?? c.id, text: c.text ?? "", cost: c.cost,
                                       slot: c.spellSchool == "GREATER_TRINKET" ? "Greater" : "Lesser",
                                       isBaconPool: c.isBaconPool ?? false, mechanics: c.mechanics ?? []))
        }

        var minions: [RefMinion] = []
        for c in raw where c.set == "Battlegrounds" && c.type == "Minion" {
            if c.techLevel == nil && !(c.isBaconPool ?? false) { continue }
            minions.append(RefMinion(id: c.id, name: c.name ?? c.id, text: c.text ?? "",
                                     tier: c.techLevel ?? 1, attack: c.attack ?? 0, health: c.health ?? 1,
                                     races: c.races ?? [], isBaconPool: c.isBaconPool ?? false,
                                     mechanics: c.mechanics ?? []))
        }
        guard !cards.isEmpty else { throw ReferencePoolBuildError.emptyPool("cards") }
        guard !heroes.isEmpty else { throw ReferencePoolBuildError.emptyPool("heroes") }
        guard !trinkets.isEmpty else { throw ReferencePoolBuildError.emptyPool("trinkets") }
        guard !minions.isEmpty else { throw ReferencePoolBuildError.emptyPool("minions") }

        let digest = SHA256.hash(data: cardsData).map { String(format: "%02x", $0) }.joined()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let counts: [String: Int] = [
            "cards": cards.count, "standard": cards.filter { $0.isStandard }.count,
            "arena": cards.filter { $0.isArena }.count, "heroes": heroes.count,
            "trinkets": trinkets.count, "trinketsCurrent": trinkets.filter { $0.isBaconPool }.count,
            "minions": minions.count, "minionsCurrent": minions.filter { $0.isBaconPool }.count
        ]
        let meta = RefMeta(
            source: "@firestone-hs/reference-data@\(version)",
            cardsJsonSha256: digest,
            cardsUrl: "https://static.zerotoheroes.com/data/cards/cards_enUS.gz.json",
            generated: formatter.string(from: Date()),
            definitions: [
                "card": "collectible && type in Minion/Spell/Weapon/Location and set in reference-data wildSets; Standard/Arena via standardSets/arenaSets",
                "hero": "set=Battlegrounds, type=Hero, battlegroundsHeroSkin falsy, battlegroundsHero truthy",
                "trinket": "set=Battlegrounds, type=Battleground_trinket; slot from spellSchool LESSER_TRINKET/GREATER_TRINKET",
                "minion": "set=Battlegrounds, type=Minion, with techLevel (isBaconPool marks current pool)"
            ],
            counts: counts, standardSets: layout.standard, arenaSets: layout.arena,
            wildSets: layout.wild)
        return RefLibrary(meta: meta, setNames: setNames, cards: cards, heroes: heroes,
                          trinkets: trinkets, minions: minions)
    }
}

enum ReferenceUpdateError: LocalizedError {
    case badResponse(URL, Int)
    case missingVersion
    case missingSetFile

    var errorDescription: String? {
        switch self {
        case .badResponse(let url, let code): return "HTTP \(code) from \(url.host ?? url.absoluteString)"
        case .missingVersion: return "Could not determine the latest @firestone-hs/reference-data version"
        case .missingSetFile: return "Could not download reference-sets.js from any mirror"
        }
    }
}

@MainActor
final class ReferenceLibraryAutoUpdater: ObservableObject {
    static let shared = ReferenceLibraryAutoUpdater()
    static let checkInterval: TimeInterval = 24 * 60 * 60
    private static let enabledKey = "referenceAutoUpdate.enabled"
    private static let lastCheckedKey = "referenceAutoUpdate.lastChecked"
    private static let lastUpdatedKey = "referenceAutoUpdate.lastUpdated"

    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey) }
    }
    @Published private(set) var isUpdating = false
    @Published private(set) var lastChecked: Date?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var statusMessage = "Card pools not checked yet"
    @Published private(set) var lastError: String?
    private var loopTask: Task<Void, Never>?

    private init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.enabledKey) == nil { defaults.set(true, forKey: Self.enabledKey) }
        enabled = defaults.bool(forKey: Self.enabledKey)
        lastChecked = (defaults.object(forKey: Self.lastCheckedKey) as? Double).map { Date(timeIntervalSince1970: $0) }
        lastUpdated = (defaults.object(forKey: Self.lastUpdatedKey) as? Double).map { Date(timeIntervalSince1970: $0) }
        if lastChecked != nil { statusMessage = "Card pools up to date" }
        if lastUpdated == nil, let attrs = try? FileManager.default.attributesOfItem(atPath: ReferenceLibraryCache.libraryURL.path),
           let mod = attrs[.modificationDate] as? Date { lastUpdated = mod }
    }

    var nextCheck: Date? { lastChecked.map { $0.addingTimeInterval(Self.checkInterval) } }

    func start(library: ReferenceLibraryBackend) async {
        await autoUpdateIfNeeded(library: library)
        guard loopTask == nil else { return }
        loopTask = Task { [weak self, weak library] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60 * 60 * 1_000_000_000)
                guard !Task.isCancelled, let self, let library else { return }
                await self.autoUpdateIfNeeded(library: library)
            }
        }
    }

    func autoUpdateIfNeeded(library: ReferenceLibraryBackend) async {
        guard enabled else { return }
        if let lastChecked, Date().timeIntervalSince(lastChecked) < Self.checkInterval { return }
        await checkNow(library: library)
    }

    func checkNow(library: ReferenceLibraryBackend) async {
        guard !isUpdating else { return }
        isUpdating = true
        lastError = nil
        statusMessage = "Checking for card pool updates…"
        defer { isUpdating = false }

        do {
            let oldSource = library.data?.meta.source
            let report = try await Self.downloadAndBuild(existingSetNames: library.data?.setNames ?? [:])
            try Self.save(report.library)
            library.applyUpdatedLibrary(report.library)
            let now = Date()
            lastChecked = now
            lastUpdated = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.lastCheckedKey)
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.lastUpdatedKey)
            let counts = report.library.meta.counts ?? [:]
            statusMessage = report.library.meta.source == oldSource
                ? "Card pools refreshed · \(report.library.meta.source) · Cards \(counts["cards"] ?? 0), Standard \(counts["standard"] ?? 0), Arena \(counts["arena"] ?? 0)"
                : "Updated to \(report.library.meta.source) · Cards \(counts["cards"] ?? 0), Standard \(counts["standard"] ?? 0), Arena \(counts["arena"] ?? 0)"
        } catch {
            lastError = error.localizedDescription
            statusMessage = "Card pool update failed — keeping the current snapshot"
        }
    }

    private struct UpdateReport { let library: RefLibrary }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 300
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: config)
    }()

    private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ReferenceUpdateError.badResponse(url, http.statusCode)
        }
        return data
    }

    private static func downloadAndBuild(existingSetNames: [String: String]) async throws -> UpdateReport {
        var version: String = ""
        let metaData = try await get(URL(string: "https://registry.npmjs.org/@firestone-hs/reference-data/latest")!)
        if let obj = try? JSONSerialization.jsonObject(with: metaData) as? [String: Any],
           let v = obj["version"] as? String { version = v }
        guard !version.isEmpty else { throw ReferenceUpdateError.missingVersion }

        var setsJS: String? = nil
        for host in ["https://cdn.jsdelivr.net/npm", "https://unpkg.com"] {
            if let url = URL(string: "\(host)/@firestone-hs/reference-data@\(version)/dist/models/reference-cards/reference-sets.js"),
               let data = try? await get(url), let text = String(data: data, encoding: .utf8),
               text.contains("exports.sets = [") { setsJS = text; break }
        }
        guard let setsJS else { throw ReferenceUpdateError.missingSetFile }
        let cardsURL = URL(string: "https://static.zerotoheroes.com/data/cards/cards_enUS.gz.json")!
        let cardsData = try await get(cardsURL)
        let library = try ReferencePoolBuilder.build(cardsData: cardsData, setsJS: setsJS,
                                                      version: version, existingSetNames: existingSetNames)
        return UpdateReport(library: library)
    }

    private static func save(_ library: RefLibrary) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(library)
        try FileManager.default.createDirectory(at: ReferenceLibraryCache.directoryURL, withIntermediateDirectories: true)
        try data.write(to: ReferenceLibraryCache.libraryURL, options: .atomic)
    }
}
