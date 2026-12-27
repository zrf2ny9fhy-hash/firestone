import Foundation

enum RecommendationChecks {
    static func run(_ deck:PartnerDeck,_ verify:(Bool,String)throws->Void) throws {
        let dual = Data(#"[{"id":"CFM_315","count":1,"golden":1},{"id":"EX1_144","normal":1}]"#.utf8)
        let decoded = try RecommendationCollection.decode(dual)
        try verify(decoded.copies["CFM_315"] == 2 && decoded.copies["EX1_144"] == 1,"normal and golden")
        for invalid in ["[]",#"[{"id":"CFM_315","count":-1}]"#,
                        #"[{"id":"CFM_315","normal":1},{"id":"CFM_315","count":1}]"#,
                        #"[{"id":"unknown","normal":1}]"#] {
            try verify((try? RecommendationCollection.decode(Data(invalid.utf8))) == nil,"collection validation")
        }
        func card(_ id:String,_ n:Int,_ rarity:String) -> DeckCard {
            .init(id:id,name:id,cost:1,count:n,rarity:rarity,isLegendary:false)
        }
        let example = DeckShortage(main:[card("CFM_315",2,"COMMON"),card("CORE_EX1_144",1,"RARE")],
            sideboard:[card("TOY_330t93",1,"LEGENDARY"),card("EX1_144",2,"RARE")],inventory:decoded)
        try verify(example.count == 2 && example.dust == 100,"golden ownership, free Core and modules")
        let uncertain = DeckShortage(main:[card("#9999999",1,"")],sideboard:[],inventory:decoded)
        try verify(uncertain.count == 1 && uncertain.dust == nil,"unknown cost stays unknown")
        var cards = Dictionary(grouping:deck.cards + deck.sideboard,by:\.id)
            .mapValues { $0.reduce(0) { $0 + $1.count } }
        let full = RecommendationCollection(copies:cards,ignored:0)
        let side = deck.sideboard[0]
        cards[side.id] = 0
        let partial = RecommendationCollection(copies:cards,ignored:0)
        let gap = DeckShortage(deck,inventory:partial)
        try verify(gap.items.first?.id == side.id && gap.count == side.count,"sideboard included once")
        let article = PartnerFeed.Article(id:PartnerFeed.deckPosts,title:"test",date:nil,deck:deck)
        let list = DeckRecommendation.build([article,article],inventory:full)
        try verify(list.count == 1 && list[0].shortage?.count == 0 && list[0].shortage?.dust == 0,"recommendation deduplication")
        let unknown = DeckRecommendation.build([article],inventory:nil)
        try verify(unknown.first?.shortage == nil,"unavailable collection")
        let short = DeckRecommendation.build([article],inventory:partial)
        try verify(DeckRecommendation.filter(list,format:"Standard",classes:["Warrior","Priest"],ready:true,order:.match).count == 1 &&
            DeckRecommendation.filter(list,format:"Wild",classes:[],ready:false,order:.newest).isEmpty &&
            DeckRecommendation.filter(list,format:"全部模式",classes:["Priest"],ready:false,order:.match).isEmpty &&
            DeckRecommendation.filter(short,format:"全部模式",classes:[],ready:true,order:.dust).isEmpty,"recommendation filters")
        print("PASS collection, sideboard, missing cards, recommendation filters and duplicate codes")
    }
}
