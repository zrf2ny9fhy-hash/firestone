import Foundation

@MainActor enum PartnerChecks {
    static func run(_ verify:(Bool,String)throws -> Void) async throws {
        let source = PartnerFeed.decks
        let main = Data([0,1,2,1,7,0,15] + Array(UInt8(11)...25) + [0])
        let normal = main.base64EncodedString()
        let code = (main + Data([1,1,26,11,0,0])).base64EncodedString()
        let text = "### Test\n# Standard\n\(code)\n# End"
        guard let deck = PartnerDeck.extract(text) else { throw NSError(domain:"paste deck",code:1) }
        try verify(deck.hero == "Warrior" && deck.count == 30 && deck.sideboard.count == 1,"partner sideboard")
        try RecommendationChecks.run(deck,verify)
        try verify(PartnerDeck.extract("https://example.org/?deckcode="+normal)?.code == normal,"local link")
        try verify(PartnerDeck.extract("https://example.org/?code="+normal+"&code="+code) == nil,"ambiguous link")
        try verify(PartnerDeck.extract(normal+"\n"+code) == nil && PartnerDeck.extract("AAE") == nil,"ambiguous deck")
        for bad in [Data([0,1,2,1,7,0,1,11,0]),main+Data([0,1]),main+Data([1,1,26,9,0,0]),
                    main+Data([1,1,26,11]),Data(repeating:255,count:2048)] {
            try verify(PartnerDeck(code:bad.base64EncodedString()) == nil,"malformed deck")
        }
        let xml = """
        <rss><channel><item><title>A &amp; B</title><link>https://hearthstone-decks.net/example</link>
        <description><![CDATA[<p>\(code)</p>]]></description></item>
        <item><title>duplicate</title><link>https://hearthstone-decks.net/example</link></item>
        <item><title>external</title><link>https://hearthstone-decks.net.example.org/</link></item>
        <item><title>http</title><link>http://hearthstone-decks.net/</link></item></channel></rss>
        """
        let list = try source.parse(Data(xml.utf8))
        try verify(list.count == 1 && list[0].title == "A & B" && list[0].deck?.code == code,"public articles")
        try verify((try? PartnerFeed.reports.parse(Data(xml.utf8))) == nil,"article host")
        try verify((try? source.parse(Data(("<!DOCTYPE rss>"+xml).utf8))) == nil,"reject DTD")
        try verify((try? source.parse(Data(xml.dropLast().utf8))) == nil,"reject partial feeds")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:dir) }
        let store = MyDecksStore(fileURL:dir.appendingPathComponent("test.json"))
        _ = deck.save(name:"Private name",to:store)
        _ = deck.save(name:"replacement",to:store)
        guard let saved = store.load()?.first else { throw NSError(domain:"test deck store",code:1) }
        try verify(store.load()?.count == 1 && saved.deckName == "Private name" &&
                   PartnerDeck.shareCode(saved) == code,"duplicate preserves deck")
        let invalid = Data("invalid".utf8)
        try invalid.write(to:store.fileURL)
        _ = deck.save(name:"untouched",to:store)
        try verify((try? Data(contentsOf:store.fileURL)) == invalid,"preserve unreadable store")
        let cards:[DeckCard] = ZhCardIndex.shared.cards.values.filter { $0.dbfId != nil && ($0.dbfId ?? 0) > 0 }
            .prefix(15).map { DeckCard(id:$0.id,name:$0.name,cost:1,count:2,rarity:"",isLegendary:false) }
        let built = DeckSummary(id:"my-test",deckName:"Private",archetype:"",heroClass:"Mage",format:"Wild",
                                rank:"Unknown",totalGames:0,totalWins:0,daysAgo:0,usedLabel:"",cards:cards,replays:[])
        let imported = PartnerDeck.shareCode(built).flatMap(PartnerDeck.init(code:))
        try verify(imported?.hero == "Mage" && imported?.format == "Wild" && imported?.count == 30,"builder round trip")

        var match = LiveMatch()
        match.me = 1
        match.type = "GT_RANKED"
        match.classes[2] = "MAGE"
        match.displayNames[2] = "Private#123"
        match.outcome = true
        let game = LocalGame(.init(key:"Private",match:match,deck:nil),deck:saved)
        let results = try PartnerExport.ranked([game])?.data ?? Data()
        let rows = try JSONSerialization.jsonObject(with:results) as? [[String:Any]]
        try verify(rows?.first?["wins"] as? Int == 1 && rows?.first?.count == 5 &&
                   !String(decoding:results,as:UTF8.self).contains("Private"),"ranked export allowlist")
        let item = ProgressItem(id:cards[0].id,name:"Private",group:"Private",count:1,total:nil,golden:1,detail:"Private")
        let output = try PartnerExport.collection([item])?.data ?? Data()
        let collection = try JSONSerialization.jsonObject(with:output) as? [[String:Any]]
        try verify(collection?.first?.count == 3 && !String(decoding:output,as:UTF8.self).contains("Private"),"collection allowlist")
        try verify(PartnerAccess.busy("GAMEPLAY") && PartnerAccess.busy("LOADING") &&
                   PartnerAccess.busy("GAMEPLAY_LOADING") && !PartnerAccess.busy("BACON"),"partner pause")
        let twenty = Data([0,1,2,1,7,2,10,231,216,7,9] + Array(UInt8(11)...19) + [0,0])
        try verify(PartnerDeck(code:twenty.base64EncodedString())?.count == 20,"special deck size")
        let short = Data([0,1,2,1,7,0,10] + Array(UInt8(11)...20) + [0,0])
        try verify(PartnerDeck(code:short.base64EncodedString()) == nil,"ordinary short deck")
        let document = try PartnerDocument.parse("<input value=\"\(normal)\"> \(normal)\n\(code)")
        try verify(document.map(\.code) == [normal,code],"offline page import and deduplication")
        let post = """
        [{"link":"https://hearthstone-decks.net/test/","date_gmt":"2026-01-01T12:00:00",
        "title":{"rendered":"A &amp; B"},"content":{"rendered":"<p>\(code)</p>"}}]
        """
        let primary = try await source.fetch { url in
            guard url == PartnerFeed.deckPosts else { throw URLError(.badURL) }
            return Data(post.utf8)
        }
        try verify(!primary.fallback && primary.articles.first?.deck?.code == code &&
                   primary.articles.first?.title == "A & B","partner public post")
        let fallback = try await source.fetch { url in
            url == source.url ? Data(xml.utf8) : Data("[]".utf8)
        }
        try verify(fallback.fallback && fallback.articles.count == 1,"partner RSS fallback")
        let prior = PartnerAccess.cache[source]
        PartnerAccess.cache[source] = primary
        defer { PartnerAccess.cache[source] = prior }
        try await HearthstoneCollectionChecks.run(verify)
        try verify(PartnerAccess.recent(source,now:primary.readAt.addingTimeInterval(299)) != nil &&
                   PartnerAccess.recent(source,now:primary.readAt.addingTimeInterval(300)) == nil,"partner cache age")
        match.events = [.init(turn:1,player:2,action:"Draw",card:"Private"),
                        .init(turn:1,player:2,action:"Play",card:cards[0].id)]
        let now = Date()
        match.startDate = now.addingTimeInterval(-3600)
        var series = (0..<10).map { LocalGame(.init(key:"Private\($0)",match:match,deck:nil),deck:saved) }
        let plays = try PartnerExport.publicPlays(series)?.data ?? Data()
        try verify(!plays.isEmpty && !String(decoding:plays,as:UTF8.self).contains("Private"),"public plays only")
        func draft(_ games:[LocalGame]) -> String? {
            PartnerSubmission.build([saved],history:games,now:now).first?.copyText
        }
        try verify(draft(series) == nil,"no inferred ranks")
        series[0].after = .init(format:"Standard",rank:"Legend #501")
        try verify(draft(series) == nil,"legend cut")
        series[0].after = .init(format:"Standard",rank:"Legend #500")
        try verify(draft(Array(series.prefix(9))) == nil && draft(series)?.contains("10-0") == true &&
                   draft(series)?.contains("Private") == false,"manual submission threshold and privacy")
        try verify(PartnerSubmission.build([saved],history:series,now:now.addingTimeInterval(31*86400)).first?.games == 0,"stale games")
        print("PASS partner read fallback, gameplay pause, file import, submission and privacy")
        print("PASS partner feeds, deck exchange and local exports")
    }
}
