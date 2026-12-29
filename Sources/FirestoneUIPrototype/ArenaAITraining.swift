import Foundation

extension ArenaAI {
    enum Pool: String, CaseIterable {
        case latest = "最近一轮", normal = "普通竞技场", underground = "地下竞技场"
        func matches(_ mode: String) -> Bool {
            switch self {
            case .latest: return ["Arena","Underground"].contains(mode)
            case .normal: return mode == "Arena"
            case .underground: return mode == "Underground"
            }
        }
    }

    struct Summary {
        let pool: Pool
        let snapshotCount: Int
        let personalHits: Int
        let demo: Bool
    }

    static func load(root: URL, pool: Pool, excluded: Set<String>, catalog: [String:ArenaOfficialCard],
                     check: () throws -> Void) throws -> AIReport? {
        let runs = try CloudLocal.rows(root,"arena","SELECT snapshot FROM arena_book")
            .flatMap { try JSONDecoder().decode(DraftBook.self,from:$0).runs }
        return try report(runs:runs,pool:pool,excluded:excluded,catalog:catalog,check:check)
    }

    static func report(runs: [DraftRun], pool: Pool, excluded: Set<String>, catalog: [String:ArenaOfficialCard],
                       check: () throws -> Void) throws -> AIReport? {
        func version(_ run: DraftRun) -> String? {
            let value = CommunityAnalytics.patch(run.patch)
            return value.range(of:"^[0-9]+[.][0-9]+([.][0-9]+)?[.][0-9]{5,9}$",options:.regularExpression) == nil ? nil : value
        }
        let source = runs.filter {
            pool.matches($0.mode) && version($0) != nil && !$0.id.isEmpty &&
                $0.picks?.contains(where:{ $0.phase == "draft" || $0.phase == nil }) == true &&
                !excluded.contains(CloudRow.hash("arena:"+$0.id))
        }.sorted { $0.created < $1.created }
        guard let latest = source.last, let build = version(latest) else { return nil }
        var seen = Set<String>(), rows = [AIExample](), attempts = 0
        for (group,run) in source.enumerated() where run.mode == latest.mode && run.season == latest.season &&
            version(run) == build && seen.insert(run.id).inserted {
            try check()
            for (index,pick) in (run.picks ?? []).enumerated() {
                attempts += 1
                guard pick.phase == "draft" || pick.phase == nil,
                      pick.offered.count == 3, Set(pick.offered).count == 3,
                      let label = pick.offered.firstIndex(of:pick.selected) else { continue }
                let options = pick.offered.compactMap { Card(catalog[$0]) }
                // Legacy rows lack a phase. Never treat an opening bundle as a single pick.
                guard options.count == 3,
                      pick.phase != nil || !options.allSatisfy({ $0.raw.rarity == "LEGENDARY" }) else { continue }
                let deck = Deck(pick.phase == "draft" ? pick.deckBefore : nil, catalog:catalog)
                let context = arenaClassZh(run.heroClass)+" · 记录 \(index+1)" + (pick.phase == nil ? " · 旧记录" : "")
                rows.append(AIExample(group:group,context:context,
                                      options:options.map { evaluate($0,deck:deck) },label:label,arenaDeck:deck))
            }
        }
        guard var report = try AIReport.train(.arena,rows:rows,attempts:attempts) else { return nil }
        try check()
        report.policy.build = build
        report.policy.arenaScope = CloudRow.hash(latest.mode + "/" + latest.season)
        var personal = report.policy
        personal.arenaPersonal = true
        let hits = report.test.filter { personal.rank($0.options).first == $0.label }.count
        report.arena = Summary(pool:latest.mode == "Arena" ? .normal : .underground,
                               snapshotCount:report.test.filter { $0.arenaDeck != nil }.count,
                               personalHits:hits,demo:false)
        return report
    }

    // Two explicitly synthetic practice states share the exact same choices.
    // No historical answer, persisted coaching, or evaluation on these exercises.
    static func demo() -> AIReport {
        func card(_ id: String, _ name: String, _ cost: Int, _ attack: Int, _ health: Int) -> ArenaOfficialCard {
            ArenaOfficialCard(id:id,dbfId:nil,name:name,cost:cost,type:"MINION",health:health,attack:attack)
        }
        let early = card("early","先锋卫兵",2,2,3)
        let late = card("late","山岭守卫",6,6,7)
        let mid = card("mid","营地斥候",4,4,5)
        let choices = [mid,late,early]
        let cards = choices + [card("one","见习剑士",1,1,2),card("three","远行者",3,3,4),
                               card("five","巡林队长",5,5,6),card("seven","重甲巨人",7,7,8)]
        let catalog = Dictionary(uniqueKeysWithValues:cards.map { ($0.id,$0) })
        let states = [[1,1,5,5,5,4,3], [3,5,6,5,4,1,0]]
        let ids = ["one","early","three","mid","five","late","seven"]
        let test = states.enumerated().map { i,counts -> AIExample in
            let deck = Deck(zip(ids,counts).flatMap { Array(repeating:$0.0,count:$0.1) },catalog:catalog)
            return AIExample(group:i,context:i == 0 ? "练习 A · 前期薄弱" : "练习 B · 后期薄弱",
                             options:choices.compactMap { Card($0) }.map { evaluate($0,deck:deck) },label:-1,arenaDeck:deck)
        }
        return AIReport(policy:AIPolicy(.arena),trained:0,groups:0,attempts:0,correct:0,top3:0,baseline:0,
                        random:0,test:test,arena:Summary(pool:.latest,snapshotCount:0,personalHits:0,demo:true))
    }
}
