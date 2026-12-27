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

/// Latest Chinese card data from Blizzard China's official card browser API
/// (webapi.blizzard.cn/hs-cards-api-server). The API card `id` is the card's
/// dbfId, so it can be joined to reference-data (which supplies card ids, sets,
/// mechanics, etc). Names/texts are taken from here, not from cards_enUS.
enum OfficialChineseCardSource {
    struct Entry: Sendable { let name: String; let text: String }
    struct Result: Sendable {
        var cards: [Int: Entry] = [:]

        // Join by DBF ID, never by localized title. A few browser entries
        // contain unresolved values ("造成 点伤害"). Keep the complete field
        // in that case, without giving up the official name or card art.
        mutating func localize(_ source:[ArenaOfficialCard]) -> [ArenaOfficialCard] {
            source.map { input in
                guard let id = input.dbfId else { return input }
                var card = input
                if let entry = cards[id] {
                    let name = entry.name.trimmingCharacters(in:.whitespacesAndNewlines)
                    if !name.isEmpty { card.name = name }
                    let text = entry.text.trimmingCharacters(in:.whitespacesAndNewlines)
                    let incomplete = text.contains("造成 点伤害") || text.contains("造成了 点伤害")
                    if !text.isEmpty && (!incomplete || card.text?.isEmpty != false) { card.text = text }
                }
                if !card.name.isEmpty { cards[id] = Entry(name:card.name,text:card.text ?? "") }
                return card
            }
        }

        var tavern: [Int: BGTavernCard] = [:]
        var art: [Int: OfficialArt] = [:]
        /// Normalized English set name (letters/numbers only) -> Chinese set name.
        var setNames: [String: String] = [:]
    }

    private static let base = "https://webapi.blizzard.cn/hs-cards-api-server/api/web/cards/"
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 300
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return URLSession(configuration: c)
    }()

    private static func request(_ endpoint: String, body: [String: Any]? = nil) async throws -> Any {
        guard let url = URL(string: base + endpoint) else { throw ReferenceUpdateError.officialChinese("bad URL") }
        var req = URLRequest(url: url)
        req.setValue("https://hs.blizzard.cn", forHTTPHeaderField: "Origin")
        req.setValue("https://hs.blizzard.cn/cards/", forHTTPHeaderField: "Referer")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw ReferenceUpdateError.badResponse(url, status) }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func page(_ endpoint: String, body: [String: Any]) async throws -> ([[String: Any]], Int) {
        let obj = try await request(endpoint, body: body) as? [String: Any] ?? [:]
        guard (obj["code"] as? Int) == 0,
              let payload = obj["data"] as? [String: Any],
              let list = payload["list"] as? [[String: Any]] else {
            throw ReferenceUpdateError.officialChinese("unexpected response from " + endpoint)
        }
        return (list, payload["total"] as? Int ?? list.count)
    }

    private static func add(_ list: [[String: Any]], to out: inout [Int: Entry]) {
        for item in list {
            guard let id = item["id"] as? Int, let name = item["name"] as? String, !name.isEmpty else { continue }
            out[id] = Entry(name: name, text: item["text"] as? String ?? "")
        }
    }

    private static func constructedBody(page: Int, set: String) -> [String: Any] {
        ["page": page, "page_size": 200, "class": "all", "mana_cost": [Int](), "sort": "manaCost:asc",
         "set": set, "text_filter": "", "attack": -1, "faction": "", "health": -1, "keyword": "",
         "minion_type": "", "rarity": "", "spell_school": "", "type": ""]
    }

    private static func tavernBody(page: Int) -> [String: Any] {
        ["page": page, "page_size": 200, "bg_card_type": "", "bg_game_mode": "", "minion_type": "",
         "tier": [Int](), "text_filter": "", "attack": -1, "health": -1, "sort": "tier:asc"]
    }

    static func load() async throws -> Result {
        var out = Result()
        for set in ["standard", "wild"] {
            var pageNo = 1
            while true {
                let (list, total) = try await page("constructed", body: constructedBody(page: pageNo, set: set))
                for item in list {
                    if let dbf = item["id"] as? Int, let art = OfficialArt(item) { out.art[dbf] = art }
                }
                add(list, to: &out.cards)
                if pageNo * 200 >= total || list.isEmpty { break }
                pageNo += 1
            }
        }
        do {
            var pageNo = 1
            while true {
                let (list, total) = try await page("tavern", body: tavernBody(page: pageNo))
                for item in list {
                    if let dbf = item["id"] as? Int, let card = BGTavernCard.parse(item) {
                        out.tavern[dbf] = card
                    }
                }
                add(list, to: &out.cards)
                if pageNo * 200 >= total || list.isEmpty { break }
                pageNo += 1
            }
        } catch { throw error }
        // Chinese set names (optional; failure keeps Firestone's English set names).
        if let obj = try? await request("constructed/set") as? [String: Any],
           let payload = obj["data"] as? [String: Any], let groups = payload["list"] as? [[String: Any]] {
            for g in groups {
                for s in (g["subcategories"] as? [[String: Any]] ?? []) {
                    guard let name = s["name"] as? String, let en = s["name_en"] as? String else { continue }
                    let key = en.lowercased().filter { $0.isLetter || $0.isNumber }
                    if !key.isEmpty { out.setNames[key] = name }
                }
            }
        }
        return out
    }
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
                      existingSetNames: [String: String],
                      chinese: OfficialChineseCardSource.Result = OfficialChineseCardSource.Result()) throws -> RefLibrary {
        let layout = try parseSetLayout(setsJS)
        let raw: [RawCard]
        do { raw = try JSONDecoder().decode([RawCard].self, from: cardsData) }
        catch { throw ReferencePoolBuildError.invalidCards(error.localizedDescription) }

        var byDbf: [Int: RawCard] = [:]
        for c in raw { if let d = c.dbfId { byDbf[d] = c } }

        var setNames = existingSetNames
        for (id, name) in layout.names { setNames[id] = name }
        for (id, name) in setNames {
            let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
            if let zh = chinese.setNames[key] { setNames[id] = zh }
        }
        let wild = Set(layout.wild)
        let standard = Set(layout.standard)
        let arena = Set(layout.arena)

        var cards: [RefCard] = []
        var seenCards = Set<String>()
        for c in raw {
            guard c.collectible == true, let type = c.type, allowedTypes.contains(type) else { continue }
            let st = (c.set ?? "").lowercased()
            guard wild.contains(st), seenCards.insert(c.id).inserted else { continue }
            let zh = c.dbfId.flatMap { chinese.cards[$0] }
            cards.append(RefCard(
                id: c.id, name: zh?.name ?? c.name ?? c.id, nameEN: c.name, set: st, setName: setNames[st] ?? c.set ?? st,
                type: type, cost: c.cost, attack: c.attack, health: c.health, text: zh?.text ?? c.text,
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
                let zh = chinese.cards[hpDbf]
                hp = RefHeroPower(name: zh?.name ?? power.name, text: zh?.text ?? power.text ?? "", cost: power.cost)
            }
            let zh = c.dbfId.flatMap { chinese.cards[$0] }
            heroes.append(RefHero(id: c.id, name: zh?.name ?? c.name ?? c.id, health: c.health ?? 30,
                                  armor: c.armor ?? 0, classes: c.classes ?? ["NEUTRAL"], heroPower: hp))
        }

        var trinkets: [RefTrinket] = []
        for c in raw where c.set == "Battlegrounds" && c.type == "Battleground_trinket" {
            let zh = c.dbfId.flatMap { chinese.cards[$0] }
            trinkets.append(RefTrinket(id: c.id, name: zh?.name ?? c.name ?? c.id, text: zh?.text ?? c.text ?? "", cost: c.cost,
                                       slot: c.spellSchool == "GREATER_TRINKET" ? "Greater" : "Lesser",
                                       isBaconPool: c.isBaconPool ?? false, mechanics: c.mechanics ?? []))
        }

        var minions: [RefMinion] = []
        for c in raw where c.set == "Battlegrounds" && c.type == "Minion" {
            if c.techLevel == nil && !(c.isBaconPool ?? false) { continue }
            let zh = c.dbfId.flatMap { chinese.cards[$0] }
            minions.append(RefMinion(id: c.id, name: zh?.name ?? c.name ?? c.id, text: zh?.text ?? c.text ?? "",
                                     tier: c.techLevel ?? 1, attack: c.attack ?? 0, health: c.health ?? 1,
                                     races: c.races ?? [], isBaconPool: c.isBaconPool ?? false,
                                     mechanics: c.mechanics ?? [],
                                     timewarpedCost: c.mechanics?.contains("BACON_TIMEWARPED") == true ? c.cost : nil))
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
            source: "国服官方中文优先 · zhCN 补全 · @firestone-hs/reference-data@\(version)",
            cardsJsonSha256: digest,
            cardsUrl: "https://webapi.blizzard.cn/hs-cards-api-server/api/web/cards/{constructed,tavern}",
            generated: formatter.string(from: Date()),
            definitions: [
                "card": "collectible && type in Minion/Spell/Weapon/Location and set in reference-data wildSets; Standard/Arena via standardSets/arenaSets",
                "hero": "set=Battlegrounds, type=Hero, battlegroundsHeroSkin falsy, battlegroundsHero truthy",
                "trinket": "set=Battlegrounds, type=Battleground_trinket; slot from spellSchool LESSER_TRINKET/GREATER_TRINKET",
                "minion": "set=Battlegrounds, type=Minion, with techLevel (isBaconPool marks current pool)",
                "chinese": "Blizzard China by dbfId, supplemented by cards_zhCN.gz.json; structure from @firestone-hs/reference-data"
            ],
            counts: counts, standardSets: layout.standard, arenaSets: layout.arena,
            wildSets: layout.wild)
        let spells = raw.compactMap { c -> TavernSpell? in
            guard c.type == "Battleground_spell", c.isBaconPool == true, !(c.mechanics ?? []).contains("BACON_TIMEWARPED"),
                  let tier = c.techLevel, let name = c.name else { return nil }
            let zh = c.dbfId.flatMap { chinese.cards[$0] }
            return TavernSpell(id:c.id,name:zh?.name ?? name,tier:tier,cost:c.cost ?? 0,text:zh?.text ?? c.text)
        }
        var artwork = [String:OfficialArt]()
        for (dbf, value) in chinese.art {
            if let card = byDbf[dbf] { artwork[card.id] = value }
        }
        var official = [String:BGTavernCard]()
        for (dbf, value) in chinese.tavern {
            if let card = byDbf[dbf] { official[card.id] = value }
        }
        return RefLibrary(meta: meta, setNames: setNames, cards: cards, heroes: heroes,
                          trinkets: trinkets, minions: minions,tavernSpells:spells,bgOfficial:official,officialArt:artwork)
    }
}

enum ReferenceUpdateError: LocalizedError {
    case badResponse(URL, Int)
    case missingVersion
    case missingSetFile
    case officialChinese(String)

    var errorDescription: String? {
        switch self {
        case .badResponse(let url, let code): return "HTTP \(code) from \(url.host ?? url.absoluteString)"
        case .missingVersion: return "Could not determine the latest @firestone-hs/reference-data version"
        case .missingSetFile: return "Could not download reference-sets.js from any mirror"
        case .officialChinese(let why): return "Official Chinese card data: \(why)"
        }
    }
}

@MainActor
final class ReferenceLibraryAutoUpdater: ObservableObject {
    static let shared = ReferenceLibraryAutoUpdater()
    static let checkInterval: TimeInterval = 24 * 60 * 60
    private static let enabledKey = "referenceAutoUpdate.enabled"
    private static let lastCheckedKey = "referenceAutoUpdate.cnFirst.lastChecked"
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
            if let cards = report.localized {
                try JSONEncoder().encode(cards).write(to:ZhCardIndex.cache,options:.atomic)
                let index = await Task.detached(priority:.utility) { ZhCardIndex(update:cards) }.value
                OfficialCardCatalog.shared.apply(index)
            }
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

    private struct UpdateReport {
        let library: RefLibrary
        let localized: [ArenaOfficialCard]?
    }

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
        let zhData = try? await get(URL(string:"https://static.zerotoheroes.com/data/cards/cards_zhCN.gz.json")!)
        // Do not replace a verified snapshot with a third-party-only one
        // on an outage. An old full zhCN cache can still supply tokens.
        var chinese = try await OfficialChineseCardSource.load()
        guard !chinese.art.isEmpty else { throw ReferenceUpdateError.officialChinese("empty Chinese card list") }
        let fallback = zhData.flatMap(ZhCardIndex.validated)
            ?? (try? Data(contentsOf:ZhCardIndex.cache)).flatMap(ZhCardIndex.validated)
        let localized = chinese.localize(fallback ?? Array(ZhCardIndex.shared.cards.values))
        let library = try ReferencePoolBuilder.build(cardsData: cardsData, setsJS: setsJS,
                                                      version: version, existingSetNames: existingSetNames,
                                                      chinese: chinese)
        return UpdateReport(library:library, localized:localized)
    }

    private static func save(_ library: RefLibrary) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(library)
        try FileManager.default.createDirectory(at: ReferenceLibraryCache.directoryURL, withIntermediateDirectories: true)
        try data.write(to: ReferenceLibraryCache.libraryURL, options: .atomic)
    }
}
