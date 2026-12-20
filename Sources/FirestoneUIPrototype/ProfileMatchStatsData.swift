import AppKit
import SwiftUI

enum ProfileMode: String, CaseIterable, Identifiable {
    case ranked, arena, battlegrounds, duels
    var id: String { rawValue }
    var iconName: String {
        switch self { case .ranked: "constructed"; case .arena: "arena"; case .battlegrounds: "battlegrounds"; case .duels: "duels" }
    }
}

enum MatchStatsModeIconStore {
    private static let index: [String: URL] = {
        var result: [String: URL] = [:]
        for root in [Bundle.main.resourceURL, Bundle.module.resourceURL].compactMap({ $0 }) {
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            while let url = e.nextObject() as? URL {
                if url.deletingLastPathComponent().lastPathComponent == "ModeIcons", url.pathExtension.lowercased() == "png" {
                    result[url.deletingPathExtension().lastPathComponent] = url
                }
            }
        }
        return result
    }()
    static func image(_ mode: ProfileMode) -> NSImage? {
        guard let url = index[mode.iconName] else { return nil }
        return NSImage(contentsOf: url)
    }
}

enum MatchStatsHeroArt {
    // The dedicated HERO card art (not the minion card art) is what Firestone displays for Duels heroes.
    private static let ids: [String: String] = [
        "Mozaki, Master Duelist": "PVPDR_Hero_Mozaki", "Professor Slate": "PVPDR_Hero_Slate", "Star Student Stelina": "PVPDR_Hero_Stelina",
        "Instructor Fireheart": "PVPDR_Hero_Fireheart", "Forest Warden Omu": "PVPDR_Hero_Omu", "Vanndar Stormpike": "PVPDR_Hero_Vanndar",
        "Archwitch Willow": "PVPDR_Hero_Willow", "Turalyon, the Tenured": "PVPDR_Hero_Turalyon", "Elise Starseeker": "PVPDR_Hero_Elise",
        "Reno Jackson": "PVPDR_Hero_Reno", "Scarlet Leafdancer": "PVPDR_Hero_Scarlet", "Rattlegore": "PVPDR_Hero_Rattlegore"
    ]
    static func id(named name: String) -> String? { ids[name] }
    static func image(named name: String) -> NSImage? { ids[name].flatMap { BGHeroArtStore.heroImage(heroID: $0) } }
}
enum MatchStatsPalette {
    static let win = Color(hex: 0x61ff47)
    static let loss = Color(hex: 0xff4747)
    static let top1 = Color(hex: 0xf0ff0d)
    static let arenaBackground = Color(hex: 0x280e10)
}

struct ProfileStatRow: Identifiable, Hashable {
    let id: String
    let name: String
    let winrate: String
    let matches: String
    let primary: String
    let secondary: String
    let good: Bool
}

struct ProfileModeStats: Identifiable {
    let id: ProfileMode
    let title: String
    let symbol: String
    let winrate: String
    let matches: String
    let foot: String?
    let primaryLabel: String
    let secondaryLabel: String
    let rows: [ProfileStatRow]
}

@MainActor
final class ProfileMatchStatsBackend: ObservableObject {
    @Published var selectedMode: ProfileMode = .ranked
    @Published private(set) var battlegroundsLoaded = false

    let modes: [ProfileModeStats] = ProfileMatchStatsData.modes

    var active: ProfileModeStats { mode(for: selectedMode) }

    func mode(for id: ProfileMode) -> ProfileModeStats {
        modes.first { $0.id == id } ?? modes[0]
    }

    func selectMode(_ id: ProfileMode) {
        selectedMode = id
        if id == .battlegrounds { battlegroundsLoaded = true }
    }

    func displayWinrate(for id: ProfileMode) -> String {
        if id == .battlegrounds && !battlegroundsLoaded { return "-" }
        return mode(for: id).winrate
    }

    func displayMatches(for id: ProfileMode) -> String {
        if id == .battlegrounds && !battlegroundsLoaded { return "0 - 0" }
        return mode(for: id).matches
    }

    func displayFoot(for id: ProfileMode) -> String? {
        if id == .battlegrounds && !battlegroundsLoaded { return "0 Top 1" }
        return mode(for: id).foot
    }
}

enum ProfileMatchStatsData {
    static let modes: [ProfileModeStats] = [
        .init(id: .ranked, title: "Ranked", symbol: "shield.lefthalf.filled", winrate: "54.2%", matches: "2457 - 2077", foot: nil,
              primaryLabel: "Wins", secondaryLabel: "Losses", rows: ranked),
        .init(id: .arena, title: "Arena", symbol: "trophy.fill", winrate: "62.8%", matches: "658 - 389", foot: nil,
              primaryLabel: "Wins", secondaryLabel: "Losses", rows: arena),
        .init(id: .battlegrounds, title: "Battlegrounds", symbol: "crown.fill", winrate: "64.5%", matches: "1114 - 838", foot: "407 Top 1",
              primaryLabel: "Top 1", secondaryLabel: "Top 4", rows: battlegrounds),
        .init(id: .duels, title: "Duels", symbol: "figure.fencing", winrate: "43.8%", matches: "231 - 296", foot: nil,
              primaryLabel: "Wins", secondaryLabel: "Losses", rows: duels)
    ]

    static let ranked: [ProfileStatRow] = [
        r("dk", "Death Knight", "58.9%", "107", "63", "44"),
        r("druid", "Druid", "57.8%", "552", "319", "233"),
        r("hunter", "Hunter", "60.5%", "960", "580", "379"),
        r("mage", "Mage", "45.9%", "475", "218", "257"),
        r("paladin", "Paladin", "53.5%", "402", "215", "187"),
        r("priest", "Priest", "52.9%", "348", "184", "164"),
        r("rogue", "Rogue", "43.0%", "179", "77", "102"),
        r("shaman", "Shaman", "45.0%", "200", "90", "110"),
        r("warlock", "Warlock", "60.6%", "754", "457", "297"),
        r("warrior", "Warrior", "45.5%", "503", "229", "274"),
        r("dh", "Demon Hunter", "45.5%", "55", "25", "30")
    ]

    // Screenshot 110 (Arena selected). Death Knight row is "-", 0 matches.
    static let arena: [ProfileStatRow] = [
        r("dk", "Death Knight", "-", "0", "0", "0"),
        r("druid", "Druid", "62.6%", "91", "57", "34"),
        r("hunter", "Hunter", "66.7%", "159", "106", "53"),
        r("mage", "Mage", "64.8%", "159", "103", "56"),
        r("paladin", "Paladin", "62.0%", "158", "98", "60"),
        r("priest", "Priest", "64.7%", "68", "44", "24"),
        r("rogue", "Rogue", "57.2%", "138", "79", "59"),
        r("shaman", "Shaman", "60.6%", "71", "43", "28"),
        r("warlock", "Warlock", "64.3%", "143", "92", "51"),
        r("warrior", "Warrior", "58.6%", "58", "34", "24"),
        r("dh", "Demon Hunter", "100.0%", "2", "2", "0")
    ]

    // Screenshot 111 (Battlegrounds selected): rows are heroes, top-1/top-4 columns.
    static let battlegrounds: [ProfileStatRow] = [
        r("rafaam", "Arch-Villain Rafaam", "54.2%", "59", "7", "32"),
        r("yogg", "Yogg-Saron, Hope's End", "56.1%", "57", "6", "32"),
        r("finley", "Sir Finley Mrrgglton", "56.1%", "57", "9", "32"),
        r("omu", "Forest Warden Omu", "53.7%", "54", "8", "29"),
        r("lich", "The Lich King", "50.9%", "53", "5", "27"),
        r("reno", "Reno Jackson", "38.5%", "52", "6", "20"),
        r("george", "George the Fallen", "38.3%", "47", "7", "18"),
        r("alakir", "Al'Akir", "56.5%", "46", "10", "26"),
        r("cthun", "C'Thun", "57.8%", "45", "10", "26"),
        r("curator", "The Curator", "55.6%", "45", "5", "25"),
        r("flurgl", "Fungalmancer Flurgl", "44.2%", "43", "6", "19"),
        r("shudderwock", "Shudderwock", "51.2%", "41", "4", "21"),
        r("brann", "Dinotamer Brann", "51.2%", "41", "11", "21"),
        r("nguyen", "Master Nguyen", "63.4%", "41", "12", "26"),
        r("edwin", "Edwin VanCleef", "33.3%", "39", "3", "13")
    ]

    // Screenshot 112 (Duels selected).
    static let duels: [ProfileStatRow] = [
        r("mozaki", "Mozaki, Master Duelist", "55.6%", "81", "45", "36"),
        r("slate", "Professor Slate", "40.0%", "65", "26", "39"),
        r("stelina", "Star Student Stelina", "50.8%", "61", "31", "30"),
        r("fireheart", "Instructor Fireheart", "37.9%", "58", "22", "36"),
        r("omu", "Forest Warden Omu", "27.5%", "40", "11", "29"),
        r("vanndar", "Vanndar Stormpike", "55.0%", "40", "22", "18"),
        r("willow", "Archwitch Willow", "58.3%", "36", "21", "15"),
        r("turalyon", "Turalyon, the Tenured", "23.1%", "26", "6", "20"),
        r("elise", "Elise Starseeker", "56.5%", "23", "13", "10"),
        r("reno", "Reno Jackson", "33.3%", "18", "6", "12"),
        r("leafdancer", "Scarlet Leafdancer", "53.3%", "15", "8", "7"),
        r("rattlegore", "Rattlegore", "46.2%", "13", "6", "7")
    ]

    private static func r(_ id: String, _ name: String, _ winrate: String, _ matches: String, _ primary: String, _ secondary: String) -> ProfileStatRow {
        let value = Double(winrate.replacingOccurrences(of: "%", with: "")) ?? -1
        return ProfileStatRow(id: id, name: name, winrate: winrate, matches: matches, primary: primary, secondary: secondary, good: value >= 50)
    }
}
