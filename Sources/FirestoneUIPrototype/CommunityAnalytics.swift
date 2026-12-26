import Foundation

// Build counts locally. No match key, time, free-form name, replay or raw event
// is part of the wire format. One contribution replaces the previous snapshot.
enum CommunityAnalytics {
    static func patch(_ input:String?) -> String {
        let raw = (input ?? "").replacingOccurrences(of:"客户端 ",with:"")
        return raw.range(of:"^[0-9][0-9.]{0,23}$",options:.regularExpression) == nil ? "unknown" : raw
    }
    static func hero(_ value:String) -> String {
        let key = StatFrame.slug(value)
        return StatFrame.classes.contains(key) ? key : "unknown"
    }
    static func rank(_ value:String) -> String {
        LocalGame.ranks.dropFirst().first { value == $0 || value.hasPrefix($0+" ") }?.lowercased() ?? "unknown"
    }
    static func build(_ games:[LocalGame],_ bg:[BGGame],_ runs:[DraftRun],excluding:Set<String>) -> [String:[Int]] {
        var frame = StatFrame()
        var seen = Set<String>()
        var prefix = ""
        func add(_ metric:String,_ key:String,_ hit:Bool) {
            guard StatFrame.validID(key) else { return }
            frame.add(prefix+metric+"/"+key,hit)
        }
        func list(_ cards:[String],_ won:Bool) {
            guard [30,40].contains(cards.count), cards.allSatisfy(StatFrame.validID) else { return }
            add("list",CloudRow.hash(cards.sorted().joined(separator:",")),won)
            for id in Set(cards) { add("included",id,won) }
        }
        func outcome(_ won:Bool,_ opponent:String,_ first:Bool?,_ seconds:Int?) {
            add("game","all",won)
            add("versus",hero(opponent),won)
            if let first { add("order",first ? "first" : "second",won) }
            if let seconds,seconds >= 0 { add("minutes",String(min(60,seconds/60)),won) }
        }
        for g in games.sorted(by:{ $0.started > $1.started }) {
            guard let win = g.won, !excluding.contains(CloudRow.hash("constructed:"+g.id)),
                  (g.type == "GT_RANKED" && ["Standard","Wild","Twist"].contains(g.deck.format)) || g.deck.format == "Brawl",
                  seen.count < 60, seen.insert(g.id).inserted else { continue }
            prefix = [g.deck.format,patch(g.clientBuild),rank(g.deck.rank),hero(g.deck.heroClass),""].joined(separator:"/")
            outcome(win,g.opponent,g.first,g.duration)
            if g.turns > 0 { add("turns",String(min(100,g.turns)),win) }
            list(g.deck.cards.flatMap { Array(repeating:$0.id,count:max(0,min(40,$0.count))) },win)
            for (id,kept) in g.kept {
                add("keep",id,kept)
                add(kept ? "kept" : "swapped",id,win)
            }
            for action in ["Draw","Play"] {
                for id in Set(g.events.filter { $0.player == g.me && $0.action == action }.map(\.card)) {
                    add(action == "Draw" ? "drawn" : "played",id,win)
                }
            }
        }
        seen.removeAll()
        let segments = Set(bg.filter(\.ended).flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
        for g in bg.sorted(by:{ $0.start > $1.start }) {
            let n = g.duos ? 4 : 8
            guard g.ended, let p = g.placement, (1...n).contains(p), !segments.contains(g.id),
                  !excluding.contains(CloudRow.hash("bg:"+g.id)), seen.count < 40, seen.insert(g.id).inserted else { continue }
            let bucket = g.ratingBefore.map { "mmr"+String(min(20,max(0,$0/1000))) } ?? "unknown"
            prefix = [g.duos ? "duo":"solo",patch(g.clientBuild),bucket,"all",""].joined(separator:"/")
            let top = p <= n/2
            add("game","all",top)
            add("hero",g.hero,top)
            add("firstPlace",g.hero,p == 1)
            if g.offers.contains(g.hero) && g.offers.count > 1 {
                for id in Set(g.offers) { add("heroPick",id,id == g.hero) }
            }
            for round in g.rounds where (1...50).contains(round.id) {
                let turn = String(round.id)
                add("round",turn,top)
                if let player = round.players.first(where:{ $0.id == g.me }), (1...7).contains(player.tier) {
                    add("tavern",turn+"_"+String(player.tier),top)
                }
            }
            for id in g.cardsSeen() { add("seen",id,top) }
            if let final = g.rounds.last {
                for id in Set(final.mine.map(\.card)) { add("final",id,top) }
            }
        }
        seen.removeAll()
        var seenRuns = Set<String>()
        for run in runs.sorted(by:{ $0.created > $1.created }) {
            guard !run.games.isEmpty, ["Arena","Underground"].contains(run.mode),
                  !excluding.contains(CloudRow.hash("arena:"+run.id)),
                  seenRuns.count < 12, seenRuns.insert(run.id).inserted else { continue }
            prefix = [run.mode,patch(run.patch),"unknown",hero(run.heroClass),""].joined(separator:"/")
            for pick in run.picks ?? [] where pick.offered.count == 3 && pick.offered.contains(pick.selected) {
                for id in Set(pick.offered) { add("pick",id,id == pick.selected) }
            }
            for g in run.games {
                guard let win = g.won, !g.key.isEmpty, seen.insert(g.key).inserted else { continue }
                outcome(win,g.opponent,g.wentFirst,g.durationSeconds)
                guard let cards = g.deck, cards.count == 30 else { continue }
                list(cards,win)
                for id in Set(cards).intersection(g.draws ?? []) { add("drawn",id,win) }
            }
        }
        return frame.rows
    }
}

@MainActor final class AnalyticsSharing:ObservableObject {
    static let shared = AnalyticsSharing(training:false)
    static let training = AnalyticsSharing(training:true)
    private let detailed:Bool
    private var key:String { (detailed ? "stats.training.v1" : "stats.analytics.v1")+(PlayerService.regional?.host ?? "") }
    private init(training:Bool) {
        detailed = training
        enabled = UserDefaults.standard.bool(forKey:key)
    }
    var plan = CloudUploadPlan()
    @Published private(set) var enabled = false
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    func set(_ value:Bool) {
        guard !busy else { return }
        enabled = value
        UserDefaults.standard.set(value,forKey:key)
        if value { send() } else { status = "已停止贡献" }
    }
    func send(remove:Bool = false) {
        guard !busy, remove != enabled else { return }
        busy = true
        if !remove { plan.begin() }
        Task {
            defer { busy = false }
            do {
                let secret = try CommunityAPI.secret(create:!remove,advanced:true,training:detailed)
                var data:Data?
                if !remove {
                    let games = LocalHistory.shared.games + LocalHistory.shared.brawls
                    let bg = BGStore.shared.games, runs = ArenaStore.shared.book.runs
                    let skip = try CloudRestore.excluded()
                    let training = detailed
                    data = try await Task.detached(priority:.utility) { () throws -> Data? in
                        if training {
                            let rows = TrainingSample.build(games,bg,runs,excluding:skip,salt:secret)
                            return rows.isEmpty ? nil : try JSONEncoder().encode(rows)
                        }
                        let counts = CommunityAnalytics.build(games,bg,runs,excluding:skip)
                        return counts.isEmpty ? nil : try JSONEncoder().encode(counts)
                    }.value
                    guard data != nil else { plan.finish(success:true); status = "暂无符合条件的对局"; return }
                }
                try await CommunityAPI.submit(data,secret:secret,route:detailed ? "training" : "analytics")
                if remove { CommunityAPI.forget(advanced:true,training:detailed) } else { plan.finish(success:true) }
                status = remove ? "已从服务器删除" : "已提交 · "+Date().formatted(date:.omitted,time:.shortened)
            } catch {
                if !remove { plan.finish(success:false) }
                status = remove ? "删除未确认，请稍后重试" : "提交未完成，联网后重试"
            }
        }
    }
}
