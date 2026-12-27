import SwiftUI

/// Presentation only. Keep feed IDs, ratings and original tips intact for
/// filtering and imports. These short notes describe the core card mechanics.
enum BGCompositionText {
  static let glossary: [String:(title:String, note:String)] = [
    "demonselfdamage": ("恶魔 · 自伤流","先放下灵魂回溯者或灰烬腐蚀者，再触发自伤。灰烬腐蚀者强化的酒馆随从要在本回合利用。"),
    "piratebounty": ("海盗 · 悬赏令","花费铸币让空军上将罗杰斯提供悬赏令。等骄傲的私掠者上场后再用，让悬赏令生效两次。"),
    "aberrationooze": ("畸变怪 · 软泥流","用噩兆软泥怪的战吼和亡语获取成长软泥怪，提图斯·瑞文戴尔可以增加亡语次数。"),
    "beastgoldrinnsblessing": ("野兽 · 戈德林的祝福","让巨硕恐狼攻击以获得戈德林的祝福。用小野兽触发蛙鸣魔法师的复仇，增强酒馆法术。"),
    "beastgoldrinn": ("野兽 · 巨狼戈德林","把巨狼戈德林放在其他亡语随从左侧，让巨大的金刚鹦鹉优先触发它的亡语，强化野兽。"),
    "demonshopbuff": ("恶魔 · 酒馆吞食流","对恶魔干扰者施放法术来强化酒馆随从，再利用狂蝠恐惧卫士让友方恶魔吞食它们。"),
    "dragonendofturn": ("龙 · 回合结束流","用达卡莱附魔师重复触发回合结束效果，配合邪火咒龙提升酒馆法术的加成。"),
    "dragonevoker": ("龙 · 火铸唤魔师","施放酒馆法术提升火铸唤魔师的战斗开始效果。把需要保留加成的龙放在执念诗心龙旁边。"),
    "elementalbonuskeyword": ("元素 · 额外关键词","沙漠决斗者在场时，给友方随从添加额外关键词，带动全队成长。"),
    "mechdivineshield": ("机械 · 圣盾流","利用明光生成机把友方圣盾破裂转为酒馆法术的攻击加成，配合电涌圣洁庇护机补盾。"),
    "mechautomaton": ("机械 · 星元自动机","反复召唤星元自动机。让自动机优先阵亡，方便坎格尔的学徒再召唤它们。"),
    "quilboarbonuskeyword": ("野猪人 · 额外关键词","给大地之歌萨满祭司添加额外关键词，并让鲜血精研者攻击以增强鲜血宝石。"),
    "undeadattack": ("亡灵 · 叠攻流","被遗忘者纺织工在场时多施放酒馆法术，给后续召唤的亡灵也叠加攻击力。"),
    "undeadoverflow": ("亡灵 · 召唤溢出流","保住古墓捣蛋鬼，在场上位置不足时触发多次召唤，把放不下的随从转为永久加成。"),
    "elementaldeathrattle": ("元素 · 亡语流","多使用元素牌强化裂地元素的亡语。温和的灯神补充元素，提图斯·瑞文戴尔增加亡语次数。"),
    "murlocsquirky": ("鱼人 · 滑滑法术流","用滑滑强化手中的增益法术，把它留作最左边的酒馆法术，让血鳍智者在回合结束时复制施放。"),
    "murlocapm": ("鱼人 · 高频操作流","利用布莱恩·铜须重复触发战吼，轮换打出随从并通过鳄鱼人园丁补充法术。留一个空位方便周转。"),
    "elementalazerite": ("元素 · 活化艾泽里特","活化艾泽里特在场时先施放酒馆法术，再购买强化过的元素。"),
    "neutraleclecticmusician": ("混合 · 多面乐师","保留不同类型的随从，让多面乐师在回合结束时分别强化它们。达卡莱附魔师可以重复触发。"),
    "neutralteaset": ("混合 · 乱放的茶具","让守门融合怪成为法术目标，触发乱放的茶具。巴琳达·斯通赫尔斯可让指向友方随从的法术施放两次。")
  ]

  static func key(_ text:String) -> String {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
  }
  static func hasChinese(_ text:String) -> Bool {
    text.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
  }
  static func title(id:String, name:String? = nil) -> String {
    let raw = name?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
    if hasChinese(raw) { return raw }
    return glossary[key(id)]?.title ?? glossary[key(raw)]?.title
      ?? (raw.isEmpty ? id : raw).replacingOccurrences(of:"_",with:" ")
  }
}

extension BGImport.Stat {
  var compositionTitle:String { BGCompositionText.title(id:id,name:name) }
  func matchesComposition(_ query:String) -> Bool {
    let q = BGCompositionText.key(query)
    return q.isEmpty || [compositionTitle,name ?? "",id].contains { BGCompositionText.key($0).contains(q) }
  }
  var compositionDifficulty:String {
    switch difficulty?.lowercased() {
    case "easy": return "简单"
    case "medium": return "中等"
    case "hard": return "困难"
    default: return difficulty ?? "–"
    }
  }
  var compositionNote:String? {
    let tip = refPlainText(strategy)
    if BGCompositionText.hasChinese(tip) { return tip }
    guard let note = (BGCompositionText.glossary[BGCompositionText.key(id)]
      ?? BGCompositionText.glossary[BGCompositionText.key(name ?? "")])?.note else { return nil }
    return "本机玩法提示 · " + note
  }
}

struct BGCompositionGuide:View {
  let entry:BGImport.Stat
  var body:some View {
    let tip = refPlainText(entry.strategy)
    let note = entry.compositionNote
    VStack(alignment:.leading,spacing:5) {
      Text(note ?? "暂无中文攻略").fixedSize(horizontal:false,vertical:true)
      if !tip.isEmpty && tip != note {
        DisclosureGroup("查看原文") {
          Text(tip).fixedSize(horizontal:false,vertical:true)
        }
      }
    }.frame(maxWidth:.infinity,alignment:.leading)
  }
}

/// Keep each strategy's order. A card tagged with both roles belongs to CORE.
struct BGCompositionCards {
  let core:[String]
  let addons:[String]
  let incomplete:Bool

  init(_ entry:BGImport.Stat, valid:(String)->Bool) {
    var seen = Set<String>()
    var missing = false
    func resolve(_ ids:[String]?) -> [String] {
      (ids ?? []).compactMap { raw in
        let id = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !id.isEmpty, valid(id) else { missing = true; return nil }
        return seen.insert(id).inserted ? id : nil
      }
    }
    core = resolve(entry.cards)
    addons = resolve(entry.addons)
    incomplete = missing
  }
}

extension ReferenceLibraryBackend {
  func compositionCards(_ entry:BGImport.Stat, duos:Bool? = nil) -> BGCompositionCards {
    BGCompositionCards(entry) { id in
      guard bgPoolIDs.contains(id), let card = bgOfficial[id], !card.name.isEmpty else { return false }
      return duos.map { card.allows(duos:$0) } ?? true
    }
  }
}
