import SwiftUI

@MainActor enum SettingsCheck {
  static var mounted:[String:CGSize] = [:]
  static func visitModes(_ store:PrototypeStore) async {
    for section in AppSection.rail {
      store.select(section:section)
      for tab in section.tabs {
        store.selectTab(tab)
        let key = section.id + "/" + tab.id
        for _ in 0..<20 {
          try? await Task.sleep(for:.milliseconds(100))
          if let size = mounted[key], size.width > 0, size.height > 0 { break }
        }
        guard let size = mounted[key], size.width > 0, size.height > 0, store.activeTabID == tab.id else {
          print("FAILED mount \(key)")
          exit(1)
        }
        print("PASS mount \(key)")
        fflush(stdout)
        #if DEBUG
        if let directory = ProcessInfo.processInfo.environment["FIRESTONE_QA_OUTPUT"],
           ["arena","battlegrounds","constructed"].contains(section.id),
           let window = NSApp.windows.first(where:{ $0.title == "Firestone" }), let view = window.contentView {
          try? await Task.sleep(for:.milliseconds(650))
          if let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
            view.cacheDisplay(in:view.bounds,to:bitmap)
            let output = URL(fileURLWithPath:directory).appendingPathComponent(section.id+"-"+tab.id+".png")
            try? bitmap.representation(using:.png,properties:[:])?.write(to:output)
          }
        }
        #endif
      }
    }
    print("PASS mounted \(mounted.count) pages")
    exit(0)
  }

  private static func desktopAndOverlayChecks(_ verify:(Bool,String)throws->Void) throws {
    var snapshot = LiveSnapshot(scene:"GAMEPLAY")
    snapshot.match.type = "GT_ARENA"
    snapshot.match.phase = .mulligan
    snapshot.match.me = 1
    snapshot.match.firstPlayer = 1
    snapshot.match.startStamp = "10:00"
    var transitions = TurnTransition()
    try verify(snapshot.isArenaRecapPhase && transitions.advance(snapshot,bg:nil) == nil,"arena mulligan")
    snapshot.match.phase = .battle
    snapshot.match.turn = 1
    try verify(transitions.advance(snapshot,bg:nil) != nil && transitions.advance(snapshot,bg:nil) == nil,"unique turn")
    snapshot.match.turn = 2
    try verify(transitions.advance(snapshot,bg:nil) == nil,"opponent turn")
    snapshot.match.phase = .ended
    try verify(!snapshot.isArenaRecapPhase,"arena end")
    var frame = BGFrame(game:BGGame(id:"bg",start:Date(),mode:"GT_BATTLEGROUNDS"),turn:1)
    try verify(transitions.advance(snapshot,bg:frame) == nil,"initial recruit")
    frame.combat = true
    try verify(transitions.advance(snapshot,bg:frame) == nil,"combat")
    frame.combat = false
    frame.turn = 2
    try verify(transitions.advance(snapshot,bg:frame) != nil,"next recruit")
    frame.segmentID += "-reconnected"
    try verify(transitions.advance(snapshot,bg:frame) == nil,"resume alert")
    let minion = RefMinion(id:"test",name:"elemental",text:nil,tier:1,attack:1,health:1,
                          races:["ELEMENTAL"],isBaconPool:true,mechanics:["TAUNT"])
    try verify(BGShopHighlights.matches(minion,filters:["Elementals"]) &&
               BGShopHighlights.matches(minion,filters:["TAUNT"]) &&
               !BGShopHighlights.matches(minion,filters:["Mechs"]) &&
               BGShopHighlights.autoTribe("TB_BaconShop_HERO_78_SKIN_A") == "Elementals","shop highlights")
    let copy = TrackerCardSeed(name:"a",cost:3,count:1,marker:nil,cardID:"A")
    let used = TrackerCardSeed(name:"a",cost:1,count:1,marker:"gift",cardID:"A")
    let second = TrackerCardSeed(name:"a",cost:3,count:1,marker:nil,cardID:"B")
    let unknown = TrackerCardSeed(name:"?",cost:0,count:2,marker:nil)
    let zones = [TrackerZoneSeed(id:"Deck",label:"",total:4,cards:[copy,second,unknown],shaded:false,showTotal:nil),
                 TrackerZoneSeed(id:"Other",label:"",total:1,cards:[used],shaded:true,showTotal:nil)]
    let flat = TrackerZoneSeed.flatten(zones,combine:false,usedLast:true)[0]
    try verify(flat.total == 5 && flat.cards.last?.spent == true && Set(flat.cards.map(\.id)).count == 4,"used last")
    var fromTwo = zones
    fromTwo[1] = TrackerZoneSeed(id:"Other",label:"",total:1,cards:[TrackerCardSeed(name:"a",cost:3,count:1,marker:"gift",cardID:"A",originLabel:"来源")],shaded:true,showTotal:nil)
    let distinct = TrackerZoneSeed.flatten(fromTwo,combine:true,usedLast:true)[0]
    try verify(distinct.cards.filter { $0.cardID == "A" }.count == 2,"preserve generated sources")
    let merged = TrackerZoneSeed.flatten(zones,combine:true,usedLast:true)[0]
    try verify(merged.cards.count == 3 && merged.cards.first { $0.cardID == "A" }?.count == 2 &&
               merged.cards.first { $0.cardID == nil }?.name == "?","preserve card identity and unknowns")
    var m = LiveMatch()
    func line(_ s:String) { m.consume("D 00:00:00.0000000 GameState.DebugPrintPower() - " + s) }
    line("CREATE_GAME")
    line("Player EntityID=2 PlayerID=1 GameAccountId=[hi=0 lo=0]")
    m.phase = .battle
    for (i,kind) in ["MINION","WEAPON","LOCATION","ENCHANTMENT"].enumerated() {
      line("FULL_ENTITY - Creating ID=\(10+i) CardID=C\(i)")
      line("tag=CONTROLLER value=1")
      line("tag=CARDTYPE value="+kind)
      line("tag=ZONE value=PLAY")
    }
    line("tag=CREATOR value=10")
    line("tag=ATTACHED value=2")
    try verify(m.activeEffects(1,enchantment:false) == ["C0"] && m.activeEffects(1,enchantment:true) == ["C3"] &&
               m.activeEffects(2,enchantment:false).isEmpty,"effect targets")
    m.entities[10]?.concealed = true
    try verify(m.activeEffects(1,enchantment:false) == ["C3"],"hidden source")
    m.entities[10]?.concealed = false
    line("tag=ZONE value=GRAVEYARD")
    try verify(m.activeEffects(1,enchantment:false).isEmpty,"expired effect")
    let order = m.entities[12]?.order ?? -1
    try verify(m.boardOrders(includeWeapon:true)[order] == 3 && m.boardOrders(includeWeapon:false)[order] == 2,"weapon order")
    try verify(ConstructedDeckbuilderBackend.requiredRunes([["FROSTRUNE":1],["FROSTRUNE":2],["BLOODRUNE":1]]) == ["Frost","Frost","Blood"],"rune maxima")
    try verify(ConstructedDeckbuilderBackend.requiredRunes([["FROSTRUNE":3,"BLOODRUNE":1]]).isEmpty,"invalid runes")
    m.me = 1
    func choice(_ s:String) { m.consume("GameState.DebugPrintEntityChoices() - " + s) }
    choice("id=42 ChoiceType=GENERAL CountMin=1 CountMax=1")
    choice("Source=[entityName=test id=10 player=1]")
    choice("Entities[0]=[id=31 cardId=ABC player=1]")
    choice("Entities[1]=[id=32 cardId=HIDDEN player=2]")
    choice("Entities[2]=[id=33 cardId= player=1]")
    choice("Entities[3]=[id=34 cardId=DEF player=1]")
    try verify(m.discoveryOptions == ["ABC","DEF"],"local options only")
    m.consume("GameState.DebugPrintEntitiesChosen() - id=42 EntitiesCount=1")
    try verify(m.discoveryOptions.isEmpty,"dismiss after choice")
    m.entities[10]?.owner = 2
    try verify(m.revealedStarterCards(2) == ["C0"],"revealed rune source")
    m.entities[10]?.generated = true
    try verify(m.revealedStarterCards(2).isEmpty,"exclude generated rune sources")
    m.entities[10]?.generated = false
    m.entities[10]?.owner = 1
    for count in 1...7 {
        for own in [true,false] {
            for scale:CGFloat in [0.5,1,1.5,2] {
                let size = CGSize(width:1512,height:863)
                let points = (0..<count).map { BoardOrderLayout.center(index:$0,count:count,own:own,size:size,scale:scale) }
                try verify(abs(points[0].x + points[count-1].x - size.width) < 0.001 &&
                    Set(points.map(\.y)).count == 1 &&
                    abs(points[0].y + 12.25 * scale + 2 - size.height * (own ? 0.468 : 0.300)) < 0.001,"one baseline at normal portrait height")
            }
        }
    }
    print("PASS local discovery, public rune sources and marker alignment")
    line("CHANGE_ENTITY - Updating Entity=10 CardID=C4")
    try verify(m.entities[10]?.transformedFrom == "C0","visible transformation")
    line("CREATE_GAME")
    m.phase = .battle
    func enter(_ id:Int, _ card:String) {
        for tag in ["FULL_ENTITY - Creating ID=\(id) CardID=\(card)", "tag=CONTROLLER value=1", "tag=ZONE value=PLAY", "tag=CARDTYPE value=MINION"] {
            line(tag)
        }
    }
    enter(50,"EDR_840t2")
    for id in 51...53 { enter(id,"DINO_136t") }
    func markers(_ ids:[Int]) -> [Int] {
        let ranks = m.boardOrders(includeWeapon:false)
        return ids.compactMap { m.entities[$0].flatMap { ranks[$0.order] } }
    }
    try verify(markers([50,51,52,53]) == [1,2,3,4],"simultaneous summons keep individual order")
    line("TAG_CHANGE Entity=51 tag=ZONE value=GRAVEYARD")
    try verify(markers([50,52,53]) == [1,2,3],"remaining play order")
    for width in 70...500 {
      let w = CGFloat(width)
      let inset = TrackerGutter.side(forColumn:w)
      try verify(TrackerGutter.columnWidth(w+2*inset) == w && inset > w*0.05,"card overflow geometry")
    }
    print("PASS summon order, removal and hover geometry")
    print("PASS arena phases, turn transitions, highlights, tracker groups, enchantments and board order")
  }

  private static func verifyPackHistory(_ verify:(Bool,String)throws->Void) throws {
    let payload = """
    [
      {"id":"a","name":"Alpha","group":"Main","count":3,"history":[
        {"openedAt":10,"cards":[{"id":"c"},{"id":"r","golden":true}]},
        {"openedAt":20,"cards":[{"id":"c"}]}]},
      {"id":"b","name":"Beta","count":2,"history":[{"openedAt":30,"cards":[{"id":"unknown"}]}]},
      {"id":"c","name":"Gamma","count":1,"catchUp":true,"history":[{"openedAt":40,"cards":[{"id":"r"}]}]},
      {"id":"d","name":"Delta","count":6}
    ]
    """
    let rows = try ProgressFile.read(Data(payload.utf8),as:ProgressItem.self,valid:PackOpening.valid)
    let db = ["c":ArenaOfficialCard(id:"c",dbfId:1,name:"C",rarity:"COMMON"),
              "r":ArenaOfficialCard(id:"r",dbfId:2,name:"R",rarity:"RARE")]
    let all = PackSnapshot(rows,group:"全部",query:"",mainOnly:false,catalog:db)
    try verify(all.total == 12 && all.events.map { $0.event.openedAt } == [40,30,20,10],"pack totals and history")
    try verify(all.ranked.compactMap { $0.score } == [85,5],"best pack scoring and exclusions")
    let filtered = PackSnapshot(rows,group:"全部",query:"ALPHA",mainOnly:true,catalog:db)
    try verify(filtered.total == 3 && filtered.events.count == 2,"pack filters")
    for bad in [payload.replacingOccurrences(of:#""count":3"#,with:#""count":1"#),
                payload.replacingOccurrences(of:#""openedAt":10"#,with:#""openedAt":0"#)] {
      try verify((try? ProgressFile.read(Data(bad.utf8),as:ProgressItem.self,valid:PackOpening.valid)) == nil,"reject corrupt pack history")
    }
    print("PASS pack history, ranking, filters and validation")
  }

  static func run() async throws {
    let prefs = SettingsCenterBackend.shared
    let items = prefs.pages.flatMap(\.sections).flatMap(\.items)
    if CommandLine.arguments.contains("--settings-audit") {
      for page in prefs.pages {
        for i in page.sections.flatMap(\.items) {
          let status = SettingsCenterBackend.supported(i) ? "active" : "stored"
          print(["ITEM",page.id,i.id,i.kind,status,i.label.replacingOccurrences(of:"\n",with:" ")].joined(separator:"\t"))
        }
      }
    }
    func verify(_ value:Bool,_ name:String) throws {
      if !value { throw NSError(domain:name,code:1) }
    }
    try verify(prefs.pages.count == 40 && prefs.groups.count == 13,"catalog")
    try verify(items.filter { $0.kind == "button" }.count == 15,"actions")
    try verify(!items.contains { $0.label.contains("{{") },"placeholders")
    try verify(items.first { $0.id == "bgsSimulatorNumberOfSims" }?.max == 49999,"simulation")
    let odds = prefs.page("battlegrounds-battle-odds")!
    func count(_ query:String) -> Int { prefs.filtered(odds,query:query)?.sections.flatMap(\.items).count ?? 0 }
    try verify(count("bgsSimulatorNumberOfSims") == (prefs.advanced ? 1 : 0) && count("zero-hits-000") == 0,"search")
    prefs.onlyNew = true
    let newRows = prefs.pages.compactMap { prefs.filtered($0,query:"") }.flatMap(\.sections).flatMap(\.items)
    try verify(Set(newRows.map(\.id)) == prefs.unread,"new items")
    prefs.clearFilters()
    try verify(SettingsCenterBackend.key("bgsFullToggle") == "bgHUD","aliases")
    let manual = prefs.page("battlegrounds-overlay")?.sections.flatMap(\.items).first { $0.id == "bgManualDisconnect" }
    try verify(manual?.defaultBool == true && manual.map(SettingsCenterBackend.supported) == true, "manual disconnect setting")
    let retired: Set<String> = ["bgReconnect", "bgAutoReconnect", "bgReconnectAfterBoard"]
    try verify(prefs.page("global-reconnect") == nil && retired.isDisjoint(with: items.map(\.id)),
               "legacy reconnect controls removed")
    let legacy = """
    {"groups":[{"id":"general","label":"General","pageIds":["global-reconnect","test"]}],
     "pages":[{"id":"global-reconnect","title":"Old","group":"General","sections":[]},
              {"id":"test","title":"Keep","group":"General","sections":[{"items":[
                {"id":"bgAutoReconnect","kind":"toggle","label":"Old"},
                {"id":"keep","kind":"toggle","label":"Keep"}]}]}]}
    """
    let migrated = try SettingsCenterBackend.decodeCatalog(Data(legacy.utf8))
    try verify(migrated.groups.first?.pageIds == ["test"] && migrated.pages.map(\.id) == ["test"]
      && migrated.pages.first?.sections.first?.items.map(\.id) == ["keep"], "legacy settings migration")
    try verify(SettingsShortcut.valid("Ctrl+Shift+G",for:"bgShortcut") &&
      !SettingsShortcut.valid("Shift+G",for:"bgShortcut") && !SettingsShortcut.valid("Tab",for:"mainShortcut"),"safe shortcuts")
    let history = ReplaysBackend()
    func sample(_ id:Int,_ mode:String,at date:Date = Date(),outcome:ReplayOutcome = .win) -> ReplayRecord {
      ReplayRecord(id:String(id),dateGroup:"",outcome:outcome,gameMode:mode,region:"Local",
                   playerClass:"Mage",opponentClass:"Hunter",opponent:"",duration:"",rankText:"",
                   placement:nil,timeline:[],playedAt:date)
    }
    history.records = [sample(3,"Wild"),sample(4,"Battlegrounds"),sample(2,"Friendly"),
                       sample(0,"Standard"),sample(6,"Brawl"),sample(5,"Arena"),sample(1,"Casual")]
    var arenaNormal = sample(7,"Arena"), underground = sample(8,"Arena")
    var solo = sample(9,"Battlegrounds"), duo = sample(10,"Battlegrounds")
    arenaNormal.variant = "Arena Normal"; underground.variant = "Arena Underground"
    solo.variant = "Battlegrounds Solo"; duo.variant = "Battlegrounds Duos"
    var privateMatch = sample(12,"Battlegrounds")
    privateMatch.variant = BGGame(id:"private",start:Date(),mode:"GT_BATTLEGROUNDS_FRIENDLY").replayVariant
    history.records += [arenaNormal,underground,solo,duo,sample(11,"Twist"),privateMatch,sample(13,"Classic")]
    for option in history.gameModeOptions {
      history.gameMode = option
      let expected = history.records.filter { option == "All game modes" || $0.gameMode == option || $0.variant == option || (option == "Ranked" && ["0","3","11","13"].contains($0.id)) }
      try verify(!expected.isEmpty && Set(history.filteredRecords.map(\.id)) == Set(expected.map(\.id)),option)
      history.heroQuery = "mage"
      try verify(history.filteredRecords.count == expected.count,"hero+mode")
      history.heroQuery = " 法师 "
      history.opponentQuery = "猎人"
      try verify(history.filteredRecords.count == expected.count,"Chinese class names")
      history.opponentQuery = "牧师"
      try verify(history.filteredRecords.isEmpty,"exclude unmatched opponent")
      history.opponentQuery = ""
      history.heroQuery = ""
    }
    history.gameMode = "All game modes"
    try verify(history.filteredRecords.count == 14,"reset modes")
    print("PASS replay mode filtering, subtypes and reset",history.gameModeOptions.count)
    try verify(BGBannedTribes.missing(["Demons","Dragons"]).isEmpty,"incomplete tribes")
    try verify(BGBannedTribes.missing(Array(BGStore.tribes.prefix(5))).count == BGStore.tribes.count-5,"banned tribes")
    try verify(SettingsCenterBackend.key("decktracker-overlays::arenaDraftOverlayScale") == SettingsCenterBackend.key("arena-general::arenaDraftOverlayScale"),"arena slider aliases")
    try desktopAndOverlayChecks(verify)
    try await PartnerChecks.run(verify)
    let portraits = CosmeticEntry.items("portraits",cards:ZhCardIndex.shared.cards)
    try verify(portraits.first { $0.id == "HERO_11" }?.health == 30 &&
               portraits.first { $0.id == "TB_BaconShop_HERO_34_SKIN_A" }?.health == 60,"portrait health")
    try verify(BGHeroArtStore.heroMask != nil && BGHeroArtStore.heroMask?.size == BGHeroArtStore.heroFrame?.size,
               "portrait texture alignment")
    try CounterChecks.run()
    history.opponentQuery = "no matches"
    let now = Calendar.current.date(from:DateComponents(year:2026,month:1,day:2,hour:13))!
    let start = Calendar.current.date(byAdding:.day,value:-7,to:now)!
    history.records = [
      sample(0,"Standard",at:start), sample(1,"Casual",at:now.addingTimeInterval(-120)),
      sample(2,"Friendly",at:now.addingTimeInterval(-60),outcome:.tie), sample(3,"Wild",at:now,outcome:.loss),
      sample(4,"Battlegrounds",at:now), sample(5,"Arena",at:now), sample(6,"Brawl",at:now),
      sample(14,"Wild",at:start.addingTimeInterval(-1)), sample(15,"Standard",at:now.addingTimeInterval(1))
    ]
    let recent = history.recentConstructed(asOf:now)
    try verify(recent.map(\.outcome.shortLabel) == ["负","平","胜","胜"],"weekly replay results are independent of turn order")
    try verify(history.filteredRecords.isEmpty && recent.map(\.id) == ["3","2","1","0"],"rolling week across years, independent filters and modes")
    try verify(history.recentConstructed(asOf:now.addingTimeInterval(1)).map(\.id) == ["15","3","2","1"],"rolling replay boundary")
    try verify(history.recentConstructed(asOf:start.addingTimeInterval(-2)).isEmpty,"empty week")
    history.watch(recent[1])
    try verify(history.showingDetail && history.selectedReplay.id == "2","recent replay selection")
    print("PASS weekly replays, boundaries, routing and shortcut validation")
    let valid = #"[{"id":"a","name":"One","count":2}]"#
    let invalid = #"[{"id":"a","name":"One","count":2},{"id":"a","name":"Two","count":1}]"#
    for payload in [valid,invalid] {
      let result = try? ProgressFile.read(Data(payload.utf8),as:ProgressItem.self) { _ in true }
      try verify((result != nil) == (payload == valid),"progress import")
    }
    try verifyPackHistory(verify)
    let rail = AppSection.rail
    try verify(rail.map(\.tabs.count) == [7,8,5,3,1,1,2,5,1,1,1,3,1,1] &&
      Set(rail).count == 14 && rail.allSatisfy { Set($0.tabs.map(\.id)).count == $0.tabs.count }, "main routes")
    try verify(StreamRoom.script?.contains("globalThis.firestoneProbe") == true &&
      ["https://www.douyu.com/8834570", "https://www.huya.com/139473"].allSatisfy { StreamRoom.allowed(URL(string:$0)!) } &&
      ["http://www.huya.com/1","https://douyu.com.example.org/","https://user@huya.com/1","https://huya.com:123/"].allSatisfy { !StreamRoom.allowed(URL(string:$0)!) },
      "AI stream resource and room validation")
    let huya = URL(string:"https://www.huya.com/139473")!
    let douyu = URL(string:"https://www.douyu.com/8834570")!
    let agent = StreamRoom.playerAgent(huya)
    try verify((Bundle(path:"/Applications/Safari.app") == nil ||
                (agent?.contains(" Version/") == true && agent?.contains(" Safari/") == true)) &&
      StreamRoom.playerAgent(douyu) == nil &&
      StreamRoom.playerAgent(URL(string:"https://www.huya.com.example.org/139473")!) == nil &&
      StreamRoom.updatePage(URL(string:"https://www.huya.com/updateVersion?from=room")!) &&
      !StreamRoom.updatePage(huya) && !StreamRoom.updatePage(douyu), "Huya desktop player compatibility")
    try verify(!StreamRoom.needsNewBatch(lastWrite:nil,now:2,cut:true) &&
      !StreamRoom.needsNewBatch(lastWrite:2,now:4,cut:false) &&
      StreamRoom.needsNewBatch(lastWrite:2,now:6,cut:false) &&
      StreamRoom.needsNewBatch(lastWrite:2,now:4,cut:true), "stream continuity after dropped callbacks")
    let samplesOK = try StreamSamplesCheck.run()
    try verify(samplesOK, "AI three-frame review, grouping, export and image changes")
    let aiOK = try AICheck.run()
    try verify(aiOK, "AI coaching, instruction matching and offline policy")
    var damage = DamagePlan()
    damage.attacks = [4,6,7,2,8,0,0]
    damage.direct = 5
    damage.blocked = 2
    try verify(damage.remaining == 0,"damage bound")
    if CommandLine.arguments.contains("--feeds-check") {
      let b = TavernBrawlMetaBackend(), s = StreamsBackend()
      await b.loadIfNeeded()
      await s.loadIfNeeded()
      print("Public data: \(b.entries.count) classes, \(b.details?.stats.count ?? 0) decks, \(s.streams.count) streams")
      try verify(b.entries.contains { stat in
        guard let code = stat.deckCode else { return false }
        return LiveDeck.decode(code,name:"") != nil
      } || b.entries.allSatisfy { $0.deckCode == nil },"brawl deck decoding")
      try verify(b.error == nil && !b.entries.isEmpty && b.details != nil && s.error == nil,"feeds")
    }
    let before = try prefs.exportPreferences()
    for bad in [#"{}"#,#"{"numbers":{"bgsSimulatorNumberOfSims":99999}}"#,#"{"choices":{"locale":"xyz"}}"#] {
      do { try prefs.restore(Data(bad.utf8)); throw NSError(domain:"bad import accepted",code:1) }
      catch is CocoaError {}
    }
    try verify(before == (try prefs.exportPreferences()),"atomic import")
    // Preference writes are restricted to the standalone SwiftPM binary's test domain.
    if Bundle.main.bundleIdentifier == nil {
      defer { try? prefs.restore(before) }
      prefs.setFlag("bgAutoReconnect",true)
      prefs.setFlag("bgReconnectAfterBoard",true)
      try verify(BGDisconnectMode.current == .off,"retired flags cannot enable automatic disconnect")
      prefs.setFlag(BGDisconnectMode.automaticKey,true)
      try verify(BGDisconnectMode.current == .start,"automatic disconnect on combat")
      prefs.setFlag(BGDisconnectMode.boardKey,true)
      try verify(BGDisconnectMode.current == .board,"wait for opponent board")
      prefs.setFlag(BGDisconnectMode.automaticKey,false)
      try verify(BGDisconnectMode.current == .off,"board option requires automatic disconnect")
      print("PASS reconnect menu defaults and both trigger modes")
      prefs.advanced = false
      try verify(count("bgsSimulatorNumberOfSims") == 0 && count("模拟次数") == 1,"advanced off")
      prefs.advanced = true
      try verify(count("模拟次数") == 2,"advanced on")
      prefs.setFlag("bgsFullToggle",false)
      try verify(!prefs.flag("bgHUD"),"HUD toggle")
      prefs.chooseShortcut("mainShortcut","B")
      try verify(SettingsShortcut.key("bgShortcut") == "C","shortcut swap")
      prefs.chooseShortcut("bgShortcut","")
      prefs.chooseShortcut("hudShortcut","")
      prefs.chooseShortcut("mainShortcut","Ctrl+Shift+G")
      prefs.chooseShortcut("poolShortcut","Ctrl")
      prefs.setFlag("bgsShowSimResultsOnlyOnRecruit",true)
      prefs.setFlag("bgsHideSimResultsOnRecruit",true)
      try verify(!prefs.flag("bgsShowSimResultsOnlyOnRecruit"),"exclusive")
      prefs.numbers["bgsSimulatorNumberOfSims"] = 12345
      let roundtrip = try prefs.exportPreferences()
      prefs.resetAll()
      try prefs.restore(roundtrip)
      try verify(!prefs.flag("bgHUD") && prefs.amount("bgsSimulatorNumberOfSims") == 12345,"roundtrip")
      try verify(SettingsShortcut.key("bgShortcut").isEmpty && SettingsShortcut.key("hudShortcut").isEmpty &&
                 SettingsShortcut.key("mainShortcut") == "Ctrl+Shift+G" && SettingsShortcut.poolModifier == .control,"cleared shortcut restore")
      print("PASS advanced, defaults, shortcuts and export round trip")
    }
    if CommandLine.arguments.contains("--translations-check") {
      let labels = try await SettingsText.load("enUS")
      let ai = try await SettingsText.load("zhCN",ai:true)
      try verify(labels.count > 100 && ai["On Firestone launch"] != nil,"translations")
      print("PASS translations",labels.count,ai.count)
    }
    print("PASS settings",prefs.pages.count,items.count,items.filter { SettingsCenterBackend.supported($0) }.count)
  }
}
