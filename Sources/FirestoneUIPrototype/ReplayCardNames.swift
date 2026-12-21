import Foundation

/// Offline zhCN names for card IDs that exist in historic replay events but are NOT in the
/// bundled ReferenceLibrary catalog (mostly hero-power cards; e.g. JAIL_EVENT_101 is
/// 灵魂献祭 while JAIL_EVENT_101hp is the resulting hero power 坍缩之星).
/// Names come from HearthstoneJSON zhCN (latest). Used only as a replay display fallback:
/// the main catalog lookup always wins when it has an entry.
enum ReplayCardNames {
    static let fallback: [String: String] = [
        "JAIL_EVENT_101hp": "坍缩之星",
        "HERO_10cbp": "恶魔之爪",
        "HERO_06ebp": "变形",
        "EDR_445p": "巨龙的祝福",
        "HERO_01bp": "全副武装！",
        "HERO_03dbp": "匕首精通",
        "HERO_09dbp": "次级治疗术",
        "CS2_017_HS1": "变形",
        "CS2_101_H2": "援军",
        "END_000p": "青铜龙的祝福",
        "HERO_08fbp": "火焰冲击",
        "HERO_10akhp": "恶魔之爪",
        "HERO_11cbp": "食尸鬼冲锋",
        "CATA_190h": "灭世者死亡之翼",
        "EDR_449p": "月亮的祝福",
        "HERO_07dbp": "生命分流",
        "HERO_11bp": "食尸鬼冲锋",
    ]
}
