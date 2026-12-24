import SwiftUI

struct CollectionCount {
    var owned: Int? = 0
    var required = 0
    var label: String { (owned?.formatted() ?? "—") + " / " + required.formatted() }
    mutating func add(_ n:Int?, limit:Int, cost:Int = 1) {
        required += limit * cost
        if let n, let previous = owned { owned = previous + min(n,limit) * cost }
        else { owned = nil }
    }
}

struct CollectionSummary {
    static let rarities = ["Common","Rare","Epic","Legendary"]
    static let labels = ["普通","稀有","史诗","传说"]
    static let colors = [Color(hex:0xb9b4ad), Color(hex:0x4686e4), Color(hex:0x9353c4), Color(hex:0xeb9b39)]
    var counts = Array(repeating:CollectionCount(),count:4)
    var dust = CollectionCount()
    var duplicates:Int? = 0
    var total = CollectionCount()

    init(_ cards:[RefCard], _ map:[String:ProgressItem], golden:Bool) {
        let craft = golden ? [400,800,1600,3200] : [40,100,400,1600]
        let value = golden ? [50,100,400,1600] : [5,20,100,400]
        for card in cards {
            guard let index = Self.rarities.firstIndex(of:card.rarity ?? "") else { continue }
            let amount = golden ? map[card.id]?.golden : map[card.id]?.count
            let limit = index == 3 ? 1 : 2
            counts[index].add(amount,limit:limit)
            total.add(amount,limit:limit)
            dust.add(amount,limit:limit,cost:craft[index])
            if let amount, let previous = duplicates { duplicates = previous + max(0,amount-limit) * value[index] }
            else { duplicates = nil }
        }
    }
}

struct CollectionSidePanel:View {
    let cards:[RefCard]
    let map:[String:ProgressItem]
    @State private var golden = false
    @State private var hovered:Int?
    private func metric(_ label:String,_ value:String, color:Color? = nil) -> some View {
        HStack {
            if let color { Circle().fill(color).frame(width:10,height:10) }
            Text(label)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(golden ? FS.accent : FS.textBright)
        }.frame(minHeight:52).overlay(alignment:.bottom) { Divider() }
    }
    var body:some View {
        let info = CollectionSummary(cards,map,golden:golden)
        ScrollView {
            VStack(alignment:.leading,spacing:2) {
                HStack {
                    Text("系列统计").font(FSFont.ui(16,weight:.semibold))
                    Spacer()
                    Toggle("金色卡牌",isOn:$golden).toggleStyle(.switch).controlSize(.mini)
                }.padding(.bottom,14)
                metric("合成价值",info.dust.label)
                metric("重复卡分解估值",info.duplicates?.formatted() ?? "—")
                ForEach(0..<4,id:\.self) { i in
                    metric(CollectionSummary.labels[i],info.counts[i].label,color:CollectionSummary.colors[i])
                        .contentShape(Rectangle()).onHover { hovered = $0 ? i : nil }
                }
                if info.total.required > 0 {
                    ZStack {
                        ForEach(0..<4,id:\.self) { i in
                            let base = info.counts.prefix(i).reduce(0) { $0 + $1.required }
                            let n = CGFloat(info.total.required)
                            Circle().trim(from:CGFloat(base)/n,to:CGFloat(base+info.counts[i].required)/n)
                                .stroke(CollectionSummary.colors[i],lineWidth:74).rotationEffect(.degrees(-90))
                                .opacity(hovered == nil || hovered == i ? 1 : 0.38)
                        }
                    }.frame(width:74,height:74).padding(44).frame(maxWidth:.infinity).padding(.top,16)
                    Text(hovered.map { CollectionSummary.labels[$0]+" · "+info.counts[$0].label } ?? "各稀有度所需张数")
                        .frame(maxWidth:.infinity).foregroundStyle(FS.textDim)
                }
                Text("按当前筛选估算，每张传说计一张，其他稀有度计两张。免费卡不计入。未导入完整数量时显示 —。")
                    .font(FSFont.ui(12)).foregroundStyle(FS.textDim).fixedSize(horizontal:false,vertical:true).padding(.top,16)
            }.padding(14)
        }.frame(width:306).background(Color.black.opacity(0.24)).overlay(alignment:.leading) { Divider() }
    }
}
