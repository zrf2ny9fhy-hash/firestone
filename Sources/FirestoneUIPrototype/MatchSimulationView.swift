import SwiftUI

struct DamagePlan {
    var attacks = Array(repeating:0,count:7)
    var hero = 0, direct = 0, blocked = 0, health = 30, armor = 0
    var damage:Int { max(0,attacks.reduce(0,+)+hero-blocked)+direct }
    var remaining:Int { health + armor - damage }
}

struct MatchSimulationView:View {
    @ObservedObject private var overlay = LiveOverlay.shared
    @ObservedObject private var bg = BGStore.shared
    @State private var sandbox = false
    @State private var battlegrounds = false
    @State private var plan = DamagePlan()

    private var match:LiveMatch { overlay.state.match }
    private var playing:Bool {
        if battlegrounds { return bg.live?.game.ended == false }
        return overlay.state.scene == "GAMEPLAY" && (match.constructed || match.isArena || match.isBrawl)
            && (match.phase == .battle || match.phase == .mulligan) && match.me != nil
    }
    var body:some View {
        VStack(spacing:22) {
            HStack {
                Text("局面推演").font(FSFont.ui(20,weight:.semibold)).foregroundStyle(FS.accent)
                Text(playing ? "对局中" : "已就绪").foregroundStyle(FS.textDim)
                Spacer()
                Picker("",selection:$sandbox) { Text("实时对局").tag(false); Text("沙盘").tag(true) }
                    .pickerStyle(.segmented).frame(width:230)
                Picker("",selection:$battlegrounds) { Text("天梯构筑").tag(false); Text("酒馆战棋").tag(true) }
                    .pickerStyle(.segmented).frame(width:230)
            }
            if !sandbox && !playing {
                Spacer()
                Image(systemName:"figure.fencing").font(.system(size:52)).foregroundStyle(FS.accent)
                Text("等待对局开始").font(FSFont.ui(22))
                HStack {
                    Button(battlegrounds ? "打开战棋沙盘" : "打开天梯沙盘") { sandbox = true }
                    Button(battlegrounds ? "切换到天梯构筑" : "切换到酒馆战棋") { battlegrounds.toggle() }
                }
                Spacer()
            } else if battlegrounds {
                if sandbox { BGSimulator(store:bg) }
                else { BGMonitor(store:bg).onAppear { if let game = bg.live?.game { bg.focusGame = game.id } } }
            } else if sandbox {
                calculator
            } else if let me = match.me {
                FSPageScroll {
                    Text("第 \(max(1,(match.turn+1)/2)) 回合").font(FSFont.ui(19))
                    side(3-me,"对手")
                    side(me,"我方")
                    Button("将我方可用攻击力带入沙盘") { capture() }
                }
            }
        }.foregroundStyle(FS.text).padding(24).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
    }
    private func units(_ player:Int) -> [LiveEntity] {
        match.entities.values.filter { $0.zone == "PLAY" && $0.owner == player && $0.type == "MINION" && !$0.concealed }
            .sorted { $0.position < $1.position }
    }
    private func side(_ player:Int,_ title:String) -> some View {
        VStack(spacing:14) {
            Text("\(title) · 场攻 \(match.attack(player))").foregroundStyle(FS.accent)
            HStack {
                if units(player).isEmpty { Text("场上暂无随从").foregroundStyle(FS.textDim) }
                ForEach(Array(units(player).enumerated()),id:\.offset) { _,u in
                    VStack {
                        CardArtView(cardID:u.card,height:86)
                        Text(OfficialCardCatalog.shared.name(u.card) ?? u.card).lineLimit(1)
                        Text("攻击 \(u.attack)" + (u.frozen || u.cannotAttack || u.exhausted ? " · 不可用" : ""))
                    }.frame(width:140)
                }
            }.frame(height:148)
        }.frame(maxWidth:.infinity).padding(.vertical,18).background(FS.surface)
    }
    private func capture() {
        guard playing, let me = match.me else { return }
        plan = DamagePlan()
        for (i,u) in units(me).prefix(7).enumerated() where !u.frozen && !u.cannotAttack && !u.exhausted {
            plan.attacks[i] = min(999,max(0,u.attack))
        }
        sandbox = true
    }
    private func number(_ title:String,_ value:Binding<Int>,minValue:Int = 0) -> some View {
        VStack {
            Text(title).foregroundStyle(FS.textDim)
            Stepper("\(value.wrappedValue)",value:value,in:minValue...999).font(FSFont.ui(18,weight:.semibold))
        }.padding(16).frame(width:154).background(FS.surface)
    }
    private var calculator:some View {
        FSPageScroll {
            VStack(spacing:26) {
                Text("随从可用攻击力").font(FSFont.ui(19))
                HStack { ForEach(0..<7,id:\.self) { index in number("位置 \(index+1)",$plan.attacks[index]) } }
                HStack {
                    number("英雄攻击",$plan.hero)
                    number("直接伤害",$plan.direct)
                    number("被阻挡的攻击",$plan.blocked)
                    number("对方生命",$plan.health,minValue:1)
                    number("对方护甲",$plan.armor)
                }
                Text("预计伤害 \(plan.damage)    " + (plan.remaining <= 0 ? "可致命 · 溢出 \(-plan.remaining)" : "还差 \(plan.remaining) 点"))
                    .font(FSFont.ui(24,weight:.bold)).foregroundStyle(FS.accent)
                Text("按手动输入估算伤害上限。导入时仅带入未冻结、未耗尽且可攻击的随从。请自行扣除嘲讽等阻挡，未推演触发效果与攻击顺序。")
                    .foregroundStyle(FS.textDim)
                HStack {
                    Button("重置") { plan = DamagePlan() }
                    if playing { Button("从当前对局导入") { capture() } }
                }
            }.frame(maxWidth:.infinity).padding(.top,32)
        }
    }
}
