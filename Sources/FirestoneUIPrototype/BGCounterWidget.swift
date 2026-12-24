import SwiftUI

struct BGCounterItem: Identifiable {
  let id: String
  let name: String
  let value: String
  let icon: String
  var card: String? = nil

  static func label(_ tag:String) -> String? {
    switch tag {
    case "BACON_BLOODGEMBUFFATKVALUE","BLOOD_GEM_ATTACK_BUFF": return "鲜血宝石攻击增益"
    case "BACON_BLOODGEMBUFFHEALTHVALUE","BLOOD_GEM_HEALTH_BUFF": return "鲜血宝石生命增益"
    case "PLAYER_TRIPLES","NUM_TRIPLES": return "三连"
    case "NUM_SPELLS_PLAYED_THIS_GAME": return "已施放法术"
    case "TAVERN_CASTS": return "酒馆法术"
    default:
      if tag.contains("GOLD_NEXT_TURN") { return "下回合铸币" }
      if tag.contains("EXTRA_GOLD") { return "额外铸币" }
      return nil
    }
  }

  @MainActor static func rows(_ values:[String:Int],settings:SettingsCenterBackend) -> [Self] {
    var result = [Self]()
    for key in TavernCounters.cards.keys.sorted() {
      let id = "playerBgs"+key+"Counter"
      guard settings.flag(id,key == "BloodGem"), let (label,card) = TavernCounters.cards[key],
            let value = TavernCounters.special(key,values) else { continue }
      result.append(Self(id:id,name:label,value:value,icon:"sparkles",card:card))
    }
    for key in values.keys.sorted() {
      if key.contains("BLOOD") || key == "NUM_SPELLS_PLAYED_THIS_GAME" { continue }
      guard let raw = values[key], raw != 0, let name = label(key),
            !result.contains(where:{ $0.name == name }) else { continue }
      let icon:String
      if key.contains("GOLD") {
        guard settings.flag("playerBgsGoldDeltaCounter") else { continue }
        icon = "circle.grid.2x2.fill"
      } else if key.contains("TRIPLES") {
        icon = "square.stack.3d.up.fill"
      } else {
        icon = key == "TAVERN_CASTS" ? "scroll.fill" : "sparkles"
      }
      result.append(Self(id:key,name:name,value:key.contains("GOLD") ? bgDelta(raw) : String(raw),icon:icon))
    }
    return result
  }
}

struct BGCounterWidget: View {
  static let dragHeaderRatio: CGFloat = 23 / 139
  static let foldRatio: CGFloat = 25 / 139
  let rows:[BGCounterItem]
  let folded:Bool
  let toggle:()->Void
  var body:some View {
    VStack(spacing:1) {
      HStack(spacing:0) {
        Image(systemName:SettingsCenterBackend.shared.flag("lockWidgetPositions",false)
              ? "lock.fill" : "arrow.up.and.down.and.arrow.left.and.right")
          .font(.system(size:9)).foregroundStyle(BGInk.light).frame(width:24)
        Text("计数器").foregroundStyle(BGInk.light).frame(maxWidth:.infinity)
        Button(action:toggle) {
          Image(systemName:folded ? "chevron.right" : "chevron.down")
            .foregroundStyle(BGInk.light).frame(width:24,height:22).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(folded ? "展开计数器" : "收起计数器")
      }.frame(height:22).help("拖动标题移动计数器，双击复位，点击右侧箭头折叠或展开")
      if !folded {
        ScrollView(showsIndicators:false) {
          VStack(spacing:1) {
            ForEach(rows) { item in
              HStack(spacing:3) {
                if let id = item.card {
                  CardArtView(cardID:id,height:22).frame(width:21,height:21).clipShape(Circle())
                    .overlay(Circle().stroke(BGInk.gold.opacity(0.65),lineWidth:0.7))
                } else {
                  Image(systemName:item.icon).foregroundStyle(BGInk.gold).frame(width:20,height:20)
                    .background(BGInk.plum,in:Circle())
                }
                Text(item.name).lineLimit(1).minimumScaleFactor(0.65).font(FSFont.ui(9))
                Spacer(minLength:0)
                Text(item.value).monospacedDigit().bold().lineLimit(1).fixedSize().foregroundStyle(BGInk.gold)
              }.padding(.horizontal,4).frame(height:26).background(Color(hex:0x273317).opacity(0.92),in:RoundedRectangle(cornerRadius:4))
                .help(item.name+" "+item.value).accessibilityElement(children:.combine)
            }
          }
        }
      }
    }.font(FSFont.ui(10)).foregroundStyle(.white).padding(1)
      .background(BGInk.base.opacity(0.96),in:RoundedRectangle(cornerRadius:5))
  }
}
