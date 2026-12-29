import Foundation

enum ArenaAICheck {
    static func run() throws -> Bool {
        let demo = ArenaAI.demo()
        guard ArenaAITraitsCheck.run(), demo.arena?.demo == true, demo.test.count == 2,
              demo.test[0].options.map(\.card) == demo.test[1].options.map(\.card) else { return false }
        for (row,expected) in zip(demo.test,["early","late"]) {
            let options = row.options
            guard row.label == -1, row.arenaDeck?.cards.count == 24,
                  options.allSatisfy({ $0.features.count == ArenaAI.features.count && $0.arena != nil }),
                  let best = demo.policy.rank(options).first, options[best].card == expected,
                  let reversed = demo.policy.rank(Array(options.reversed())).first,
                  reversed == options.count-1-best else { return false }
        }

        var preference = demo.policy
        preference.arenaPersonal = true
        let identical = demo.test[0].options.map {
            AICandidate(card:$0.card,name:$0.name,detail:"",features:Array(repeating:0,count:ArenaAI.features.count))
        }
        preference.learn(identical.map(\.features),label:2,rate:0.12,coached:identical.map(\.card))
        guard preference.rank(identical).first == 2, preference.rank(identical.reversed()).first == 0 else { return false }
        let offered = ["cheap","dragon","payoff"]
        let legends = ["L1","L2","L3"]
        var cards = [String:ArenaOfficialCard]()
        for id in offered + legends {
            let cost = id == "cheap" ? 2 : 6
            cards[id] = ArenaOfficialCard(id:id,dbfId:nil,name:id,cost:cost,
                rarity:legends.contains(id) ? "LEGENDARY" : "COMMON",type:"MINION",
                health:cost+1,attack:cost,races:id == "dragon" ? ["DRAGON"] : nil)
        }
        cards["payoff"]?.text = "战吼：如果你的手牌中有龙牌，则造成5点伤害。"
        let deck = Array(repeating:"dragon",count:12)
        guard let payoff = ArenaAI.Card(cards["payoff"]),
              let supported = ArenaAI.evaluate(payoff,deck:.init(deck,catalog:cards)).arena,
              let alone = ArenaAI.evaluate(payoff,deck:.init(Array(repeating:"cheap",count:12),catalog:cards)).arena,
              supported.support > 0, alone.support < 0,
              ArenaAI.Deck(Array(repeating:"cheap",count:30),catalog:cards) == nil else { return false }

        let build = "37.2.258741"
        let pick = ArenaPick(offered:offered,selected:"dragon",deckBefore:deck,phase:"draft")
        let old = ArenaPick(offered:offered,selected:"cheap")
        func runAt(_ day:Int) -> DraftRun {
            DraftRun(id:"run-\(day)",season:"S",created:Date(timeIntervalSince1970:Double(day)*86400),
                     patch:"客户端 "+build,picks:[pick])
        }
        let train = runAt(3)
        var legacy = train
        legacy.picks = [ArenaPick(offered:offered,selected:pick.selected)]
        let cloud = try CloudLocal.arenaRow(train), previous = try CloudLocal.arenaRow(legacy)
        guard let payload = cloud.payload, payload == previous.payload, cloud.digest == previous.digest,
              try JSONDecoder().decode(DraftRun.self,from:Data(payload.utf8)) == legacy else { return false }

        var otherBuild = runAt(1), otherSeason = runAt(2), held = runAt(4)
        otherBuild.patch = "37.2.258740"
        otherSeason.season = "earlier"
        held.picks = [pick,old,ArenaPick(offered:offered,selected:"cheap",deckBefore:deck+["?"],phase:"draft"),
                      ArenaPick(offered:offered,selected:"dragon",phase:"redraft"),
                      ArenaPick(offered:legends,selected:"L1"),
                      ArenaPick(offered:["cheap","cheap","payoff"],selected:"cheap"),
                      ArenaPick(offered:offered,selected:"absent")]
        var underground = runAt(5), unknown = runAt(6)
        underground.mode = "Underground"
        unknown.patch = nil
        let restored = runAt(7)
        let runs = [unknown,otherBuild,restored,held,underground,train,otherSeason]
        func report(_ runs:[DraftRun], _ pool:ArenaAI.Pool) throws -> AIReport? {
            try ArenaAI.report(runs:runs,pool:pool,excluded:[CloudRow.hash("arena:"+restored.id)],
                               catalog:cards,check:{})
        }
        guard let r = try report(runs,.normal), r.policy.build == build, r.groups == 2, r.trained == 1,
              r.test.count == 3, Set(r.test.map(\.group)).count == 1,
              r.arena?.snapshotCount == 1, r.test[0].arenaDeck?.cards.count == deck.count,
              r.test.dropFirst().allSatisfy({ row in
                  row.arenaDeck == nil && row.options.allSatisfy { $0.arena?.fit == 0 && $0.arena?.support == 0 }
              }),
              let latest = try report(runs,.latest), latest.arena?.pool == .underground,
              latest.trained == 0, latest.test.count == 1, latest.policy.arenaScope != r.policy.arenaScope
        else { return false }

        // Change the final deck and held-out answer, preserving the pre-pick state.
        held.cards = Array(repeating:"cheap",count:30)
        held.picks = [ArenaPick(offered:offered,selected:"payoff",deckBefore:deck,phase:"draft")]
        guard let changed = try report([held,train],.normal), let row = changed.test.first,
              row.label != r.test[0].label, row.options.map(\.features) == r.test[0].options.map(\.features),
              changed.policy.weights == r.policy.weights else { return false }
        return try checkCoaching(r,other:latest)
    }

    private static func checkCoaching(_ original:AIReport,other:AIReport) throws -> Bool {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        var practice = AIPractice(original.policy,example:original.test[0])
        let options = practice.options, order = practice.order
        guard practice.interpret("优先低费") == 0, practice.interpret("按推荐") == order.first,
              let choice = practice.interpret("选第三张"), choice != order.first else { return false }
        try AILesson(practice,selected:choice,input:"click").save(root:root)
        practice.perform(choice,taught:true)
        var replay = original, otherMode = other, otherBuild = original
        otherBuild.policy.build = "37.2.258742"
        try AILesson.apply(to:&replay,root:root)
        try AILesson.apply(to:&otherMode,root:root)
        try AILesson.apply(to:&otherBuild,root:root)
        return practice.done && replay.lessons == 1 && otherMode.lessons == 0 && otherBuild.lessons == 0
            && replay.policy.weights != original.policy.weights && replay.policy.weights == practice.policy.weights
            && replay.policy.coachedCards == practice.policy.coachedCards && !replay.policy.coachedCards.isEmpty
            && replay.policy.rank(options) == order && replay.correct == original.correct
            && replay.arena?.personalHits == original.arena?.personalHits
    }
}
