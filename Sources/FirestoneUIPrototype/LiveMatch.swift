import Foundation

struct LiveDeck: Equatable {
    let name: String
    let code: String
    let cards: [String:Int]
    let format: String

    static var ids: [String:String] { ZhCardIndex.shared.ids }

    static func decode(_ code: String, name: String) -> LiveDeck? {
        guard let data = Data(base64Encoded: code) else { return nil }
        var index = 0
        func read() -> Int? {
            var result = 0
            for shift in stride(from: 0, through: 28, by: 7) {
                guard index < data.count else { return nil }
                let b = data[index]
                index += 1
                result |= Int(b & 127) << shift
                if b < 128 { return result }
            }
            return nil
        }
        guard read() == 0, read() == 1, let format = read(), let heroes = read(), (1...5).contains(heroes) else { return nil }
        for _ in 0..<heroes { guard read() != nil else { return nil } }
        var cards = [String:Int]()
        let ids = Self.ids
        for copies in 1...3 {
            guard let count = read(), count <= 100 else { return nil }
            for _ in 0..<count {
                guard let dbf = read(), let n = copies == 3 ? read() : copies, (1...100).contains(n) else { return nil }
                cards[ids[String(dbf)] ?? "#\(dbf)", default: 0] += n
            }
        }
        guard !cards.isEmpty else { return nil }
        return LiveDeck(name: name, code: code, cards: cards, format: [1:"Wild",2:"Standard",3:"Twist"][format] ?? "")
    }
}

struct LiveDeckLog {
    var decks = [String:LiveDeck]()
    var selectionStamp = ""
    var queues = [(String,LiveDeck)]()
    // Keep failed/incomplete queue headers as boundaries. A missing new code
    // must never make a cancelled, older queue the winner.
    private var attempts = [String]()
    private var arenaStarts = [String]()
    static func seconds(_ stamp:String) -> Double? {
        let t = stamp.split(separator:":").compactMap { Double($0) }
        guard t.count == 3 else { return nil }
        return t[0]*3600+t[1]*60+t[2]
    }
    private func belongs(_ stamp:String, to match:LiveMatch) -> Bool {
        guard let start = Self.seconds(match.startStamp), let time = Self.seconds(stamp) else { return false }
        func age(_ t:Double) -> Double { t <= start ? start-t : start-t+86400 }
        return age(time) <= 1200 && age(time) < (Self.seconds(match.previousStart).map(age) ?? 86400)
    }
    func queued(for match:LiveMatch) -> LiveDeck? {
        guard !match.isArena else { return nil }
        let attempt = attempts.last { belongs($0,to:match) }
        guard let (stamp,deck) = queues.last(where:{ belongs($0.0,to:match) }),
              attempt == nil || attempt == stamp else { return nil }
        if match.format.isEmpty || match.format == deck.format { return deck }
        // A Standard deck can be queued unchanged on the Wild ladder.
        // Require this game's explicit queue and use the played format for stats.
        guard match.constructed, attempt == stamp, match.format == "Wild", deck.format == "Standard" else { return nil }
        return LiveDeck(name:deck.name,code:deck.code,cards:deck.cards,format:match.format)
    }
    func arenaLaunch(for match:LiveMatch) -> (started:Bool, deck:ArenaLaunch?) {
        guard match.isArena, let stamp = arenaStarts.last(where:{ belongs($0,to:match) }) else {
            return (false,nil)
        }
        return (true, arenaRecords.last { !$0.edited && $0.launchStamp == stamp }?.deck)
    }
    private var launchStamp = ""
    var selected: LiveDeck?
    // Arena launch codes can have an empty "###" line. They never belong
    // to the constructed selection history or the player's saved decks.
    struct ArenaLaunch: Equatable {
        let id:String
        let cards:[String:Int]
    }
    struct ArenaRecord: Equatable {
        let deck:ArenaLaunch
        let stamp:String
        let edited:Bool
        var launchStamp:String?
        var cards:[String] {
            deck.cards.keys.sorted().flatMap { Array(repeating:$0,count:deck.cards[$0] ?? 0) }
        }
    }
    // Keep these independent of the Arena.log cursor so older saves resume in place.
    private(set) var arenaRecords = [ArenaRecord]()
    private var readingEdit = false
    private(set) var arenaDeck: ArenaLaunch?
    private var readingArena = false
    private var finding = false
    private var name = ""
    private var key = ""
    mutating func consume(_ line: String) {
        let fields = line.split(separator: " ", maxSplits: 2)
        guard fields.count == 3 else { return }
        let body = fields[2].trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasSuffix("With Deck:") || body == "Deck Contents Received:" || body == "Finished Editing Deck:" {
            readingEdit = body == "Finished Editing Deck:"
            readingArena = body == "Starting Arena Game With Deck:"
            if readingArena {
                arenaDeck = nil
                launchStamp = String(fields[1])
                arenaStarts.append(launchStamp)
            }
            finding = body == "Finding Game With Deck:"
            if finding { selected = nil; selectionStamp = String(fields[1]); attempts.append(selectionStamp) }
            name = ""; key = ""
        } else if body.hasPrefix("### ") { name = String(body.dropFirst(4)) }
        else if body.hasPrefix("# Deck ID: ") { key = String(body.dropFirst(11)) }
        else if readingArena || (readingEdit && name.isEmpty) {
            guard !body.hasPrefix("#") else { return }
            let edit = readingEdit
            readingEdit = false
            readingArena = false
            guard !key.isEmpty, let deck = LiveDeck.decode(body,name:"Arena"),
                  deck.cards.values.reduce(0,+) == 30,
                  !deck.cards.keys.contains(where:{ $0.hasPrefix("#") }) else { return }
            let record = ArenaLaunch(id:key,cards:deck.cards)
            if !edit { arenaDeck = record }
            arenaRecords.append(.init(deck:record,stamp:String(fields[1]),edited:edit,launchStamp:edit ? nil : launchStamp))
        } else if !name.isEmpty, let deck = LiveDeck.decode(body, name: name) {
            decks[key.isEmpty ? name : key] = deck
            if finding { selected = deck; queues.append((selectionStamp,deck)) }
            finding = false
            name = ""
        }
    }
}

// Log IDs are local to one match. Never store the identity of a hidden card.
struct OpponentHandEntry: Codable, Equatable {
    let entityID: Int
    let turn: Int
    // Old replays only know whether this was an opening card.
    enum Decision:String,Codable { case kept, replaced }
    var fromMulligan: Bool? = nil
    var isCoin: Bool? = nil
    var decision: Decision? = nil
    enum Badge:Equatable { case coin, kept, replaced, opening, round(Int) }
    var badge:Badge {
        if isCoin == true { return .coin }
        switch decision {
        case .kept: return .kept
        case .replaced: return .replaced
        case nil: return fromMulligan == true ? .opening : .round(round)
        }
    }
    var round: Int { max(1,(turn+1)/2) }
}

struct LiveEntity: Equatable {
    var owner = 0, position = 0, entered = 0, attack = 0
    var zone = "", card = "", type = "", original = ""
    var progress = 0, goal = 0
    var isObjective = false, divineShield = false
    var cost: Int?, lastHandCost: Int?, script1: Int?, script2: Int?, stacks: Int?
    var attached = 0, creator = 0, order = 0
    var transformedFrom:String?
    var pendingSummon = false
    var isGift = false
    var maxHealth:Int?
    var damage = 0, armor = 0
    var silenced = false, taunt = false
    var heroClass = ""
    var exhausted = false, frozen = false, cannotAttack = false, dormant = false
    var enteredDuringMulligan = false
    var opponentDecision:OpponentHandEntry.Decision?
    var knownReturn = false
    // A replacement entity is not a second original draw. Keep the inference
    // deck-only so a hidden hand or a later reveal always uses the real log.
    var createdDuringBattle = false
    var inferredDeckCard: String?
    var deckIdentity: String { card.isEmpty && zone == "DECK" ? inferredDeckCard ?? "" : card }
    // A raw CardID alone is not proof that the opponent's hand was revealed.
    var publicHandIdentity = false
    var openingDraw = false, openingCreation = false
    // A display hint only. Never write an inferred card into the game log or statistics.
    var inferredCoin = false
    var visibleCoin:Bool { !concealed && (inferredCoin || (publicHandIdentity && card == "GAME_005")) }
    /// Sticky: this entity has belonged to me. When 黑暗贿赂 (or a similar effect) hands a
    /// drawn card to the opponent, CONTROLLER changes but the card is still out of our deck.
    var wasMine = false
    // A transformation can add CREATOR to an existing card in play. Its
    // current form is generated, but the original already left a real deck.
    var originalDeckOwner: Int?
    func countsAgainstDeck(of player:Int) -> Bool {
        wasMine && !createdDuringBattle && (!generated || originalDeckOwner == player) && isCard && !original.isEmpty &&
            ["HAND","PLAY","SECRET","GRAVEYARD","REMOVEDFROMGAME","SETASIDE"].contains(zone)
    }
    var generated = false, concealed = false
    var isCard: Bool { !["GAME","PLAYER","ENCHANTMENT","HERO","HERO_POWER"].contains(type) }
}

struct LiveMatch {
    enum Phase: String { case waiting, mulligan, battle, ended }
    var phase = Phase.waiting
    var type = "", format = ""
    var me: Int?
    var counters = [Int:[String:Int]]()
    var tracked = MatchCounterHistory()
    private var playTarget: Int?
    private var playCost: Int?
    private var playSource: LiveEntity?
    private var latestChoice: Int?
    private var pendingOptions = [Int:String]()
    var discoveryOptions:[String] {
        guard phase == .battle, latestChoice != nil else { return [] }
        return pendingOptions.sorted { $0.key < $1.key }.map(\.value)
    }
    func revealedStarterCards(_ player:Int) -> [String] {
        entities.values.compactMap { card in
            guard card.owner == player, card.isCard, !card.generated, !card.wasMine,
                  !card.concealed, card.transformedFrom == nil, !card.card.isEmpty,
                  card.card != "GAME_005", ["PLAY","GRAVEYARD"].contains(card.zone)
            else { return nil }
            return card.card
        }
    }
    private var pendingPlagues = Set<Int>()
    private var players = [Int:Int]()
    private var aliases = [String:Int]()
    func hero(_ player:Int) -> String? {
        entities.values.first { $0.owner == player && $0.zone == "PLAY" && $0.type == "HERO" }?.heroClass
    }
    var turn = 0
    var started = Date()
    var serial = 0
    var firstPlayer: Int?
    var elapsed = [Int:Int]()
    var played = [Int:[String]]()
    /// Count of Argus portals shuffled into each player's deck after the game started.
    /// The opening 「第一道阿古斯传送门」 (already in the deck during mulligan) is not counted.
    var argusPortalShuffles = [Int:Int]()
    private var pendingArgusPortalDeck = Set<Int>()
    static let argusPortalIDs: Set<String> = ["TIME_020t2","TIME_020t3","TIME_020t4","TIME_020t5"]
    static func isArgusSource(_ id:String) -> Bool {
        // TIME_020t2t / TIME_020t3t are minions spawned for the other player.
        id == "TIME_020" || argusPortalIDs.contains(id)
    }
    var opening = [Int:String]()
    var decisions = [String:Bool]()
    var outcome: Bool?
    var tied = false
    var events = [MatchEvent]()
    var sessionDate: Date?
    var previousStart = ""
    var startStamp = ""
    var duration: Int?
    var displayNames = [Int:String]()
    private var reportedNames = [Int:String]()
    private var nameCandidates = Set<String>()
    var accountIDs = [Int:String]()
    var classes = [Int:String]()
    var startDate: Date?
    var activePlayer: Int? { firstPlayer.map { turn % 2 == 1 ? $0 : 3-$0 } }
    // A self-shuffle (e.g. Adaptive Amalgam) can briefly put the old
    // entity in DECK, then replace it with a hidden one. Match only direct
    // children of that effect, never an enclosing play or sibling trigger.
    private struct ReturnTrigger {
        let source:Int
        let card:String
        let destination:Int
        let copyToOpponent:Bool
        var created = [Int]()
        var sourceEnteredDeck = false
        var shuffled = false
    }
    private var returnsByDepth = [Int:ReturnTrigger]()
    private mutating func finishReturn() {
        guard let trigger = returnsByDepth.removeValue(forKey:blockDepth), trigger.shuffled,
              trigger.copyToOpponent || (trigger.sourceEnteredDeck &&
                entities[trigger.source]?.zone == "GRAVEYARD") else { return }
        let candidates = trigger.created.filter {
            guard let e = entities[$0] else { return false }
            return e.zone == "DECK" && e.owner == trigger.destination && e.isCard
        }
        guard candidates.count == 1, let id = candidates.first,
              let card = entities[id]?.card, card.isEmpty || card == trigger.card else { return }
        if card.isEmpty { entities[id]?.inferredDeckCard = trigger.card }
    }

    private var blockDepth = 0
    private var playID: Int?
    private var blockSourceCard: String?
    var secretEvidence = SecretEvidence()
    var observations: [String] {
        let sets = secretIDs().map { secretEvidence.tests[$0] ?? [] }
        return sets.dropFirst().reduce(sets.first ?? []) { $0.intersection($1) }.sorted()
    }
    func secretIDs() -> Set<Int> {
        guard let me else { return [] }
        return Set(entities.compactMap { id,e in
            e.owner != me && e.owner > 0 && e.zone == "SECRET" && e.goal == 0 && !e.isObjective && e.isCard ? id : nil
        })
    }
    // Transient game-local entity IDs only. The hand fan can reorder during a
    // redraw. A position or an unobserved identity is never a mulligan decision.
    private struct OpponentDeal {
        let initial:Set<Int>
        var returned = Set<Int>()
        var incoming = Set<Int>()
    }
    private var opponentDeal:OpponentDeal?
    var opponentHandEntries = [OpponentHandEntry]()
    var opponentHand: [OpponentHandEntry] {
        guard let me else { return [] }
        return entities.filter { $0.value.owner == 3-me && $0.value.zone == "HAND" }
            .sorted { ($0.value.position,$0.key) < ($1.value.position,$1.key) }
            .map { OpponentHandEntry(entityID:$0.key, turn:$0.value.entered,
                                    fromMulligan: $0.value.enteredDuringMulligan ? true : nil,
                                    isCoin: $0.value.visibleCoin ? true : nil,
                                    decision:$0.value.opponentDecision) }
    }

    func attack(_ player:Int) -> Int {
        var minions = 0, weapon = 0
        var hero: LiveEntity?
        for e in entities.values where e.owner == player && e.zone == "PLAY" {
            switch e.type {
            // Dormant minions occupy a board slot but contribute no attack.
            // EXHAUSTED is separate and changes after ordinary attacks.
            case "MINION" where !e.dormant: minions += max(0,e.attack)
            case "WEAPON": weapon = max(weapon,e.attack)
            case "HERO": hero = e
            default: break
            }
        }
        // HERO.ATK already includes the equipped weapon and active skill buffs.
        // Off turn the weapon sleeps, so retain its printed board contribution.
        guard let hero else { return minions + weapon }
        if hero.dormant || hero.frozen || hero.cannotAttack { return minions }
        if let activePlayer, activePlayer != player { return minions + weapon }
        if hero.exhausted { return minions }
        return minions + (hero.attack > 0 || activePlayer != nil ? max(0,hero.attack) : weapon)
    }
    func logDate(_ line:String) -> Date {
        let fields = line.dropFirst(2).prefix(8).split(separator:":").compactMap { Int($0) }
        guard fields.count == 3,let time = Calendar.current.date(bySettingHour:fields[0],minute:fields[1],second:fields[2],of:sessionDate ?? Date()) else { return Date() }
        if let base = sessionDate { return time < base ? time.addingTimeInterval(86400) : time }
        return time.timeIntervalSinceNow > 60 ? time.addingTimeInterval(-86400) : time
    }
    private mutating func completePlay() {
        defer { playID = nil; playTarget = nil; playCost = nil; playSource = nil }
        guard let id = playID, let e = entities[id], e.owner > 0, !e.card.isEmpty, !e.concealed,
              e.zone != "HAND", e.zone != "DECK", e.zone != "SECRET" || e.owner == me || e.goal > 0 else { return }
        let source = playSource.flatMap { $0.card.isEmpty || $0.concealed || $0.owner == 0 ? nil : $0 } ?? e
        tracked.play(source, turn:turn, cost:playCost ?? e.lastHandCost, target:playTarget, local:me)
        if source.type == "LOCATION" && source.zone == "PLAY" { return }
        played[e.owner,default:[]].append(source.card)
        events.append(.init(turn:turn, player:e.owner, action:"Play", card:source.card))
        let kind = source.type.isEmpty ? e.type : source.type
        if kind == "MINION" && e.zone == "PLAY" { secretEvidence.playedMinionTurn[id] = turn }
        if e.owner == me { testPlayedCard(kind,source:source,played:e) }
    }
    var entities = [Int:LiveEntity]()
    private var nextPlayOrder = 0
    private var focus: Int?
    private var localCandidates = Set<Int>()
    private var masked = Set<Int>()
    var isBrawl:Bool { type.hasPrefix("GT_TAVERNBRAWL") || type == "GT_TAVERN_BRAWL" }
    var constructed: Bool { ["GT_RANKED","GT_CASUAL","GT_FRIENDLY"].contains(type) }

    private func number(_ s: String, _ key: String) -> Int? {
        guard let r = s.range(of: key) else { return nil }
        return Int(s[r.upperBound...].prefix(while: \.isNumber))
    }
    private func blockTarget(_ s:String) -> Int? {
        guard let r = s.range(of:" Target=") else { return nil }
        let target = String(s[r.upperBound...])
        return number(target," id=") ?? Int(target.prefix(while:\.isNumber))
    }
    private func entity(_ s: String) -> Int? {
        number(s, " id=") ?? number(s, "Entity=")
    }

    // Keep full player tags local to this match. History and timers can
    // continue using their short display names.
    func trackerName(_ seat:Int, streamer:Bool) -> String? {
        guard !streamer else { return nil }
        return reportedNames[seat] ?? displayNames[seat]
    }

    private mutating func observeName(_ text:String, field:String) {
        guard let r = text.range(of:field) else { return }
        let token = text[r.upperBound...].prefix { !$0.isWhitespace && $0 != "," }
        guard let separator = token.lastIndex(of:"#"), separator != token.startIndex,
              !token.hasPrefix("["), !token.hasPrefix("UNKNOWN") else { return }
        let digits = token[token.index(after:separator)...]
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return }
        if nameCandidates.insert(String(token)).inserted { reconcileOpponentName() }
    }

    private mutating func reconcileOpponentName() {
        guard let me, let own = reportedNames[me], reportedNames[3-me] == nil else { return }
        let other = nameCandidates.filter { token in
            own.contains("#") ? token != own : token.prefix(while:{ $0 != "#" }) != own
        }
        displayNames[3-me] = other.count == 1 ? other.first : nil
    }

    mutating func consume(_ line: String) {
        if let r = line.range(of: "GameState.DebugPrintGame() - ") {
            let s = line[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("GameType=") { type = String(s.dropFirst(9)) }
            if s.hasPrefix("FormatType=FT_") { format = String(s.dropFirst(14)).capitalized }
            if let id = number(s,"PlayerID="), let r = s.range(of:"PlayerName=") {
                let name = String(s[r.upperBound...])
                aliases[name] = id
                if !name.isEmpty, !name.hasPrefix("UNKNOWN") {
                    reportedNames[id] = name
                    displayNames[id] = name.components(separatedBy:"#")[0]
                }
            }
            if let id = number(s,"PlayerID="), s.contains("PlayerName=UNKNOWN HUMAN PLAYER") {
                masked.insert(id)
                if masked.count == 1 && (id == 1 || id == 2) { me = 3-id }
                else { me = nil }
                markEntitiesInMyDeck()
            }
            reconcileOpponentName()
            return
        }
        // During mulligan the task list can name the current player long
        // before GameState does. Never replay its card, turn or counter events.
        if serial > 0, !type.hasPrefix("GT_BATTLEGROUNDS"), phase != .ended,
           me.flatMap({ displayNames[3-$0] }) == nil, line.utf8.contains(UInt8(ascii:"#")) {
            if line.contains("PowerTaskList.DebugPrintPower() - ") {
                observeName(line,field:" Entity=")
                return
            }
            if line.contains("GameState.DebugPrintEntityChoices() - ") || line.contains("GameState.DebugPrintEntitiesChosen() - ") {
                observeName(line,field:" Player=")
            }
        }
        if phase == .battle, let start = line.range(of:"GameState.DebugPrintEntityChoices() - ") {
            let data = String(line[start.upperBound...]).trimmingCharacters(in:.whitespaces)
            if data.hasPrefix("id=") {
                pendingOptions.removeAll()
                latestChoice = data.contains("ChoiceType=GENERAL") ? number(data,"id=") : nil
            } else if data.hasPrefix("Source="), let choice = latestChoice,
                      let id = number(data," id=") ?? number(data,"Source="), let source = entities[id],
                      source.owner > 0, !source.concealed, !source.card.isEmpty {
                tracked.choiceSource[choice] = (source.owner,source.card)
            } else if data.hasPrefix("Entities["), let index = number(data,"Entities["),
                      let choice = latestChoice, let me, number(data," player=") == me,
                      tracked.choiceSource[choice]?.0 == me,
                      let field = data.range(of:" cardId=") {
                let card = String(data[field.upperBound...].prefix { !$0.isWhitespace && $0 != "]" })
                if !card.isEmpty { pendingOptions[index] = card }
            }
            return
        }
        if phase == .battle, let start = line.range(of:"GameState.DebugPrintEntitiesChosen() - ") {
            let data = String(line[start.upperBound...]).trimmingCharacters(in:.whitespaces)
            if data.hasPrefix("id="), let id = number(data,"id="), id == latestChoice {
                latestChoice = nil
                pendingOptions.removeAll()
            }
            if data.hasPrefix("id="), let id = number(data,"id="), (number(data,"EntitiesCount=") ?? 0) > 0,
               let (p,source) = tracked.choiceSource.removeValue(forKey:id) {
                tracked.choices[p,default:[]].append(source)
            }
            return
        }
        guard let r = line.range(of: "GameState.DebugPrintPower() - ") else { return }
        let s = line[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        if s.utf8.contains(UInt8(ascii:"#")) { observeName(s,field:"Entity=") }
        if s == "CREATE_GAME" {
            let next = serial + 1
            let previous = startStamp
            let base = sessionDate
            self = LiveMatch()
            sessionDate = base
            previousStart = previous
            serial = next
            startStamp = String(line.dropFirst(2).prefix(16))
            startDate = logDate(line)
            return
        }
        guard serial > 0, phase != .ended || s.contains("tag=PLAYSTATE ") else { return }
        if !s.hasPrefix("tag=") { focus = nil }
        if s.hasPrefix("BLOCK_START") {
            if blockDepth == 0 {
                // The block header's cardId= can be empty before the entity is revealed, so
                // prefer the already-known card on the block source entity (GameState stream).
                blockSourceCard = entity(s).flatMap { entities[$0]?.card }.flatMap { $0.isEmpty ? nil : $0 }
                if blockSourceCard == nil, let r = s.range(of: "cardId=") {
                    let card = String(s[r.upperBound...].prefix { $0 != " " && $0 != "]" })
                    if !card.isEmpty { blockSourceCard = card }
                }
            }
            if s.hasPrefix("BLOCK_START BlockType=PLAY ") && blockDepth == 0 {
                let head = s.components(separatedBy:" Target=").first ?? s
                playID = entity(head)
                playSource = playID.flatMap { entities[$0] }
                playCost = playSource?.cost
                let target = blockTarget(s)
                if let target, let who = entities[target], ["MINION","HERO"].contains(who.type), who.zone == "PLAY" {
                    playTarget = who.owner
                }
                beginSecretTest(source:playID,target:target,attack:false)
            }
            if blockDepth == 0, phase == .battle, s.hasPrefix("BLOCK_START BlockType=POWER "),
               let id = entity(s.components(separatedBy:" Target=").first ?? s),
               let power = entities[id], power.type == "HERO_POWER", power.owner == me {
                beginSecretTest(source:id,target:blockTarget(s),attack:false)
                if !secretEvidence.atStart.isEmpty { secretEvidence.pending.insert("hero_power_used_no_trigger") }
            }
            if blockDepth == 0, phase == .battle, s.hasPrefix("BLOCK_START BlockType=ATTACK ") {
                let id = entity(s.components(separatedBy:" Target=").first ?? s)
                if let id, let hero = entities[id], hero.type == "HERO" { tracked.attacks[hero.owner,default:0] += 1 }
                beginSecretTest(source:id,target:blockTarget(s),attack:true)
            }
            blockDepth += 1
            if s.hasPrefix("BLOCK_START BlockType=TRIGGER "),
               let source = entity(s.components(separatedBy:" Target=").first ?? s),
               let e = entities[source], !e.card.isEmpty, !e.concealed, [1,2].contains(e.owner) {
                let copy = e.card == "TIME_875t" && e.zone == "DECK"
                if copy || (phase == .battle && s.contains(" TriggerKeyword=DEATHRATTLE")) {
                    returnsByDepth[blockDepth] = ReturnTrigger(source:source,card:e.card,
                        destination:copy ? 3-e.owner : e.owner,copyToOpponent:copy)
                }
            }
            return
        }
        if s.hasPrefix("SHUFFLE_DECK "), let owner = number(s,"PlayerID="),
           returnsByDepth[blockDepth]?.destination == owner {
            returnsByDepth[blockDepth]?.shuffled = true
            return
        }
        if s == "BLOCK_END" {
            if !returnsByDepth.isEmpty { finishReturn() }
            blockDepth = max(0,blockDepth-1)
            if blockDepth == 0 { completePlay(); finishSecretTest(); blockSourceCard = nil }
            return
        }
        if s.hasPrefix("Player EntityID="), let id = number(s,"EntityID="), let player = number(s,"PlayerID=") {
            players[id] = player
            if let lo = number(s,"lo=") { accountIDs[player] = String(lo) }
            focus = id
            return
        }
        if s.hasPrefix("FULL_ENTITY") || s.hasPrefix("SHOW_ENTITY") || s.hasPrefix("CHANGE_ENTITY") {
            guard let id = number(s, "Creating ID=") ?? entity(s) else { return }
            focus = id
            var e = entities[id] ?? LiveEntity()
            if s.hasPrefix("FULL_ENTITY - Creating ID="), entities[id] == nil {
                e.createdDuringBattle = phase == .battle
                if !returnsByDepth.isEmpty { returnsByDepth[blockDepth]?.created.append(id) }
            }
            if e.owner == 0 { e.owner = number(s," player=") ?? 0 }
            if s.hasPrefix("CHANGE_ENTITY") || s.hasPrefix("SHOW_ENTITY") { e.inferredCoin = false }
            if let c = s.range(of: "CardID=", options: .backwards) {
                let value = String(s[c.upperBound...].prefix { !$0.isWhitespace })
                if !value.isEmpty {
                    if s.hasPrefix("CHANGE_ENTITY"), !e.concealed, !e.card.isEmpty, e.card != value,
                       e.zone == "PLAY" || e.zone == "GRAVEYARD" || (e.owner == me && e.zone == "HAND") {
                        e.transformedFrom = e.card
                    } else if e.concealed { e.transformedFrom = nil }
                    e.publicHandIdentity = s.hasPrefix("SHOW_ENTITY")
                    e.inferredDeckCard = nil
                    e.card = value
                    e.concealed = false
                    if e.pendingSummon, e.type == "MINION", e.owner > 0, e.zone == "PLAY" {
                        tracked.summoned[e.owner,default:[]].append(value)
                        e.pendingSummon = false
                    }
                    if pendingPlagues.contains(id), e.owner > 0, e.zone == "DECK" {
                        tracked.revealShuffle(e); pendingPlagues.remove(id)
                    }
                    if e.original.isEmpty { e.original = value }
                    if phase == .battle, e.zone == "DECK", pendingArgusPortalDeck.contains(id),
                       LiveMatch.argusPortalIDs.contains(value) {
                        pendingArgusPortalDeck.remove(id)
                        argusPortalShuffles[e.owner, default: 0] += 1
                    }
                }
            }
            entities[id] = e
            return
        }
        guard let t = s.range(of:"tag="), let v = s.range(of:" value="), t.upperBound <= v.lowerBound else { return }
        let tag = String(s[t.upperBound..<v.lowerBound])
        let value = String(s[v.upperBound...].prefix { !$0.isWhitespace })
        if s.contains("Entity=GameEntity ") || s.contains("Entity=1 tag=") {
            if tag == "STATE" && value == "COMPLETE" || tag == "STEP" && value.hasPrefix("FINAL_") {
                if let startDate { duration = max(0,Int(logDate(line).timeIntervalSince(startDate))) }
                phase = .ended
            } else if tag == "STEP" && value == "BEGIN_MULLIGAN" {
                started = logDate(line)
                let openingDeal = phase == .waiting
                phase = .mulligan
                if me == nil && masked.isEmpty && localCandidates.count == 1 { me = localCandidates.first }
                reconcileOpponentName()
                markEntitiesInMyDeck()
                if openingDeal {
                    markOpeningCoin()
                    if let me, constructed || isArena {
                        let ids = entities.compactMap { id,e in
                            e.owner == 3-me && e.isCard && e.zone == "HAND" && e.openingDraw && !e.visibleCoin ? id : nil
                        }
                        if !ids.isEmpty { opponentDeal = OpponentDeal(initial:Set(ids)) }
                    }
                }
                if let me {
                    for (id,e) in entities where e.owner == me && e.zone == "HAND" && !e.card.isEmpty &&
                        !e.generated && !e.concealed && e.card != "GAME_005" {
                        opening[id] = e.card
                    }
                }
            } else if tag == "STEP" && value.hasPrefix("MAIN_") && phase != .battle {
                if let me {
                    for (id,card) in opening where entities[id]?.owner == me {
                        guard let zone = entities[id]?.zone, ["DECK","HAND"].contains(zone) else { continue }
                        decisions[card] = (decisions[card] ?? false) || zone == "HAND"
                    }
                }
                // MAIN is also the boundary when a client omits individual DONE tags.
                finishOpponentDeal()
                opponentHandEntries = opponentHand
                phase = .battle
                started = logDate(line)
            } else if tag == "STEP", phase == .battle {
                secretStep(value)
            } else if tag == "TURN", let n = Int(value), turn != n {
                secretTurnChanged()
                if phase == .battle, let p = activePlayer {
                    elapsed[p,default:0] += max(0,Int(logDate(line).timeIntervalSince(started)))
                }
                turn = n
                started = logDate(line)
            }
            return
        }
        if tag == "MULLIGAN_STATE", value == "DONE", let me, let deal = opponentDeal {
            let alias = s[..<t.lowerBound].range(of:"Entity=").map { String(s[$0.upperBound..<t.lowerBound]).trimmingCharacters(in:.whitespaces) }
            let seat = players[focus ?? entity(s) ?? -1] ?? alias.flatMap { aliases[$0] }
            // In some logs the masked opponent name changes at DEALING.
            // Their own deck transitions provide evidence even if the alias changed.
            if seat == 3-me || (seat == nil && !deal.returned.isEmpty) { finishOpponentDeal() }
        }
        if tag == "FIRST_PLAYER" && value == "1", let id = focus ?? entity(s) { firstPlayer = players[id] }
        if tag == "PLAYSTATE", ["WON","LOST","TIED"].contains(value), let me,
           let start = s.range(of:"Entity="), start.upperBound <= t.lowerBound {
            let alias = String(s[start.upperBound..<t.lowerBound]).trimmingCharacters(in:.whitespaces)
            if aliases[alias] == me || players[entity(s) ?? -1] == me {
                tied = value == "TIED"
                outcome = tied ? nil : value == "WON"
            }
        }
        if (["RESOURCES_USED","CORPSES","FATIGUE","NUM_TIMES_EXCAVATED","RESOURCES","NUM_CARDS_DRAWN_THIS_TURN","NUM_CARDS_PLAYED_THIS_TURN","NUM_FRIENDLY_MINIONS_THAT_DIED_THIS_TURN","NUM_TIMES_HERO_POWER_USED_THIS_GAME"].contains(tag)
            || MatchCounterHistory.playerTags.contains(tag) || tag.hasPrefix("CTHUN_ABILITY")), let count = Int(value) {
            let alias = s.range(of:"Entity=").map { String(s[$0.upperBound..<t.lowerBound]).trimmingCharacters(in:.whitespaces) }
            if let who = players[focus ?? entity(s) ?? -1] ?? alias.flatMap({aliases[$0]}) {
                if who == me && tag == "NUM_CARDS_DRAWN_THIS_TURN" && count == 2 &&
                    !secretEvidence.atStart.isEmpty && counters[who]?[tag] == 1 {
                    secretEvidence.pending.insert("second_draw")
                }
                let previous = counters[who]?[tag] ?? 0
                counters[who,default:[:]][tag] = count
                if who == me && tag == "RESOURCES_USED" && count > previous &&
                    !secretEvidence.atStart.isEmpty && noManaLeft(who) {
                    secretEvidence.pending.insert("mana_spent")
                }
            }
        }
        guard s.hasPrefix("tag=") || s.hasPrefix("TAG_CHANGE ") || s.hasPrefix("HIDE_ENTITY "),
              let id = focus ?? entity(s) else { return }
        var e = entities[id] ?? LiveEntity()
        let oldZone = e.zone, oldOwner = e.owner
        if s.hasPrefix("HIDE_ENTITY") { e.concealed = true; e.publicHandIdentity = false; e.inferredCoin = false }
        switch tag {
        case "ZONE":
            if value != e.zone {
                if oldZone == "DECK" { e.inferredDeckCard = nil; e.knownReturn = false }
                if value == "DECK", returnsByDepth[blockDepth]?.source == id {
                    returnsByDepth[blockDepth]?.sourceEnteredDeck = true
                }
                if oldZone == "DECK", !e.generated, e.owner > 0, e.originalDeckOwner == nil {
                    e.originalDeckOwner = e.owner
                }
                if e.zone == "PLAY" {
                    let playedTurn = secretEvidence.playedMinionTurn.removeValue(forKey:id)
                    if value == "GRAVEYARD", let me, e.owner == 3-me, e.type == "MINION",
                       !e.dormant, !secretEvidence.atStart.isEmpty {
                        secretEvidence.pending.insert("friendly_minion_died_no_trigger")
                        if playedTurn == turn - 1 && secretEvidence.room { secretEvidence.pending.insert("death_next_turn") }
                    }
                    e.dormant = false
                }
                if value == "PLAY" {
                    nextPlayOrder += 1
                    e.order = nextPlayOrder
                }
                if value == "PLAY" && e.entered == 0 && (e.type == "MINION" || e.type == "LOCATION") {
                    // Summoned directly to the board (e.g. 第三道阿古斯传送门 gives the opponent
                    // 奔逃的愤怒卫士): no HAND visit, so record the turn it was summoned.
                    // Locations (地标) also get a round badge showing the turn they were played.
                    e.entered = max(1,turn)
                }
                e.opponentDecision = nil
                if opponentDeal != nil, let me, e.owner == 3-me, e.isCard {
                    if oldZone == "HAND", value == "DECK", opponentDeal?.initial.contains(id) == true {
                        opponentDeal?.returned.insert(id)
                    } else if oldZone == "DECK", value == "HAND" {
                        opponentDeal?.incoming.insert(id)
                    }
                }
                if value != "HAND" { e.publicHandIdentity = false; e.inferredCoin = false }
                e.openingDraw = phase == .waiting && value == "HAND" && oldZone == "DECK"
                e.openingCreation = phase == .waiting && value == "HAND" && oldZone.isEmpty && focus == id
                if value == "HAND" {
                    if !e.concealed && ["PLAY","GRAVEYARD"].contains(oldZone) { e.publicHandIdentity = true }
                    e.entered = max(1,turn)
                    // Anything already entering hand before the battle phase is starting-hand
                    // material (including mulligan replacements); later returns reset this.
                    e.enteredDuringMulligan = phase != .battle
                }
                if value == "DECK" { e.knownReturn = e.owner == me && !e.card.isEmpty && ["HAND","PLAY","GRAVEYARD"].contains(e.zone) }
                if value == "DECK", phase == .battle {
                    // 下一道传送门的洗入先以空 CardID 创建 (FULL_ENTITY → tag ZONE=DECK →
                    // tag CONTROLLER → SHOW_ENTITY TIME_020t3)。未知时挂起，SHOW 时再计数；
                    // phase 非 battle 的开局第一道在牌库中，不会被计入。
                    if LiveMatch.argusPortalIDs.contains(e.card) {
                        argusPortalShuffles[e.owner, default: 0] += 1
                    } else if e.card.isEmpty {
                        pendingArgusPortalDeck.insert(id)
                    }
                }
                if value == "SECRET" || e.zone == "SECRET" {
                    secretEvidence.reset(id)
                    if value == "SECRET" {
                        if let cls = classes[e.owner], !cls.isEmpty { secretEvidence.originClass[id] = cls }
                        if let source = blockSourceCard, ["JAIL_321","WW_432","DAL_141","DAL_141ts","AV_113","MAW_018"].contains(source),
                           let origin = playID, origin != id, let card = entities[origin],
                           !card.concealed, card.card == source, ["PLAY","GRAVEYARD"].contains(card.zone) {
                            secretEvidence.publicSources[id] = source
                        }
                    }
                }
                e.position = 0
                if value == "HAND" && phase == .waiting && !e.card.isEmpty && [1,2].contains(e.owner) {
                    localCandidates.insert(e.owner)
                }
            }
            if e.zone == "DECK", value == "HAND", e.owner == me, !e.card.isEmpty, !e.concealed, phase == .battle {
                events.append(.init(turn:turn,player:e.owner,action:"Draw",card:e.card))
            }
            e.zone = value
        case "CONTROLLER":
            e.owner = Int(value) ?? 0
            if oldOwner > 0 && oldOwner != e.owner && e.zone == "SECRET" {
                secretEvidence.reset(id)
                secretEvidence.transferred.insert(id)
            }
        case "ZONE_POSITION": e.position = Int(value) ?? 0
        case "QUEST_PROGRESS_TOTAL": e.goal = Int(value) ?? 0
        case "QUEST","SIDEQUEST","QUESTLINE","OBJECTIVE":
            if value == "1" { e.isObjective = true }
        case "DIVINE_SHIELD": e.divineShield = value == "1"
        case "QUEST_PROGRESS": e.progress = Int(value) ?? 0
        case "REVEALED":
            if e.zone == "HAND" { e.publicHandIdentity = value == "1" }
            // Publicly shown shuffled copies (e.g. 星辰的学生) are hidden again before SHUFFLE_DECK. Only keep the
            // deck identity, never the position or a hidden hand identity.
            if value == "1", e.zone == "DECK", e.owner == me || (e.createdDuringBattle && e.publicHandIdentity) {
                e.knownReturn = true
            }
        case "CLASS": e.heroClass = value
        case "CARDTYPE":
            e.type = value
            if e.type == "LOCATION", e.zone == "PLAY", e.entered == 0 { e.entered = max(1,turn) }
        case "CREATOR":
            e.creator = Int(value) ?? number(String(s[v.upperBound...])," id=") ?? 0
            e.generated = value != "0"
        case "TAUNT": e.taunt = value == "1"
        case "DORMANT": e.dormant = value == "1"
        case "EXHAUSTED": e.exhausted = value == "1"
        case "FROZEN": e.frozen = value == "1"
        case "CANT_ATTACK": e.cannotAttack = value == "1"
        case "ATK": e.attack = Int(value) ?? 0
        case "HEALTH": e.maxHealth = Int(value)
        case "COST": e.cost = Int(value)
        case "IS_NIGHTMARE_BONUS": e.isGift = value == "1"
        case "SILENCED": e.silenced = value == "1"
        case "DAMAGE","ARMOR":
            let next = Int(value) ?? 0
            if phase == .battle, e.type == "HERO", e.zone == "PLAY", e.owner == activePlayer,
               !s.hasPrefix("tag=") {
                tracked.selfDamage[e.owner,default:0] += max(0,tag == "DAMAGE" ? next-e.damage : e.armor-next)
            }
            if tag == "DAMAGE", next > e.damage, let me, e.owner == 3-me, e.zone == "PLAY",
               !secretEvidence.atStart.isEmpty && !s.hasPrefix("tag=") {
                if e.type == "HERO" { secretEvidence.pending.insert("hero_damaged_no_trigger") }
                if next - e.damage >= 3 && secretEvidence.attackedByMinion { secretEvidence.pending.insert("large_hit") }
            }
            if tag == "DAMAGE" { e.damage = next } else { e.armor = next }
        case "STARSHIP_LAUNCH_TRIGGER":
            if phase == .battle, value == "1", e.owner > 0, !s.hasPrefix("tag=") {
                tracked.launches[e.owner,default:[]].insert(id)
            }
        case "TAG_LAST_KNOWN_COST_IN_HAND": e.lastHandCost = Int(value)
        case "TAG_SCRIPT_DATA_NUM_1": e.script1 = Int(value)
        case "TAG_SCRIPT_DATA_NUM_2": e.script2 = Int(value)
        case "SPAWN_TIME_COUNT": e.stacks = Int(value)
        case "ATTACHED": e.attached = Int(value) ?? number(String(s[v.upperBound...])," id=") ?? 0
        default: return
        }
        if phase == .battle {
            if tag == "ZONE", oldZone != value {
                if oldZone == "PLAY", value == "GRAVEYARD", e.type == "MINION", !e.concealed {
                    tracked.dead[e.owner,default:[]].append(e.card)
                }
                e.pendingSummon = value == "PLAY"
                tracked.shuffled.remove(id)
                if oldZone == "DECK", value == "GRAVEYARD" { tracked.destroyedInDeck += 1 }
                if oldZone == "DECK", value == "HAND", e.owner > 0 { tracked.draws[e.owner,default:0] += 1 }
                if value == "DECK", blockDepth > 0 { pendingPlagues.insert(id) }
                if value != "DECK" { pendingPlagues.remove(id) }
            }
            if pendingPlagues.contains(id), e.zone == "DECK", e.owner > 0, e.isCard, e.type != "" {
                if tracked.shuffled.insert(id).inserted { tracked.shuffles[e.owner,default:0] += 1 }
                if !e.card.isEmpty { tracked.revealShuffle(e); pendingPlagues.remove(id) }
            }
            if e.pendingSummon, e.type == "MINION", e.owner > 0, !e.card.isEmpty, !e.concealed {
                tracked.summoned[e.owner,default:[]].append(e.card)
                e.pendingSummon = false
            }
        }
        if phase == .battle, e.card == "TSC_955t", e.zone == "HAND", !e.concealed, e.owner > 0, let n = e.script1 {
            tracked.curses[e.owner] = max(tracked.curses[e.owner] ?? 0,n)
        }
        if oldOwner != 0 && oldOwner != e.owner {
            e.inferredDeckCard = nil
            e.knownReturn = false
            e.inferredCoin = false
            e.enteredDuringMulligan = false
            e.opponentDecision = nil
            opponentDeal?.incoming.remove(id)
        }
        if e.zone == "HAND", oldZone != "HAND" || e.owner != oldOwner {
            if oldOwner != 0 && e.owner != oldOwner { e.entered = max(1,turn) }
            if phase == .battle, let me, e.owner == 3-me {
                opponentHandEntries.append(.init(entityID:id, turn:e.entered, isCoin: e.card == "GAME_005" ? true : nil))
            }
        }
        if e.type == "HERO" && e.zone == "PLAY" && !e.heroClass.isEmpty && e.owner > 0 {
            classes[e.owner] = e.heroClass
        }
        if let me, e.owner == me { e.wasMine = true }
        entities[id] = e
    }

    private mutating func finishOpponentDeal() {
        guard let deal = opponentDeal, let me else { return }
        opponentDeal = nil
        let fresh = deal.incoming.filter { id in
            guard let e = entities[id] else { return false }
            return e.owner == 3-me && e.zone == "HAND" && !e.generated && !e.visibleCoin
        }
        for id in deal.initial.subtracting(deal.returned) {
            guard let e = entities[id], e.owner == 3-me, e.zone == "HAND", e.openingDraw, !e.visibleCoin else { continue }
            entities[id]?.opponentDecision = .kept
        }
        // A free draw or a generated card is not evidence of a redraw. Reject
        // ambiguous batches instead of assigning replacements by hand slot.
        guard fresh.count == deal.returned.count else { return }
        for id in fresh { entities[id]?.opponentDecision = .replaced }
    }

    private mutating func markOpeningCoin() {
        guard constructed || isArena, let me, firstPlayer == me else { return }
        let hand = entities.filter { $0.value.owner == 3-me && $0.value.zone == "HAND" && $0.value.isCard }
        guard hand.count == 5, Set(hand.values.filter(\.openingDraw).map(\.position)) == Set(1...4),
              let (id,coin) = hand.first(where:{ $0.value.position == 5 }),
              coin.openingCreation, !coin.concealed, coin.creator == 0,
              coin.card.isEmpty || coin.card == "GAME_005" else { return }
        entities[id]?.inferredCoin = true
    }

    private mutating func markEntitiesInMyDeck() {
        guard let me else { return }
        // At the moment me becomes known, cards dealt to me may already be in HAND, not DECK.
        for (id, x) in entities where x.owner == me { entities[id]?.wasMine = true }
    }

    func publicCreator(_ card:LiveEntity) -> String? {
        guard card.generated, !card.concealed, let source = entities[card.creator], !source.concealed,
              !source.card.isEmpty, ["PLAY","GRAVEYARD","REMOVEDFROMGAME"].contains(source.zone) else { return nil }
        return source.card
    }

    func activeEffects(_ player:Int, enchantment:Bool) -> [String] {
        guard phase == .battle else { return [] }
        return entities.sorted { $0.key < $1.key }.compactMap { _, e in
            guard e.type == "ENCHANTMENT", e.zone == "PLAY", !e.concealed,
                  !e.card.isEmpty, e.attached > 0 else { return nil }
            let target = entities[e.attached]
            let hero = target?.owner == player && target?.type == "HERO" && target?.zone == "PLAY"
            guard players[e.attached] == player || hero else { return nil }
            if !enchantment, let source = publicCreator(e) { return source }
            return e.card
        }
    }

    func boardOrders(includeWeapon:Bool) -> [Int:Int] {
        let cards = entities.values.filter {
            $0.zone == "PLAY" && $0.order > 0 && !$0.concealed &&
            ($0.type == "MINION" || $0.type == "LOCATION" || (includeWeapon && $0.type == "WEAPON"))
        }.sorted { $0.order < $1.order }
        return Dictionary(uniqueKeysWithValues: cards.enumerated().map { ($1.order,$0+1) })
    }

    func resourceCaps(_ player:Int,always:Bool) -> (health:Int?,mana:Int?) {
        let health = entities.values.first { $0.owner == player && $0.zone == "PLAY" && $0.type == "HERO" }?.maxHealth
        let mana = counters[player]?["MAXRESOURCES"]
        return (always || health != 30 ? health : nil,always || mana != 10 ? mana : nil)
    }

    func cards(_ player: Int, _ zone: String) -> [LiveEntity] {
        entities.filter { $0.value.owner == player && $0.value.zone == zone && $0.value.isCard
            // Prepare/other effects create throwaway FULL_ENTITYs with no CardID and no CARDTYPE
            // (e.g. 坑道地卜师's 87/88/89). They are not real cards once they leave HAND/DECK,
            // but used to be counted as a phantom Unknown card in Board/Other.
            && (zone == "HAND" || zone == "DECK" || !($0.value.type.isEmpty && $0.value.card.isEmpty))
        }.sorted { ($0.value.position,$0.key) < ($1.value.position,$1.key) }.map(\.value)
    }

    /// Known, non-concealed cards currently in a player's deck (e.g. a 莱恩国王 we
    /// shuffled into the opponent's deck via our own TIME_875t trigger). Used to show the
    /// known part of the opponent's deck list; unknown hidden cards are still counted as Unknown.
    static func knownDeckCounts(in deck: [LiveEntity]) -> [String: Int] {
        Dictionary(grouping: deck.filter { !$0.deckIdentity.isEmpty && (!$0.concealed || $0.knownReturn) },
                   by: \.deckIdentity).mapValues(\.count)
    }

    func visible(_ player: Int, _ zone: String) -> [String] {
        guard let me, zone != "DECK", player == me || ["PLAY","GRAVEYARD"].contains(zone) else { return [] }
        return cards(player,zone).compactMap { $0.card.isEmpty || $0.concealed ? nil : $0.card }
    }

    func remaining(_ deck: LiveDeck) -> [String:Int]? {
        guard let me, format.isEmpty || deck.format == format else { return nil }
        let library = cards(me, "DECK")
        if library.allSatisfy({ !$0.deckIdentity.isEmpty && (!$0.concealed || $0.knownReturn) }) {
            return Dictionary(grouping: library, by: \.deckIdentity).mapValues(\.count)
        }
        // Never invent a card from a conflicting deck selection.
        var counts = deck.cards
        for e in entities.values where e.countsAgainstDeck(of:me) {
            if let n = counts[e.original], n > 0 { counts[e.original] = n-1 }
        }
        // New entities are additions even if CREATOR is missing or an
        // unseen starting copy has exactly the same name. A returning
        // original is already in counts, so it must not be added twice.
        let known = library.filter { !$0.deckIdentity.isEmpty && (!$0.concealed || $0.knownReturn || $0.generated) }
        for e in known where e.createdDuringBattle || (e.generated && e.originalDeckOwner == nil) ||
            (e.originalDeckOwner != nil && e.originalDeckOwner != me) {
            counts[e.deckIdentity,default:0] += 1
        }
        let confirmed = Dictionary(grouping:known,by: \.deckIdentity).mapValues(\.count)
        for (card,n) in confirmed { counts[card] = max(counts[card] ?? 0,n) }
        // If the selected list conflicts with the actual zone, never display
        // more cards than exist or arbitrarily discard a particular name.
        let unknownAdditions = library.filter { $0.createdDuringBattle && $0.deckIdentity.isEmpty }.count
        if counts.values.reduce(0,+) > library.count - unknownAdditions { return confirmed }
        return counts.filter { $0.value > 0 }
    }
}
