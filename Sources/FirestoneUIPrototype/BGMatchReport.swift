import SwiftUI

struct BGMatchReport {
  let game: BGGame
  let rounds: [BGRound]
  let players: [BGPlayer]
  init(_ game: BGGame) {
    self.game = game
    var unique = [Int:BGRound]()
    for r in game.rounds where r.id > 0 { unique[r.id] = r }
    rounds = unique.values.sorted { $0.id < $1.id }
    var seats = [Int:BGPlayer]()
    for p in rounds.flatMap(\.players) + game.players where p.id > 0 { seats[p.id] = p }
    players = seats.values.sorted {
      let a = $0.rank > 0 ? $0.rank : 100
      let b = $1.rank > 0 ? $1.rank : 100
      return (a,$0.id) < (b,$1.id)
    }
  }
  var lastTurn: Int { rounds.last?.id ?? 0 }
  var bestStreak: Int {
    var best = 0, run = 0, previous = 0
    for r in rounds {
      if r.id != previous + 1 { run = 0 }
      run = (r.damage ?? 0) > 0 ? run + 1 : 0
      best = max(best, run)
      previous = r.id
    }
    return best
  }

  static func turn(at x:CGFloat, width:CGFloat, last:Int, bars:Bool) -> Int? {
    guard width > 0, x >= 0, x <= width, last > 0 else { return nil }
    let value = x / width * CGFloat(last)
    return min(last, bars ? 1 + Int(value) : Int(value.rounded()))
  }

  func health(at turn:Int) -> [BGPlayer] {
    (rounds.first { $0.id == turn }?.players ?? []).sorted {
      $0.health == $1.health ? $0.id < $1.id : $0.health > $1.health
    }
  }
}

enum BGReportTab: String, CaseIterable {
  case health = "各回合生命值", odds = "胜率", stats = "阵容数据", races = "阵容构成", battles = "战斗"
}

struct BGPlotSeries: Identifiable {
  var id: Int
  var title: String
  var color: Color
  var values: [Int:Double]
}

struct BGReportPlot: View {
  let series: [BGPlotSeries]
  let tab: BGReportTab
  let last: Int
  @State private var pointer: CGPoint?
  var bars:Bool { tab == .races }
  var top: Double {
    if bars { return 7 }
    if tab == .odds { return 100 }
    let peak = series.compactMap { $0.values.values.max() }.max() ?? 1
    let step = pow(10.0, floor(log10(max(1,peak/3))))
    return max(tab == .health ? 60 : 5, ceil(peak/step)*step)
  }
  var body:some View {
    GeometryReader { proxy in
      let w = max(1,proxy.size.width-58)
      let h = max(1,proxy.size.height-36)
      let dx = w/CGFloat(max(1,last))
      let yMax = top
      let hover = pointer.flatMap { BGMatchReport.turn(at:$0.x,width:w,last:last,bars:bars) }
      ZStack(alignment:.topLeading) {
        Canvas { ctx,_ in
          ctx.translateBy(x:43,y:10)
          func line(_ a: CGPoint, _ b: CGPoint, _ c: Color, _ thickness: CGFloat = 1) {
            var path = Path()
            path.move(to:a)
            path.addLine(to:b)
            ctx.stroke(path,with:.color(c),lineWidth:thickness)
          }
          let ticks = bars ? 7 : (tab == .odds ? 4 : 5)
          for i in 0...ticks {
            let v = yMax*Double(i)/Double(ticks)
            let y = h*(1-v/yMax)
            let label = String(format:"%.0f",v) + (tab == .odds ? "%" : "")
            ctx.draw(Text(label).font(.system(size:10)).foregroundColor(FS.text),at:CGPoint(x:-9,y:y),anchor:.trailing)
          }
          var totals = [Int:Double]()
          for t in 0...last {
            if bars && t == 0 { continue }
            let x = dx*(CGFloat(t)-(bars ? 0.5 : 0))
            if !bars { line(CGPoint(x:x,y:0),CGPoint(x:x,y:h),Color.white.opacity(0.14)) }
            if t % max(1,Int(ceil(23/dx))) == 0 || hover == t {
              ctx.draw(Text(String(t)).font(.system(size:10)).foregroundColor(hover == t ? FS.accent : FS.text),at:CGPoint(x:x,y:h+15))
            }
          }
          for s in series {
            var prior: CGPoint?
            for t in 1...max(1,last) {
              guard let value = s.values[t] else { prior = nil; continue }
              let x = dx*(CGFloat(t)-(bars ? 0.5 : 0))
              if bars {
                totals[t,default:0] += value
                let rect = CGRect(x:x-dx*0.37,y:h*(1-totals[t,default:0]/yMax),width:dx*0.74,height:h*value/yMax)
                ctx.fill(Path(rect),with:.color(s.color.opacity(hover == t ? 1 : 0.78)))
              } else {
                let p = CGPoint(x:x,y:h*(1-value/yMax))
                if let prev = prior { line(prev,p,s.color,1.8) }
                let radius: CGFloat = hover == t ? 4 : 1.7
                ctx.fill(Path(ellipseIn:CGRect(x:x-radius,y:p.y-radius,width:2*radius,height:2*radius)),with:.color(s.color))
                prior = p
              }
            }
          }
          if let hover {
            let x = dx*(CGFloat(hover)-(bars ? 0.5 : 0))
            line(CGPoint(x:x,y:0),CGPoint(x:x,y:h),.white.opacity(0.6))
          }
        }.frame(width:w+58,height:h+36).offset(x:-43,y:-10)
        if let hover, let pointer {
          tip(hover)
            .offset(x:pointer.x > w-201 ? max(0,pointer.x-198) : pointer.x+12,
                    y:max(-30,min(h-40-CGFloat(series.count)*17,pointer.y+10)))
            .allowsHitTesting(false)
        }
      }
      .frame(width:w,height:h,alignment:.topLeading).contentShape(Rectangle())
      .onContinuousHover { phase in
        switch phase { case .active(let p): pointer = p; case .ended: pointer = nil }
      }.offset(x:43,y:10)
    }
  }

  func tip(_ turn:Int) -> some View {
    let rows = series.filter { $0.values[turn] != nil }
      .sorted { ($0.values[turn] ?? 0) > ($1.values[turn] ?? 0) }
    return VStack(alignment:.leading,spacing:3) {
      Text("第\(turn)回合").bold()
      if rows.isEmpty { Text("暂无该回合记录") }
      ForEach(rows) { s in
        HStack(spacing:6) {
          Circle().fill(s.color).frame(width:8,height:8)
          Text(s.title).lineLimit(1)
          Spacer(minLength:2)
          Text(String(format:tab == .odds ? "%.1f%%" : "%.0f",s.values[turn] ?? 0)
               + (tab == .health ? " 生命值" : "")).monospacedDigit()
        }.frame(height:14)
      }
    }.font(FSFont.ui(11)).foregroundStyle(Color(hex:0x101332))
      .padding(8).frame(width:186).background(Color(hex:0xDFE4F7).opacity(0.96),in:RoundedRectangle(cornerRadius:4))
      .shadow(radius:5)
  }
}

struct BGReportChart: View {
  let report: BGMatchReport
  let samples: [BGGame]
  let tab: BGReportTab
  @EnvironmentObject var lib: ReferenceLibraryBackend
  @State private var hidden = Set<Int>()
  private let colors: [UInt32] = [0x49E3BA,0xBC69F1,0x53DBF9,0xFF65BB,0xFF586C,0x608CFF,0xFF8C42,0xFFC645,0x94C060,0xE4B2B8,0x4EB701,0xFFECDD]
  private var series: [BGPlotSeries] {
    let rounds = report.rounds
    if tab == .health {
      return report.players.enumerated().map { i,p in
        var data = [Int:Double]()
        for r in rounds {
          if let sample = r.players.first(where: { $0.id == p.id }) { data[r.id] = Double(sample.health) }
        }
        return BGPlotSeries(id:p.id,title:lib.bgName(p.hero),color:Color(hex:colors[i % colors.count]),values:data)
      }
    }
    if tab == .races {
      let names = ["野兽","恶魔","龙","元素","机械","鱼人","纳迦","海盗","野猪人","亡灵","畸变","其他"]
      let byCard = Dictionary(lib.minions.map { ($0.id,$0.races ?? []) },uniquingKeysWith:{a,_ in a})
      var groups = [Int:[Int:Double]]()
      for r in rounds {
        for u in r.mine {
          let races = byCard[u.card] ?? []
          let index = races.count == 1 ? BGStore.tribes.firstIndex(of:BGStore.tribe(races[0])) : nil
          groups[index ?? 11,default:[:]][r.id,default:0] += 1
        }
      }
      return groups.keys.sorted().map {
        BGPlotSeries(id:$0,title:names[$0],color:Color(hex:colors[$0]),values:groups[$0] ?? [:])
      }
    }
    func metric(_ r:BGRound) -> Double? {
      if tab == .stats { return Double(r.strength) }
      guard let f = r.forecast, f.count > 0 else { return nil }
      return 100 * Double(f.wins) / Double(f.count)
    }
    let g = report.game
    var byTurn = [Int:[Double]]()
    for other in samples where !g.hero.isEmpty && other.hero == g.hero && other.id != g.id && other.mode == g.mode && other.hasResult {
      for r in BGMatchReport(other).rounds where r.id <= report.lastTurn {
        if let n = metric(r) { byTurn[r.id,default:[]].append(n) }
      }
    }
    let avg = byTurn.mapValues { $0.reduce(0,+)/Double($0.count) }
    var mine = [Int:Double]()
    for r in rounds { mine[r.id] = metric(r) }
    return [BGPlotSeries(id:0,title:avg.isEmpty ? "英雄平均（本机暂无样本）" : "英雄平均（本机）",color:FS.textDim,values:avg),
            BGPlotSeries(id:1,title:"当前对局",color:FS.accent,values:mine)]
  }

  var body:some View {
    let data = series
    let selected = data.filter { !hidden.contains($0.id) }
    VStack(alignment:.leading,spacing:5) {
      ScrollView(.horizontal,showsIndicators:false) {
        HStack(spacing:14) {
          ForEach(data) { line in
            Button {
              if hidden.contains(line.id) { hidden.remove(line.id) }
              else if selected.count > 1 { hidden.insert(line.id) }
            } label: {
              if tab == .health,let p = report.players.first(where: { $0.id == line.id }) {
                BGPortrait(hero:p.hero,width:37)
                  .overlay(alignment:.topLeading) {
                    Text(p.rank > 0 ? "#\(p.rank)" : "–").foregroundStyle(line.color)
                      .font(.system(size:10,weight:.bold)).frame(width:23,height:23)
                      .background(FS.background,in:Circle()).overlay(Circle().stroke(line.color))
                      .offset(x:-10,y:-3)
                  }.padding(.leading,10).padding(.top,4)
              } else {
                HStack(spacing:4) {
                  Circle().fill(line.color).frame(width:9,height:9)
                  Text(line.title)
                }
              }
            }.buttonStyle(.plain).help(line.title).opacity(hidden.contains(line.id) ? 0.32 : 1)
          }
        }.padding(4)
      }.frame(height:tab == .health ? 58 : 28)
      if selected.allSatisfy({ $0.values.isEmpty }) {
        Text("暂无该项回合数据").frame(maxWidth:.infinity,maxHeight:.infinity)
      } else {
        BGReportPlot(series:selected,tab:tab,last:report.lastTurn)
      }
    }.padding(9).background(Color.white.opacity(0.036))
  }
}

struct BGPostMatch: View {
  let report: BGMatchReport
  let samples: [BGGame]
  var embedded = false
  var onClose:(()->Void)?
  @State private var tab = BGReportTab.health
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject var lib: ReferenceLibraryBackend
  var g:BGGame { report.game }
  var body:some View {
    VStack(spacing:12) {
      HStack(spacing:16) {
        Text(g.start.formatted(date:.abbreviated,time:.shortened)).foregroundStyle(FS.accent)
        Text(lib.bgName(g.hero))
        Text(g.placement.map { "第\($0)名" } ?? g.placementLabel)
        Text(bgDelta(g.change) + " 排名积分").foregroundStyle((g.change ?? 0) < 0 ? FS.loss : FS.win)
        Spacer()
        if !embedded {
          Button("关闭") { if let onClose { onClose() } else { dismiss() } }.keyboardShortcut(.cancelAction)
        }
      }
      HStack(alignment:.top,spacing:16) {
        VStack(spacing:12) {
          HStack(spacing:18) {
            VStack {
              BGPortrait(hero:g.hero,width:62)
              Text(g.ratingBefore.map(String.init) ?? "–").bold()
            }
            VStack(alignment:.leading,spacing:8) {
              Text("最后记录的阵容").foregroundStyle(FS.text)
              BGLineup(units:report.rounds.last?.mine ?? [],size:49)
            }
            Spacer()
            Text(g.reward.map { lib.bgName($0) } ?? "无任务奖励").lineLimit(2)
          }.padding(12).background(Color.white.opacity(0.04)).overlay(Rectangle().stroke(FS.accent.opacity(0.45)))
          HStack(spacing:24) {
            ForEach(BGReportTab.allCases,id:\.self) { item in
              Button(item.rawValue) { tab = item }.buttonStyle(.plain).padding(.vertical,7)
                .foregroundStyle(tab == item ? FS.accent : FS.text)
                .overlay(alignment:.bottom) { if tab == item { Rectangle().fill(FS.accent).frame(height:1) } }
            }
            Spacer()
          }
          if tab == .battles { battles }
          else { BGReportChart(report:report,samples:samples,tab:tab).id(tab) }
        }
        summary.frame(width:236)
      }
    }.font(FSFont.ui(13)).padding(18).frame(width:embedded ? nil : 994,height:embedded ? nil : 620)
      .background(RadialGradient(colors:[Color(hex:0x291C55),Color(hex:0x111322)],center:.center,startRadius:0,endRadius:600))
      .foregroundStyle(FS.textBright).environment(\.colorScheme,.dark)
  }

  private var summary:some View {
    let rounds = report.rounds
    let hits = rounds.compactMap(\.damage)
    let taken = rounds.compactMap(\.damageToMine)
    let dealt = rounds.compactMap(\.damageToTheirs)
    return ScrollView {
      VStack(alignment:.leading,spacing:0) {
        Text("对局数据").foregroundStyle(FS.text).padding(.vertical,10)
        row("对随从造成的伤害",dealt.isEmpty ? nil : dealt.reduce(0,+))
        row("随从受到的伤害",taken.isEmpty ? nil : taken.reduce(0,+))
        row("对英雄造成的伤害",hits.isEmpty ? nil : hits.reduce(0) { $0 + max(0,$1) })
        row("对英雄造成的最高伤害",hits.max().map { max(0,$0) })
        row("最高连胜次数",hits.isEmpty ? nil : report.bestStreak)
        row("三连数",g.players.first { $0.id == g.me }?.triples)
        row("最大场面属性值",rounds.map(\.strength).max())
        row("已记录战斗",rounds.count)
        row("最后回合",g.lastTurn ?? rounds.last?.id)
        row("结算积分",g.ratingAfter)
        Text("仅汇总已记录的战斗。生命值含护甲，缺失项显示为 –。")
          .foregroundStyle(FS.textDim).font(FSFont.ui(11)).padding(.top,12)
      }.padding(.horizontal,14)
    }.background(Color.white.opacity(0.04))
  }
  private func row(_ label:String,_ n:Int?) -> some View {
    HStack { Text(label); Spacer(); Text(n.map(String.init) ?? "–").monospacedDigit() }
      .padding(.vertical,13).overlay(alignment:.bottom) { Divider() }
  }
  private var battles:some View {
    ScrollView {
      ForEach(report.rounds.reversed()) { r in
        VStack(alignment:.leading,spacing:5) {
          HStack {
            Text("第\(r.id)回合  " + bgDelta(r.damage)).foregroundStyle(FS.accent)
            Spacer()
            Button("推演") { BGSimulatorWindow.open(r,me:g.me,lib:lib,tribes:g.tribes) }
          }
          HStack(spacing:8) {
            BGLineup(units:r.mine,size:27,spacing:3).frame(width:210,alignment:.leading)
            if let f = r.forecast {
              VStack {
                Text("胜    平    负")
                Text([f.wins,f.ties,f.losses].map { f.percent($0) }.joined(separator:"  "))
              }.font(FSFont.ui(10)).frame(width:128)
            } else { Text("暂无推演").frame(width:128) }
            if let p = r.players.first(where: { $0.id == r.rival }) { BGPortrait(hero:p.hero,width:34,hp:p.health) }
            BGLineup(units:r.theirs,size:27,spacing:3)
            Spacer()
          }
        }.padding(10).background(Color.white.opacity(0.035))
      }
    }
  }
}
