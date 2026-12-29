import Foundation

enum AICheck {
    static func run() throws -> Bool {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        let small = BGUnit(id:1,card:"small",attack:1,health:2)
        var big = BGUnit(id:2,card:"big",attack:7,health:5)
        big.shield = true
        let units = [small,big,small]
        let choices = units.map { AIReport.option($0,board:[],turn:2) }
        func sample(_ g: Int,_ pick: Int) -> AIExample {
            AIExample(group:g,context:"",options:choices,label:pick,
                      recruit:RecruitSample(game:g,turn:2,shop:units,board:[],picked:pick))
        }
        let rows = [sample(0,1),sample(0,1),sample(1,0)]
        guard AppSection.ai.preferredTab == "ai-bg",
              var report = try AIReport.train(.bg,rows:rows,attempts:3),
              report.trained == 2, report.test.count == 1, report.correct == 0,
              AIPractice(report.policy,example:sample(1,1)).order == report.policy.rank(choices)
        else { return false }
        var p = AIPractice(report.policy,example:report.test[0])
        guard p.order.first == 1, p.interpret("买第二个。") == 0, p.interpret("选 第 1 张") == 1,
              p.interpret("按推荐") == 1, p.interpret("优先买圣盾") == 1, p.interpret("优先凑对子") == nil,
              p.interpret("不要选第一个") == nil, p.interpret("选第一个或第二个") == nil,
              p.interpret("买small") == nil, p.interpret("第四个") == nil,
              p.interpret("换掉") == nil, p.history.isEmpty else { return false }
        let lesson = AILesson(p,selected:0,input:"voice")
        try lesson.save(root:root)
        let before = report.policy.weights
        try AILesson.apply(to:&report,root:root)
        p.perform(0,taught:true)
        guard p.gold == 3, p.board.count == 1, p.options.count == 2, p.interpret("优先凑对子") == 1,
              before != report.policy.weights, p.policy.weights == report.policy.weights,
              report.lessons == 1, report.correct == 0 else { return false }
        p.board = Array(repeating:small,count:7)
        p.perform(0,taught:false)
        p.perform(0,taught:false)
        guard p.done, p.history.count == 2, p.gold == 0, p.board.count == 7,
              p.interpret("按推荐") == nil else { return false }
        for m in [AIMode.arena,.constructed] {
            let names = m == .arena ? ["甲","乙"] : ["保留","换掉"]
            let options = names.enumerated().map { i,n in
                AICandidate(card:"a",name:n,detail:"",features:[1,Double(1-i),0,0,0,0,0])
            }
            let item = AIExample(group:0,context:"",options:options,label:0)
            var q = AIPractice(AIPolicy(m),example:item)
            guard q.interpret(m == .arena ? "优先低费" : "换掉") == 1 else { return false }
            q.perform(1,taught:true)
            guard q.done, q.history.count == 1 else { return false }
        }
        report.policy.build = "another-build"
        try AILesson.apply(to:&report,root:root)
        guard report.lessons == 1 else { return false }
        return try checkBudget(small,big) && ArenaAICheck.run()
    }

    private static func checkBudget(_ small:BGUnit,_ big:BGUnit) throws -> Bool {
        let schema = AIBudgetPolicy.schema
        let layer = AIBudgetPolicy.Layer(weight:Array(repeating:[Double](repeating:0,count:schema.count),count:5),
                                         bias:[0,0,0,2,100])
        func model(_ build:String) -> AIShadowModel {
            let p = AIBudgetPolicy(version:1,build:build,mode:"GT_BATTLEGROUNDS",
                catalog:"7106ef0f0de5de78e10b0e8e0358efe6b1db780c90614ef933a2461aa47a7029",
                labels:["buy","spell","sell","refresh","upgrade"],features:schema,networks:[[layer]])
            return AIShadowModel(policy:p,cards:[
                "small":.init(id:"small",cost:nil,races:["BEAST"],mechanics:["BATTLECRY"]),
                "big":.init(id:"big",cost:nil,races:["ALL"],mechanics:nil),
                "spell":.init(id:"spell",cost:2,races:nil,mechanics:nil)])
        }
        let m = model("37.2.258741")
        let prior = AIShopState(segment:"a",turn:4,me:1,tier:2,hand:2,gold:3,
                                shop:[small],board:[],spells:[:])
        let now = AIShopState(segment:"a",turn:4,me:1,tier:2,hand:1,gold:2,
                              shop:[big],board:[small],spells:[3:"spell"])
        let mask = [true,true,true,true,false]
        guard let x = m.features(now,previous:prior,history:["sell","refresh"]),
              x.count == 42, x[13] == 1.0/7, x[21] == 1, x[25] == 1, x[31] == 1,
              x[33] == 0, x[38] == 1, x[39] == 0,
              (try? model("other").policy.infer(x,mask:mask)) == nil,
              (try? m.policy.infer(x,mask:[Bool](repeating:false,count:5))) == nil else { return false }
        let scores = try m.policy.infer(x,mask:mask)
        return scores[4] == 0 && scores[3] > 0.5 && abs(scores.reduce(0,+)-1) < 1e-10
    }
}
