import SwiftUI

struct BGHeroLeaderboard:View {
  let rows:[BGWorkspace.Row]
  let source:String
  let refreshing:Bool
  let refresh:(()->Void)?
  let select:(String)->Void
  @Binding var search:String
  @Binding var sort:String
  @Binding var ascending:Bool
  @State private var compact = false
  @State private var hover:String?
  private func field(_ row:BGWorkspace.Row) -> Double? {
    switch sort {
    case "选取率": return row.pickRate
    case "净排名积分": return row.change.map(Double.init)
    case "对战场数": return row.localCount.map(Double.init)
    default: return row.avg
    }
  }
  private func header(_ key:String,_ width:CGFloat) -> some View {
    Button {
      if key == sort { ascending.toggle() }
      else { sort = key; ascending = key == "排名" }
    } label: {
      HStack(spacing:5) {
        Text(key)
        VStack(spacing:2) {
          ForEach([true,false],id:\.self) { up in
            Image(systemName:"triangle.fill").font(.system(size:6))
              .rotationEffect(.degrees(up ? 0 : 180))
              .foregroundStyle(sort == key && up == ascending ? BGInk.gold : BGInk.light)
          }
        }
      }.frame(width:width,height:32)
    }.buttonStyle(.plain)
  }
  var body:some View {
    let data = rows.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
      .sorted { lhs,rhs in
        guard let a = field(lhs) else { return false }
        guard let b = field(rhs) else { return true }
        return ascending ? a < b : a > b
      }
    let maximum = rows.flatMap(\.tribes).map(\.improvement).max() ?? 0
    VStack(spacing:8) {
      HStack {
        HStack {
          Image(systemName:"magnifyingglass")
          TextField("搜索英雄…",text:$search).textFieldStyle(.plain)
        }.foregroundStyle(BGInk.light).padding(.horizontal,9).frame(width:209,height:32).border(BGInk.light.opacity(0.65))
        Spacer()
        Text(source).font(FSFont.ui(12)).foregroundStyle(BGInk.light)
        if refreshing { ProgressView().controlSize(.small).frame(width:18).help("正在刷新") }
        else if let refresh { Button(action:refresh) { Image(systemName:"arrow.clockwise") }.buttonStyle(.plain).help("更新此分段统计") }
      }.padding(.vertical,12)
      HStack(spacing:8) {
        Text("英雄").frame(width:compact ? 200 : 310)
        header("排名",compact ? 56 : 78)
        header("选取率",compact ? 64 : 86)
        Text("排名分布").frame(maxWidth:.infinity)
        Text("最强流派").frame(width:compact ? 119 : 177)
        header("净排名积分",compact ? 86 : 110)
        header("对战场数",compact ? 72 : 96)
      }.padding(.horizontal,10)
      FSPageScroll {
        LazyVStack(spacing:2) {
          if data.isEmpty { Text("暂无符合条件的英雄").padding(30) }
          ForEach(Array(data.enumerated()),id:\.element.id) { i,row in
            if sort == "排名" && (i == 0 || data[i-1].tier != row.tier) {
              Text(row.tier.count == 1 && row.tier != "–" ? row.tier + "级" : row.tier)
                .font(FSFont.ui(15)).frame(maxWidth:.infinity,alignment:.leading)
                .padding(.top,i == 0 ? 8 : 22).padding(.bottom,10)
            }
            Button { select(row.id) } label: {
              HStack(spacing:8) {
                HStack(spacing:10) {
                  BGPortrait(hero:row.id,width:39)
                  VStack(alignment:.leading,spacing:2) {
                    Text(row.name).lineLimit(1).minimumScaleFactor(0.8).font(FSFont.ui(16,weight:.medium)).foregroundStyle(BGInk.gold)
                    Text((row.games.map(BGTable.comma) ?? "–") + " 场对局").font(FSFont.ui(12))
                  }
                  Spacer()
                  if let power = powers[row.id] {
                    CardArtView(cardID:power,height:37).frame(width:37,height:37).clipShape(Circle())
                      .help(ZhCardIndex.shared.cards[power].map { $0.name + " " + refPlainText($0.text) } ?? "")
                  }
                }.frame(width:compact ? 200 : 310)
                Text(bgNum(row.avg)).frame(width:compact ? 56 : 78)
                Text(row.pickRate.map { bgNum($0,1)+"%" } ?? "–").frame(width:compact ? 64 : 86)
                BGDistribution(values:row.values).scaleEffect(0.82).frame(maxWidth:.infinity)
                HStack(spacing:6) {
                  ForEach(row.tribes) { stat in
                    BGTribeBadge(tribe:stat.tribe,size:compact ? 31 : 38,progress:stat.fraction(maximum:maximum),impact:stat.impactAveragePosition)
                  }
                }.frame(width:compact ? 119 : 177)
                Text(bgDelta(row.change)).frame(width:compact ? 86 : 110)
                Text(row.localCount.map(String.init) ?? "–").frame(width:compact ? 72 : 96)
              }.padding(.horizontal,10).frame(height:53).font(FSFont.ui(15))
                .background(Color.white.opacity(hover == row.id ? 0.135 : 0.055)).contentShape(Rectangle())
            }.buttonStyle(.plain).help(row.evidence ?? source).onHover { isOver in
              if isOver { hover = row.id } else if hover == row.id { hover = nil }
            }
          }
        }
      }
    }.background {
      GeometryReader { geo in
        Color.clear.onAppear { compact = geo.size.width < 1120 }
          .onChange(of:geo.size.width) { compact = $0 < 1120 }
      }
    }.task { powers = await BGProfilePowers.ids.value }
  }
  @State private var powers = [String:String]()
}
