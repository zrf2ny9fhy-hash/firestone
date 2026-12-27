import AppKit
import SwiftUI

extension TrackerCounterSeed {
    static func spellSchools(in spells:[RefCard]) -> Self? {
        var counts = [String:Int]()
        for spell in spells where spell.type.uppercased() == "SPELL" {
            guard let key = spell.spellSchool?.uppercased(), let name = SecretContext.schoolNames[key] else { continue }
            counts[name,default:0] += 1
        }
        guard !counts.isEmpty else { return nil }
        let list = counts.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator:"　")
        return .init(id:"schools",label:"法术派系",value:String(counts.count),cardID:nil,icon:"schools",
                     tooltip:"本局已使用 \(counts.count) 种法术派系\n\(list)\n仅统计已记录的出牌，同一派系只计一种。")
    }

    static func excavation(_ n:Int, inferred:Bool = false) -> Self {
        let tier = TrackerExcavateSeed.tier(for:n)
        let text = inferred ? "按已打出的发掘牌估算，额外触发可能未计入。" : "按游戏记录的发掘次数统计。"
        return .init(id:inferred ? "dig" : "NUM_TIMES_EXCAVATED",label:"发掘",value:"\(tier)/4",
                     cardID:"WW_001",icon:"dig",tooltip:"本局\(inferred ? "估计" : "累计")发掘 \(n) 次，当前为第 \(tier) 档。每 4 次一轮。\n"+text)
    }

    static func cthun(tags:[String:Int]) -> Self {
        let names = ["愤怒","领域","凝视","仆从"]
        let used = names.indices.filter { (tags["CTHUN_ABILITY\($0+1)_USED"] ?? 0) > 0 }
        let list = used.isEmpty ? "尚未记录到技能。" : "已触发 " + used.map { names[$0] }.joined(separator:"、")
        return .init(id:"cthun",label:"克苏恩技能",value:"\(used.count)/4",cardID:"BE_013",icon:nil,
                     tooltip:list+"\n同一种技能只计一次。集齐 4 种后，克苏恩的技能效果变为四倍。")
    }

    var explanation:String {
        if let text = tooltip, !text.isEmpty, text != label, text != "\(label) · \(value)" { return text }
        if id.hasPrefix("effect-") { return "本局已记录这张卡牌的持续效果。" }
        if label.hasSuffix("召唤") { return "本局已召唤\(label.dropLast(2)) \(value) 次，包括卡牌效果召唤的随从。" }
        if id == "playerDeadMinionsThisTurnCounter" { return "本回合己方死亡的随从数量，进入下一回合后重新统计。" }
        if label.hasSuffix("死亡") { return "本局已记录\(label) \(value) 次。同一随从再次死亡会再次计入。" }
        if label.hasSuffix("费用") { return "手中该牌当前最低的已知法力值消耗为 \(value) 点。" }
        if label.hasSuffix("剩余回合") { return "按当前对局进度计算，效果还剩 \(value) 回合。" }
        if label.hasSuffix("减费") { return "当前记录的法力值消耗减少量为 \(value) 点。" }
        let prefix = id.hasPrefix("opponent") ? "opponent" : "player"
        let key = id.dropFirst(prefix.count).components(separatedBy:"Counter").first ?? ""
        return Self.notes[key] ?? "本局已记录的\(label)次数为 \(value)。"
    }

    static let raceLabels = ["TOTEM":"图腾","DRAGON":"龙","DEMON":"恶魔","MECH":"机械","MURLOC":"鱼人",
        "UNDEAD":"亡灵","QUILBOAR":"野猪人","ALL":"全部类型","BEAST":"野兽","ELEMENTAL":"元素",
        "PIRATE":"海盗","NAGA":"纳迦","DRAENEI":"德莱尼"]
    private static let notes = [
        "CardsDrawnThisTurn":"本回合抽到的卡牌数量，进入下一回合后重新统计。",
        "Spell":"本局已使用的法术总数，包括没有派系的法术。",
        "HolySpells":"本局已记录的神圣法术出牌次数。",
        "DragonsPlayed":"本局已打出的龙牌数量，包括具有全部随从类型的牌。",
        "CardsPlayedThisTurn":"本回合已打出的卡牌数量，进入下一回合后重新统计。",
        "HeroPowerUsed":"本局已经使用英雄技能的次数。",
        "DragonsInHand":"当前手牌中具有龙类型的卡牌数量。",
        "SecretsPlayed":"本局已打出的奥秘数量，包括已经触发的奥秘。",
        "ComboCardsPlayed":"本局已打出带有连击关键词的牌数，未必触发了连击。",
        "AbyssalCurse":"本局已观察到的单次深渊诅咒最高伤害。",
        "DarkGifts":"目前已识别的不同黑暗之赐数量，同名卡只计一次。",
        "Discovers":"本局已确认来自发现效果的选择次数。",
        "CardsPlayedFromAnotherClass":"本局使用的其他职业卡牌数量，不含中立牌。",
        "LocationsUsed":"本局已激活地标的次数，放置地标不计入。",
        "GiftsPlayed":"本局已打出的衍生牌数量。",
        "ChainedGuardian":"本局已识别的洗入对方牌库的疫病数量。",
        "CardsShuffledIntoDeck":"本局已记录的洗入该方牌库的卡牌数量。",
        "CardsDrawn":"本局从牌库进入手牌的卡牌数量。",
        "Shockspitter":"本局该方英雄发起攻击的次数。",
        "CorpseSpent":"本局累计消耗的残骸数量。",
        "OverloadThisGame":"本局累计过载的法力水晶数量。",
        "Overdraft":"当前已锁定与下回合待锁定的过载水晶总数。",
        "HeroPowerDamage":"本局英雄技能累计造成的伤害。",
        "Lightray":"本局已打出的圣骑士职业牌数量。",
        "ThirstyDrifter":"实际消耗 1 点法力值打出的牌数。",
        "SeaShanty":"本局已记录目标的法术数量。",
        "SpellsOnFriendlyCharacters":"本局以己方角色为目标的法术次数。",
        "Queensguard":"当前回合使用的法术数量。",
        "Elemental":"该方上个回合打出的元素数量。",
        "ElementalStreak":"连续打出过元素的回合数，每回合最多计一次。",
        "RuniTemporalGuardian":"使用露妮后已等待的回合数。",
        "Tyrande":"当前效果还可让法术额外施放的次数。",
        "WheelOfDeath":"死亡轮盘效果的剩余回合数。",
        "Kiljaeden":"当前记录的恶魔属性加成。",
        "ElizaGoreblade":"伊丽扎带来的累计攻击力加成。",
        "DiveTheGolakkaDepths":"当前记录的卡牌效果进度。"
    ]
}

// A constant emblem for the category, independent of the last card played.
struct SpellSchoolIcon:View {
    var body:some View {
        ZStack {
            Circle().fill(Color(hex:0x211435))
            Circle().inset(by:1.7).stroke(AngularGradient(colors:[.cyan,.blue,.purple,.pink,.orange,.yellow,.green,.cyan],
                                                          center:.center),lineWidth:3)
            Image(systemName:"sparkles").resizable().scaledToFit().padding(5.5).foregroundStyle(.white)
        }
    }
}

struct CounterRegion:Equatable {
    let frame:CGRect
    let own:Bool
    let item:TrackerCounterSeed
}
struct CounterRegions:PreferenceKey {
    static var defaultValue:[CounterRegion] { [] }
    static func reduce(value:inout [CounterRegion],nextValue:()->[CounterRegion]) { value += nextValue() }
}

struct CounterDescription:View {
    let item:TrackerCounterSeed
    let own:Bool
    let theme:TrackerTheme
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Text(own ? "我方" : "对手").foregroundStyle(own ? TrackerColors.win : TrackerColors.loss)
                Text(item.label).foregroundStyle(.white)
                Spacer(minLength:0)
                Text(item.value).foregroundStyle(TrackerColors.gold).monospacedDigit()
            }.font(FSFont.ui(13,weight:.semibold))
            Text(item.explanation).font(FSFont.ui(12)).foregroundStyle(theme == .arena ? theme.text : Color(hex:0xDFE9FC))
                .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
        }
        .padding(10).frame(width:248,alignment:.leading)
        .background(theme.header,in:RoundedRectangle(cornerRadius:7))
        .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(theme.border))
    }
}

// Reuse the existing overlay pointer check. A passive HUD receives no mouse
// events when click-through is on, including SwiftUI's native help events.
@MainActor final class CounterHover {
    static let shared = CounterHover()
    weak var host:OverlayPanel?
    var area = CGRect.zero
    var theme = TrackerTheme.constructed
    var regions = [CounterRegion]()
    private var shown:CounterRegion?
    private var lastTheme:TrackerTheme?
    private(set) var panel:NSPanel?

    func hide() {
        if shown != nil { panel?.orderOut(nil); shown = nil }
    }

    func poll() {
        guard let host, host.isVisible, !regions.isEmpty, !host.moving, !OverlayPosition.shared.editing else { hide(); return }
        let cursor = NSEvent.mouseLocation
        guard host.frame.contains(cursor),
              SettingsCenterBackend.shared.flag("overlayShowTooltipsOnHover") else { hide(); return }
        let local = host.convertPoint(fromScreen:cursor)
        let point = CGPoint(x:local.x,y:host.frame.height-local.y)
        guard let row = regions.first(where:{ $0.frame.contains(point) }) else { hide(); return }
        display(row,host:host)
    }

    func display(_ row:CounterRegion,host:OverlayPanel) {
        let tip = panel ?? NSPanel(contentRect:.zero,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        if panel == nil {
            tip.ignoresMouseEvents = true
            tip.isOpaque = false
            tip.backgroundColor = .clear
            tip.hidesOnDeactivate = false
            tip.level = .floating
            tip.animationBehavior = .none
            tip.hasShadow = false
            tip.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            panel = tip
        }
        if shown != row || lastTheme != theme {
            let view = NSHostingView(rootView:CounterDescription(item:row.item,own:row.own,theme:theme))
            let size = view.fittingSize
            view.sizingOptions = []
            tip.contentView = view
            tip.setContentSize(size)
            shown = row
            lastTheme = theme
        }
        var frame = tip.frame
        let right = host.frame.maxX + 6
        frame.origin.x = right + frame.width <= area.maxX ? right : host.frame.minX - 6 - frame.width
        frame.origin.y = host.frame.maxY - row.frame.midY - frame.height/2
        let target = OverlayPosition.clamp(frame,in:area)
        if tip.frame.origin != target.origin { tip.setFrameOrigin(target.origin) }
        if !tip.isVisible { tip.orderFrontRegardless() }
    }
}
