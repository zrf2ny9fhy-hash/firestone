import Foundation

// Never inspect the identity, cost or school of an opponent's face-down card.
// Test only actions seen since that particular secret entered play.
struct SecretEvidence {
    var tests = [Int:Set<String>]()
    var originClass = [Int:String]()
    var transferred = Set<Int>()
    var publicSources = [Int:String]()
    var atStart = Set<Int>()
    var pending = Set<String>()
    var turnEnd = Set<Int>()
    var turnStart = Set<Int>()
    var handSpace = false
    var playedMinionTurn = [Int:Int]()
    var attackedByMinion = false
    var defendingMinions = 0
    var room = false
    var targetMinion = false
    var thirdCard = false

    mutating func reset(_ id:Int) {
        tests.removeValue(forKey:id)
        originClass.removeValue(forKey:id)
        publicSources.removeValue(forKey:id)
        transferred.remove(id)
        if atStart.contains(id) { atStart.removeAll(); pending.removeAll() }
        turnEnd.remove(id)
        turnStart.remove(id)
    }

    mutating func record(_ tests:Set<String>, for ids:Set<Int>) {
        for id in ids { self.tests[id,default:[]].formUnion(tests) }
    }

    mutating func finish(_ ids:Set<Int>) {
        if !atStart.isEmpty && atStart == ids { record(pending,for:ids) }
        atStart.removeAll()
        pending.removeAll()
    }
}

extension LiveMatch {
    func activeMinions(_ player:Int) -> Int {
        entities.values.filter { $0.owner == player && $0.zone == "PLAY" && $0.type == "MINION" && !$0.dormant }.count
    }

    func boardSpace(_ player:Int) -> Bool {
        entities.values.filter { $0.owner == player && $0.zone == "PLAY" && ["MINION","LOCATION"].contains($0.type) }.count < 7
    }

    func noManaLeft(_ player:Int) -> Bool {
        guard let values = counters[player], let maxMana = values["RESOURCES"],
              let spent = values["RESOURCES_USED"], spent > 0 else { return false }
        return maxMana + (values["TEMP_RESOURCES"] ?? 0) - spent - (values["OVERLOAD_LOCKED"] ?? 0) == 0
    }

    mutating func beginSecretTest(source:Int?, target:Int?, attack:Bool) {
        guard let me, activePlayer == nil || activePlayer == me else { return }
        let ids = secretIDs()
        guard !ids.isEmpty else { return }
        secretEvidence.atStart = ids
        secretEvidence.pending.removeAll()
        secretEvidence.handSpace = cards(3-me,"HAND").count < 9
        secretEvidence.attackedByMinion = false
        secretEvidence.room = boardSpace(3-me)
        secretEvidence.defendingMinions = activeMinions(3-me)
        let victim = target.flatMap { entities[$0] }
        secretEvidence.targetMinion = victim?.type == "MINION" && victim?.zone == "PLAY"
        secretEvidence.thirdCard = counters[me]?["NUM_CARDS_PLAYED_THIS_TURN"] == 2
        guard attack, let source, let attacker = entities[source], attacker.owner == me,
              let victim, victim.owner == 3-me, victim.zone == "PLAY" else { return }
        if attacker.type == "MINION" {
            secretEvidence.attackedByMinion = true
            secretEvidence.pending.insert("any_attack_no_trigger")
            if victim.type == "HERO" {
                secretEvidence.pending.insert("minion_face_no_trigger")
                if attacker.position > 0 && entities.values.contains(where:{
                    $0.owner == me && $0.type == "MINION" && $0.zone == "PLAY" && !$0.dormant &&
                    $0.position > 0 && abs($0.position-attacker.position) == 1
                }) { secretEvidence.pending.insert("adjacent_attack") }
            }
        }
        if victim.type == "HERO" {
            secretEvidence.pending.insert("hero_attacked_no_trigger")
            if activeMinions(3-me) > 0 { secretEvidence.pending.insert("attack_with_alternate") }
        }
        if victim.type == "MINION" {
            secretEvidence.pending.insert("minion_attacked_no_trigger")
            if !victim.divineShield { secretEvidence.pending.insert("unshielded_attack") }
        }
    }

    mutating func testPlayedCard(_ type:String, source:LiveEntity, played:LiveEntity) {
        guard let me, !secretEvidence.atStart.isEmpty else { return }
        if type == "SPELL" {
            secretEvidence.pending.insert("spell_cast_no_trigger")
            if secretEvidence.targetMinion && secretEvidence.room { secretEvidence.pending.insert("targeted_spell") }
            if activeMinions(me) > 0 { secretEvidence.pending.insert("spell_with_minion") }
            if secretEvidence.handSpace { secretEvidence.pending.insert("spell_hand_space") }
            if secretEvidence.defendingMinions > 0 { secretEvidence.pending.insert("spell_enemy_board") }
        }
        if type == "MINION" {
            secretEvidence.pending.insert("minion_played_no_trigger")
            if secretEvidence.handSpace { secretEvidence.pending.insert("minion_hand_space") }
            if played.zone == "PLAY" && !played.dormant {
                if activeMinions(me) >= 4 { secretEvidence.pending.insert("four_minions") }
                if (played.maxHealth ?? 0) - played.damage > 1 { secretEvidence.pending.insert("healthy_minion") }
            }
        }
        if secretEvidence.handSpace && source.zone == "HAND" && source.entered == turn && !source.enteredDuringMulligan {
            secretEvidence.pending.insert("new_card_played")
        }
        if type == "HERO_POWER" { secretEvidence.pending.insert("hero_power_used_no_trigger") }
        if type == "WEAPON" { secretEvidence.pending.insert("weapon_played_no_trigger") }
        if secretEvidence.thirdCard && type != "HERO_POWER" { secretEvidence.pending.insert("three_cards_no_trigger") }
    }

    // Evaluate turn-boundary effects only after the window for triggers has closed.
    mutating func secretStep(_ step:String) {
        guard let me, let activePlayer else { return }
        if step == "MAIN_END", activePlayer == me {
            secretEvidence.turnEnd = secretIDs()
        } else if step == "MAIN_ACTION", activePlayer != me, !secretEvidence.turnStart.isEmpty {
            let ids = secretEvidence.turnStart.intersection(secretIDs())
            secretEvidence.turnStart.removeAll()
            if activeMinions(activePlayer) > 0 {
                secretEvidence.record(["turn_start_no_trigger"],for:ids)
                if boardSpace(activePlayer) {
                    secretEvidence.record(["start_with_room"],for:ids)
                    if activeMinions(activePlayer) >= 2 { secretEvidence.record(["start_with_two"],for:ids) }
                }
            }
        }
    }

    mutating func secretTurnChanged() {
        defer { secretEvidence.turnEnd.removeAll() }
        guard let me, activePlayer == me else { return }
        let ids = secretIDs()
        secretEvidence.turnStart = ids
        guard !ids.isEmpty, secretEvidence.turnEnd == ids else { return }
        if activeMinions(me) > 0 { secretEvidence.record(["turn_end_no_trigger"],for:ids) }
        if noManaLeft(me) && boardSpace(3-me) { secretEvidence.record(["end_empty_mana"],for:ids) }
        if (counters[me]?["NUM_CARDS_PLAYED_THIS_TURN"] ?? 0) > 0 && cards(3-me,"HAND").count < 10 {
            secretEvidence.record(["played_before_end"],for:ids)
        }
    }

    mutating func finishSecretTest() {
        guard !secretEvidence.atStart.isEmpty, let me else { return }
        if secretEvidence.room && boardSpace(3-me) {
            for key in secretEvidence.pending where SecretRules.requiresSpace.contains(key) {
                secretEvidence.pending.insert(key + "_room")
            }
        }
        if secretEvidence.pending.contains("friendly_minion_died_no_trigger") {
            if boardSpace(3-me) { secretEvidence.pending.insert("death_with_space") }
            if activeMinions(3-me) > 0 { secretEvidence.pending.insert("death_with_survivor") }
            if secretEvidence.handSpace && cards(3-me,"HAND").count < 9 { secretEvidence.pending.insert("death_hand_space") }
        }
        secretEvidence.finish(secretIDs())
    }
}

struct SecretContext {
    struct Slot {
        var classes:Set<String>
        var tests:Set<String>
        var enhanced:Bool = false
        func accepts(_ entry:FirestoneSecretEntry) -> Bool {
            classes.contains(entry.playerClass) && enhanced == entry.isTavish
        }
    }
    let mode:SecretMode
    let hero:String
    var slots:[Slot]
    var schools = [String:Int]()
    var offClasses = Set<String>()
    static let schoolNames = ["FIRE":"火焰","FROST":"冰霜","NATURE":"自然","SHADOW":"暗影","HOLY":"神圣","ARCANE":"奥术","FEL":"邪能"]

    init(mode:SecretMode, hero:String, observations:[String]) {
        self.mode = mode
        self.hero = hero.lowercased()
        slots = [Slot(classes:[self.hero],tests:Set(observations))]
    }

    @MainActor init?(match:LiveMatch, catalog:[String:RefCard]) {
        guard let mode = match.secretMode, let me = match.me else { return nil }
        let ids = match.secretIDs()
        guard !ids.isEmpty else { return nil }
        self.mode = mode
        let opponent = 3-me
        hero = (match.hero(opponent) ?? match.classes[opponent] ?? "").lowercased()
        let publicPlays = match.played[opponent] ?? []
        for id in publicPlays {
            guard let card = catalog[id], card.type.uppercased() == "SPELL" else { continue }
            if let school = card.spellSchool?.uppercased(), Self.schoolNames[school] != nil {
                schools[school,default:0] += 1
            }
            for cls in card.classes ?? [] where cls.lowercased() != hero && cls.uppercased() != "NEUTRAL" {
                offClasses.insert(cls.lowercased())
            }
        }
        let evidence = match.secretEvidence
        let all = Set(SecretHelperEngine.config.first { $0.mode == mode.rawValue }?.secrets.map(\.playerClass) ?? [])
        slots = []
        for id in ids.sorted() {
            guard let e = match.entities[id] else { continue }
            let original = evidence.originClass[id]?.lowercased() ?? hero
            let creator = match.entities[e.creator].flatMap { source -> String? in
                guard !source.concealed, !source.card.isEmpty, ["PLAY","GRAVEYARD","REMOVEDFROMGAME"].contains(source.zone) else { return nil }
                return source.card
            } ?? evidence.publicSources[id]
            var slot = Slot(classes:[original],tests:evidence.tests[id] ?? [])
            // A public effect that specifies the class is stronger evidence than the hero.
            switch creator {
            case "JAIL_321","WW_432": slot.classes = ["mage"]
            case "DAL_141","DAL_141ts": slot.classes = ["paladin"]
            case "AV_113": slot.classes = ["hunter"]; slot.enhanced = true
            case "REV_945","MAW_018": slot.classes = all.subtracting([original])
            case "BT_188","WON_040","TOY_520": slot.classes = all
            case "GIL_116","BOT_402","DMF_105","DMF_122","DMF_088","TTN_302","TOY_037","ETC_028","UNG_011":
                slot.classes = all.contains(original) ? [original] : all
            default:
                if e.wasMine || evidence.transferred.contains(id) || e.generated || !all.contains(original) {
                    slot.classes = all
                } else if mode == .arena {
                    slot.classes.formUnion(offClasses)
                }
            }
            slots.append(slot)
        }
    }
}

// An observation is conclusive only for secrets with the corresponding trigger.
// Conditional effects with unknown hand contents or targets stay possible.
enum SecretRules {
    static let requiresSpace:Set<String> = ["spell_cast_no_trigger","minion_played_no_trigger","hero_attacked_no_trigger","minion_attacked_no_trigger","three_cards_no_trigger","minion_face_no_trigger"]
    static let excluded:[String:Set<String>] = [
        "spell_cast_no_trigger":["CORE_EX1_287","AV_226","AV_113t9","BT_709","DMF_236","MIS_105"],
        "spell_cast_no_trigger_room":["BT_003","KAR_004","REV_827"],
        "spell_with_minion":["CORE_ULD_152"],
        "targeted_spell":["tt_010"],
        "minion_played_no_trigger":["MAW_006","CORE_LOOT_101","CFM_620","EX1_609","WON_018","MIS_105"],
        "minion_played_no_trigger_room":["EX1_294","BT_707","NX2_013","NX2_013t2","REV_828"],
        "weapon_played_no_trigger":["MIS_105"],
        "hero_attacked_no_trigger":["CORE_EX1_289","CORE_EX1_610","AV_113t1"],
        "hero_attacked_no_trigger_room":["AT_060","LOOT_079","EX1_130"],
        "minion_attacked_no_trigger":["BT_042","TTN_504"],
        "minion_attacked_no_trigger_room":["CORE_BAR_812","TRL_400","EX1_554","ICC_200","BT_203","AV_113t3","AV_113t7","EX1_130"],
        "minion_face_no_trigger":["EX1_594","ULD_239"],
        "minion_face_no_trigger_room":["DMF_513","REV_516"],
        "any_attack_no_trigger":["CORE_EX1_611","AV_113t2","WC_033","JAIL_315"],
        "three_cards_no_trigger":["MAW_010","MAW_010t","GIL_903"],
        "three_cards_no_trigger_room":["CORE_GIL_577","BAR_550"],
        "hero_power_used_no_trigger":["LOE_021"],
        "turn_end_no_trigger":["END_024"],
        "start_with_room":["DEEP_000"],
        "start_with_two":["DMF_123","AV_113t8"],
        "turn_start_no_trigger":["AT_073"],
        "played_before_end":["SCH_706"],
        "hero_damaged_no_trigger":["EX1_132","LOOT_214"],
        "attack_with_alternate":["EX1_533"],
        "large_hit":["CS3_016"],
        "death_with_space":["AT_002","EX1_136","TSC_929","TSC_929t"],
        "death_with_survivor":["FP1_020"],
        "death_hand_space":["CFM_800","FP1_018","LOOT_204"],
        "death_next_turn":["TIME_620"],
        "spell_hand_space":["UNG_024"],
        "minion_hand_space":["ICC_082"],
        "four_minions":["LOE_027"],
        "healthy_minion":["EX1_379"],
        "new_card_played":["WW_422"],
        "second_draw":["YOP_017"],
        "adjacent_attack":["LOOT_210"],
        "unshielded_attack":["BOT_908"],
        "spell_enemy_board":["DAL_570"],
        "mana_spent":["REV_825"],
        "end_empty_mana":["JAM_003"]
    ]
}
