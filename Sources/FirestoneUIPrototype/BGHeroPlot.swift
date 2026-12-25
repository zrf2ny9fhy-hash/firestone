import SwiftUI

struct BGHeroPlot: View {
  let metric:BGHeroMetric
  let global:[Int:Double]
  let mine:[Int:Double]
  let source:String
  @State private var pointer:CGPoint?
  private let pink = Color(hex:0xCE73B4)
  private var series:[BGPlotSeries] {
    [BGPlotSeries(id:0,title:"英雄平均",color:pink,values:global),
     BGPlotSeries(id:1,title:"你的平均",color:BGInk.gold,values:mine)]
  }
  private var axis:(Double,Double,Int) {
    if metric == .tiers { return (1,7,6) }
    let values = series.flatMap { $0.values.filter { (1...15).contains($0.key) }.map(\.value) }
      .filter { $0.isFinite && (0...1e12).contains($0) }
    let high = max(1,values.max() ?? 1)
    if metric == .combat {
      let step = high - (values.min() ?? 0) > 50 ? 10.0 : 5.0
      let lo = max(0,ceil((values.min() ?? 0)/step)-1)
      let hi = min(100/step,floor(high/step)+1)
      return (lo*step,hi*step,max(1,Int(hi-lo)))
    }
    let p = pow(10.0,floor(log10(high/10)))
    let step = ([1.0,2.0,5.0,10.0].first { $0*p*10 >= high } ?? 10)*p
    let count = min(10,Int(high/step)+1)
    return (0,step*Double(count),count)
  }
  private func format(_ value:Double) -> String {
    if metric == .board { return Int(value.rounded()).formatted() }
    return value.formatted(.number.precision(.fractionLength(0...1))) + (metric == .combat ? "%" : "")
  }
  var body:some View {
    VStack(alignment:.leading,spacing:12) {
      HStack(spacing:26) {
        ForEach(series) { s in
          HStack(spacing:6) {
            Circle().fill(s.color).frame(width:11,height:11)
            Text(s.title)
          }.help(s.id == 0 ? (global.isEmpty ? "暂无英雄平均数据" : source) : (mine.isEmpty ? "暂无个人样本" : "本机逐回合平均"))
        }
      }.font(FSFont.ui(12))
      GeometryReader { proxy in
        let (low,high,ticks) = axis
        let w = max(1,proxy.size.width-74), h = max(1,proxy.size.height-42)
        let dx = w/14
        let x = { (t:Int) in 56 + CGFloat(t-1)*dx }
        let y = { (v:Double) in 12 + h*(high-v)/max(0.001,high-low) }
        let t = min(15,max(1,Int((((pointer?.x ?? 56)-56)/dx).rounded())+1))
        ZStack(alignment:.topLeading) {
          Canvas { ctx,_ in
            func line(_ a:CGPoint,_ b:CGPoint,_ color:Color,_ width:CGFloat = 1) {
              var path = Path()
              path.move(to:a)
              path.addLine(to:b)
              ctx.stroke(path,with:.color(color),lineWidth:width)
            }
            for i in 0...ticks {
              let v = low + (high-low)*Double(i)/Double(ticks)
              line(CGPoint(x:56,y:y(v)),CGPoint(x:56+w,y:y(v)),.black.opacity(0.28))
              ctx.draw(Text(format(v)).font(.system(size:11)).foregroundColor(BGInk.light),
                       at:CGPoint(x:46,y:y(v)),anchor:.trailing)
            }
            for turn in 1...15 {
              let active = pointer != nil && t == turn
              line(CGPoint(x:x(turn),y:12),CGPoint(x:x(turn),y:h+12),active ? BGInk.light : Color(hex:0x841063).opacity(0.6))
              ctx.draw(Text(String(turn)).font(.system(size:12)).foregroundColor(active ? BGInk.gold : BGInk.light),
                       at:CGPoint(x:x(turn),y:h+28))
            }
            for s in series {
              var prev:CGPoint?
              for turn in 1...15 {
                guard let v = s.values[turn], (low...high).contains(v) else { prev = nil; continue }
                let point = CGPoint(x:x(turn),y:y(v))
                if let prev { line(prev,point,s.color,2.5) }
                let r:CGFloat = pointer != nil && t == turn ? 4 : 1.5
                ctx.fill(Path(ellipseIn:CGRect(x:point.x-r,y:point.y-r,width:r*2,height:r*2)),with:.color(s.color))
                prev = point
              }
            }
          }
          if let pointer, let s = series.filter({ $0.values[t] != nil }).min(by:{
            abs(y($0.values[t] ?? 0)-pointer.y) < abs(y($1.values[t] ?? 0)-pointer.y)
          }), let value = s.values[t], (low...high).contains(value) {
            VStack(alignment:.leading,spacing:3) {
              Text(s.title).bold().frame(maxWidth:.infinity)
              Text("回合 \(t)")
              Text((metric == .board ? "属性值 " : metric == .combat ? "胜率 " : "酒馆等级 ") + format(value))
            }.font(FSFont.ui(13)).padding(9).frame(width:146)
              .foregroundStyle(BGInk.base).background(s.color)
              .offset(x:min(w-74,max(0,x(t)-73)),y:max(0,y(value)-86))
              .allowsHitTesting(false)
          }
        }.contentShape(Rectangle()).onContinuousHover { phase in
          switch phase {
          case .active(let p): pointer = (46...w+66).contains(p.x) && p.y <= h+20 ? p : nil
          case .ended: pointer = nil
          }
        }
      }
    }.padding(18)
  }
}
