import Foundation
import Combine

// Each key has its own denominator. Only these aggregate counters may cross
// the network. No deck codes, account names, opponent data or match keys.
struct StatFrame: Codable, Equatable {
    var rows = [String:[Int]]()
    var stamps = [String:Int]()
    static func slug(_ hero:String) -> String {
        hero.lowercased().replacingOccurrences(of:" ",with:"")
    }
    static let classes = Set("mage priest druid demonhunter deathknight paladin shaman warlock warrior rogue hunter".split(separator:" ").map(String.init))
    static func validID(_ id:String) -> Bool {
        !id.isEmpty && id.utf8.count <= 72 && id.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }
    }
    mutating func add(_ key:String,_ success:Bool) {
        var v = rows[key] ?? [0,0]
        if success { v[0] += 1 }
        v[1] += 1
        rows[key] = v
    }
    func count(_ key:String) -> Int { rows[key]?[1] ?? 0 }
    func rate(_ key:String) -> Double? {
        guard let v = rows[key], v.count == 2 else { return nil }
        return ArenaMetrics.rate(v[0],v[1])
    }
    func ids(_ prefix:String) -> Set<String> {
        Set(rows.keys.compactMap { key in
            guard key.hasPrefix(prefix) else { return nil }
            return key.dropFirst(prefix.count).split(separator:"/").first.map(String.init)
        })
    }
    func contains(_ prefix:String) -> Bool { rows.keys.contains { $0.hasPrefix(prefix) } }
    func valid() -> Bool {
        rows.count <= 30000 && rows.allSatisfy { key,v in
            let p = key.split(separator:"/",omittingEmptySubsequences:false)
            guard p.count == 5, p.allSatisfy({Self.validID(String($0))}),
                  v.allSatisfy({ (0...100_000_000).contains($0) }),
                  let t = stamps[key], t > 0, t <= Int(Date().timeIntervalSince1970)+300 else { return false }
            if p.last == "place" { return p[0] == "bg" && v.count == (p[1] == "duo" ? 4 : 8) }
            return v.count == 2 && v[0] <= v[1] && v[1] > 0
        }
    }

    static func build(_ games:[LocalGame],_ bg:[BGGame],_ runs:[DraftRun]) -> Self {
        var f = Self()
        var seen = Set<String>()
        for g in games where g.type == "GT_RANKED" && seen.insert(g.id).inserted {
            let hero = slug(g.deck.heroClass)
            guard let win = g.won, classes.contains(hero), ["Standard","Wild","Twist"].contains(g.deck.format) else { continue }
            let scope = "deck/\(g.deck.format)/\(hero)/"
            f.add(scope+"all/game",win)
            for (id,kept) in g.kept where validID(id) {
                f.add(scope+id+"/keep",kept)
                f.add(scope+id+(kept ? "/kept" : "/swap"),win)
            }
        }
        seen = Set(bg.filter(\.ended).flatMap { g in (g.segments ?? []).filter { $0 != g.id } })
        for g in bg where g.hasResult && seen.insert(g.id).inserted && validID(g.hero) {
            let scope = g.duos ? "bg/duo/all/" : "bg/solo/all/"
            let n = g.duos ? 4 : 8
            let offers = Set(g.offers.filter(validID))
            if offers.contains(g.hero), offers.count >= 2 {
                for id in offers { f.add(scope+id+"/pick",id == g.hero) }
            }
            guard let p = g.placement, (1...n).contains(p) else { continue }
            f.rows[scope+g.hero+"/place",default:Array(repeating:0,count:n)][p-1] += 1
        }
        seen.removeAll()
        var seenRuns = Set<String>()
        for run in runs where seenRuns.insert(run.id).inserted {
            let hero = slug(run.heroClass)
            guard classes.contains(hero), ["Arena","Underground"].contains(run.mode) else { continue }
            // The game log defaults to Arena during an unconfirmed draft.
            guard !run.games.isEmpty || run.mode == "Underground" else { continue }
            let mode = "arena/"+run.mode+"/"
            let scope = mode+hero+"/"
            let offeredHeroes = Set((run.heroOffer ?? []).map(slug)).intersection(classes)
            if offeredHeroes.contains(hero), offeredHeroes.count >= 2 {
                for h in offeredHeroes { f.add(mode+h+"/all/hero",h == hero) }
            }
            var wins = 0
            for g in run.games {
                guard let won = g.won, !g.key.isEmpty, seen.insert(g.key).inserted else { continue }
                if won { wins += 1 }
                f.add(scope+"all/game",won)
                guard let cards = g.deck, cards.count == 30, cards.allSatisfy(validID) else { continue }
                // Same cohort as card inclusion. all/game still counts games
                // without a recoverable deck for class and run totals.
                f.add(scope+"all/deck",won)
                let deck = Set(cards)
                for id in deck { f.add(scope+id+"/deck",won) }
                for id in deck.intersection(g.draws ?? []) { f.add(scope+id+"/draw",won) }
            }
            for pick in run.picks ?? [] where pick.offered.count == 3 && pick.offered.allSatisfy(validID) && pick.offered.contains(pick.selected) {
                for id in Set(pick.offered) {
                    f.add(scope+id+"/pick",id == pick.selected)
                    if run.mode == "Underground" && wins >= 6 { f.add(scope+id+"/six",id == pick.selected) }
                }
            }
        }
        let stamp = Int(Date().timeIntervalSince1970)
        f.stamps = f.rows.mapValues { _ in stamp }
        return f
    }
}

struct StatSlice {
    let frame:StatFrame
    let prefix:String
    let source:String
    var ids:Set<String> { frame.ids(prefix).subtracting(["all"]) }
    var games:Int { frame.count(prefix+"all/game") }
    func time(_ key:String = "") -> String {
        let stamp = key.isEmpty ? frame.stamps.lazy.filter { $0.key.hasPrefix(prefix) }.map(\.value).max() : frame.stamps[prefix+key]
        guard let stamp else { return "—" }
        return Date(timeIntervalSince1970:Double(stamp)).formatted(date:.numeric,time:.shortened)
    }
    var label:String { source+" · 历史汇总 · "+time() }
    func detail(_ id:String) -> String {
        let base = id+"/"
        let lines = [("提供","pick"),("六胜档提供","six"),("携带","deck"),("抽到","draw"),("起手","keep"),("保留","kept"),("换掉","swap"),("名次","place"),("选职","hero"),("对局","game")]
        return ([source]+lines.compactMap { title,key -> String? in
            guard let v = frame.rows[prefix+base+key] else { return nil }
            let n = key == "place" ? v.reduce(0,+) : v[1]
            return "\(title) \(n) · \(time(base+key))"
        }).joined(separator:"\n")
    }
    func opening(_ id:String) -> TrackerStatDatabase.OpeningRate? {
        let k = prefix+id+"/"
        guard let rate = frame.rate(k+"keep") else { return nil }
        let keptCount = frame.count(k+"kept")
        let consistent = frame.rows[k+"keep"] == [keptCount,keptCount+frame.count(k+"swap")]
        let delta = consistent ? frame.rate(k+"kept").flatMap { kept in frame.rate(k+"swap").map { kept-$0 } } : nil
        return .init(games:frame.count(k+"keep"),kept:rate,impact:delta)
    }
    func heroes() -> [BGImport.Stat] {
        ids.sorted().map { id in
            let key = prefix+id+"/"
            let dist = frame.rows[key+"place"] ?? []
            let games = dist.reduce(0,+)
            let total = dist.enumerated().reduce(0) { $0 + ($1.offset+1)*$1.element }
            let avg = games == 0 ? nil : Double(total)/Double(games)
            let values = games == 0 ? nil : dist.map { Double($0)*100/Double(games) }
            let pick = frame.rows[key+"pick"]
            return BGImport.Stat(id:id,games:games,average:avg,tier:games < 3 ? "–" : nil,
                distribution:values,pickRate:frame.rate(key+"pick"),totalOffered:pick?[1],totalPicked:pick?[0],
                duos:prefix.contains("/duo/"))
        }
    }
    func arena(_ id:String) -> ArenaMetrics {
        let k = prefix+id+"/"
        var m = ArenaMetrics(pickRate:frame.rate(k+"pick"),deckWinRate:frame.rate(k+"deck"),
                             highWinPickRate:frame.rate(k+"six"),drawnWinRate:frame.rate(k+"draw"))
        let baseline = prefix+"all/deck"
        let games = frame.count(baseline)
        var evidence = [detail(id)]
        func impact(_ key:String,_ label:String) -> Double? {
            guard let row = frame.rows[k+key], row.count == 2, let rate = frame.rate(k+key),
                  let base = frame.rate(baseline), let wins = frame.rows[baseline]?.first,
                  wins >= row[0], games-wins >= row[1]-row[0] else {
                evidence.append(label + "影响 · 缺少可核对的完整牌表或样本")
                return nil
            }
            evidence.append("\(label) \(row[0])/\(row[1])（\(DraftStyle.percent(rate))）－ 同模式同职业完整牌表 \(wins)/\(games)（\(DraftStyle.percent(base))）")
            guard row[1] >= 5, games > row[1] else {
                evidence.append(row[1] < 5 ? "不足 5 局，暂不显示影响" : "缺少对照局，暂不显示影响")
                return nil
            }
            return rate-base
        }
        m.deckImpact = impact("deck","携带")
        m.drawnImpact = impact("draw","抽到")
        m.games = frame.count(k+"deck")
        m.drawn = frame.count(k+"draw")
        m.offeredCount = frame.count(k+"pick")
        m.sixCount = frame.count(k+"six")
        let stamp = ["pick","six","deck","draw"].compactMap { frame.stamps[k+$0] }.max()
        m.sourceInfo = source + " · " + (stamp.map { Date(timeIntervalSince1970:Double($0)).formatted(date:.numeric,time:.shortened) } ?? "暂无样本")
        m.evidence = evidence.joined(separator:"\n") + "\n单位为百分点，历史关联不代表因果。"
        return m
    }
}

enum StatsChoice:String,CaseIterable {
    case auto = "自动选择", local = "仅本机", community = "自建社区", firestone = "Firestone", legacy = "原有来源"
    static var selectable:[Self] { allCases.filter { $0 != .firestone || FirestoneAccess.available } }
}

@MainActor final class IndependentStats:ObservableObject {
    static let shared = IndependentStats()
    @Published private(set) var overrides = [FirestoneAccess:StatsChoice]()
    @Published var choice:StatsChoice {
        didSet {
            defaults.set(choice.rawValue,forKey:"stats.source")
            for mode in FirestoneAccess.modes { defaults.removeObject(forKey:mode.preferenceKey) }
            overrides = [:]
            sourceChanged(nil)
        }
    }
    func source(_ mode:FirestoneAccess) -> StatsChoice { overrides[mode] ?? choice }
    func select(_ value:StatsChoice?, for mode:FirestoneAccess) {
        guard FirestoneAccess.modes.contains(mode), overrides[mode] != value else { return }
        defaults.set(value?.rawValue,forKey:mode.preferenceKey)
        overrides[mode] = value
        sourceChanged(mode)
    }
    private func sourceChanged(_ mode:FirestoneAccess?) {
        guard started else { return }
        if mode == nil || mode == .arena { FirestoneDraft.shared.reset() }
        if (mode == nil || mode == .constructed) && !uses(.constructed) { FirestoneMulliganBackend.shared.reset() }
        if mode == nil || mode == .battlegrounds { BGStore.shared.sourcesChanged() }
        reload()
    }
    @Published var minutes:Int { didSet { defaults.set(minutes,forKey:"stats.minutes") } }
    @Published private(set) var consent:Bool
    @Published private(set) var local = StatFrame()
    @Published private(set) var remote = StatFrame()
    @Published private(set) var message = ""
    @Published private(set) var sharing = ""
    @Published private(set) var busy = false
    @Published private(set) var revision = 0
    @Published private(set) var refreshed:Date?
    private let defaults:UserDefaults
    private var contribution = StatFrame()
    private var started = false
    private var subscriptions = Set<AnyCancellable>()
    private var work:Task<Void,Never>?
    private var network:Task<Void,Never>?
    private var generation = 0
    private var lastAttempt = Date.distantPast
    private var cachedBG = [Bool:[BGImport.Stat]]()
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        consent = defaults.bool(forKey:"stats.contribute"+(PlayerService.regional?.host ?? ""))
        let saved = StatsChoice(rawValue:defaults.string(forKey:"stats.source") ?? "") ?? .auto
        choice = StatsChoice.selectable.contains(saved) ? saved : .auto
        let stored = defaults.object(forKey:"stats.minutes") as? Int ?? 30
        minutes = [0,5,15,30,60].contains(stored) ? stored : 30
        for mode in FirestoneAccess.modes where defaults.string(forKey:mode.preferenceKey) != nil {
            overrides[mode] = mode.preference(in:defaults)
        }
    }
    func uses(_ scope:FirestoneAccess) -> Bool { started && scope.allows(source(scope)) }
    func independentFor(_ scope:FirestoneAccess) -> Bool { started && source(scope) != .legacy && !uses(scope) }
    var independent:Bool { independentFor(.battlegrounds) }
    var legacy:Bool { !independent }
    func slice(_ prefix:String) -> StatSlice {
        let mode:FirestoneAccess = prefix.hasPrefix("bg/") ? .battlegrounds : prefix.hasPrefix("arena/") ? .arena : .constructed
        let choice = source(mode)
        let useRemote = choice == .community || (choice == .auto && remote.contains(prefix))
        return StatSlice(frame:useRemote ? remote : local,prefix:prefix,source:(useRemote ? "自建社区" : "本机") + (prefix.hasPrefix("arena/") ? (prefix.hasPrefix("arena/Arena/") ? "普通" : "地下") : ""))
    }
    func bg(_ duo:Bool) -> StatSlice { slice(duo ? "bg/duo/all/" : "bg/solo/all/") }
    func heroes(_ duo:Bool) -> [BGImport.Stat] { cachedBG[duo] ?? [] }
    func arena(_ mode:String,_ hero:String) -> StatSlice {
        slice("arena/"+mode+"/"+StatFrame.slug(hero)+"/")
    }
    private func changed() {
        cachedBG = [true:bg(true).heroes(),false:bg(false).heroes()]
        revision += 1
        BGStore.shared.objectWillChange.send()
    }
    func start() {
        guard !started, !SettingsWindow.isDiagnostic else { return }
        started = true
        Publishers.Merge3(LocalHistory.shared.$games.map { _ in () }, BGStore.shared.$games.map { _ in () },
                          ArenaStore.shared.$book.map { _ in () })
            .debounce(for:.milliseconds(600),scheduler:RunLoop.main)
            .sink { [weak self] in self?.rebuild() }.store(in:&subscriptions)
        Timer.publish(every:60,on:.main,in:.common).autoconnect().sink { [weak self] _ in
            guard let self, self.minutes > 0, !self.busy,
                  Date().timeIntervalSince(self.lastAttempt) >= Double(self.minutes*60) else { return }
            self.reload()
        }.store(in:&subscriptions)
        reload()
    }
    func rebuild(force:Bool = false) {
        let games = LocalHistory.shared.games, bgGames = BGStore.shared.games, runs = ArenaStore.shared.book.runs
        let excluded = try? CloudRestore.excluded()
        work?.cancel()
        work = Task {
            let (frame,eligible) = await Task.detached(priority:.utility) { () -> (StatFrame,StatFrame) in
                let all = StatFrame.build(games,bgGames,runs)
                guard let excluded else { return (all,StatFrame()) }
                if excluded.isEmpty { return (all,all) }
                return (all,StatFrame.build(
                    games.filter { !excluded.contains(CloudRow.hash("constructed:"+$0.id)) },
                    bgGames.filter { !excluded.contains(CloudRow.hash("bg:"+$0.id)) },
                    runs.filter { !excluded.contains(CloudRow.hash("arena:"+$0.id)) }))
            }.value
            guard !Task.isCancelled else { return }
            contribution = eligible
            if force || frame.rows != local.rows || refreshed == nil {
                local = frame
                refreshed = Date()
                changed()
            }
        }
    }
    func draftReady() { revision += 1 }
    func clear() {
        generation += 1
        network?.cancel()
        busy = false
        remote = StatFrame()
        message = "社区缓存已清除，个人记录已保留"
        changed()
    }
    func setConsent(_ enabled:Bool) {
        consent = enabled
        defaults.set(enabled,forKey:"stats.contribute"+(PlayerService.regional?.host ?? ""))
        if !enabled { sharing = "已停止贡献" }
        reload()
    }
    func reload(remove:Bool = false) {
        generation += 1
        let ticket = generation
        network?.cancel()
        lastAttempt = Date()
        busy = true
        changed()
        rebuild(force:true)
        let calculation = work
        network = Task {
            defer { if ticket == generation { busy = false } }
            await calculation?.value
            guard ticket == generation, !Task.isCancelled else { return }
            if remove || (consent && calculation?.isCancelled != true) {
                do {
                    if !remove && contribution.rows.isEmpty { sharing = "暂无可贡献的样本" }
                    else {
                        let key = try CommunityAPI.secret(create:!remove)
                        try await CommunityAPI.write(remove ? nil : contribution.rows,secret:key)
                        guard ticket == generation else { return }
                        sharing = remove ? "已删除此设备的贡献" : "已同步汇总 · "+Date().formatted(date:.omitted,time:.shortened)
                        if remove { CommunityAPI.forget() }
                    }
                } catch { if ticket == generation { sharing = remove ? "删除失败，请重试" : "贡献失败，下次刷新重试" } }
            }
            guard ticket == generation else { return }
            if FirestoneAccess.modes.contains(where:{ [.auto,.community].contains(source($0)) }) {
                do {
                    let frame = try await CommunityAPI.read()
                    guard ticket == generation else { return }
                    remote = frame
                    message = frame.rows.isEmpty ? "社区暂无满足公开条件的样本" : "社区已刷新 · "+Date().formatted(date:.omitted,time:.shortened)
                    changed()
                } catch {
                    if ticket == generation { message = remote.rows.isEmpty ? "社区连接失败" : "社区更新失败，显示上次结果" }
                }
            } else { message = "已按各模式设置更新统计" }
        }
    }
}
