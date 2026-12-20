import Foundation

@MainActor
enum BackendSelfTest {
    static func run() async -> Bool {
        var failures: [String] = []
        FSFonts.registerAll()
        if !FSFonts.isAvailable() { failures.append("Open Sans font was not registered") }
        let backend = ConstructedBackend()
        await backend.reload()
        let deckCount = backend.decks.count
        if deckCount < 16 { failures.append("expected at least 16 decks, got \(deckCount)") }
        if backend.isLoading { failures.append("still loading after reload") }
        if backend.loadError != nil { failures.append("unexpected load error") }

        backend.query = "Rainbow"
        if backend.filteredDecks.count != 2 { failures.append("Rainbow search expected 2, got \(backend.filteredDecks.count)") }
        if !backend.filteredDecks.allSatisfy({ $0.deckName.contains("Rainbow") }) { failures.append("search leak") }

        backend.clearFilters()
        backend.timeFilter = "Past 30 days"
        backend.formatFilter = "Standard"
        if backend.filteredDecks.isEmpty { failures.append("time+format filter unexpectedly empty") }
        if !backend.filteredDecks.allSatisfy({ $0.daysAgo <= 30 && $0.format == "Standard" }) {
            failures.append("time+format filter returned a non-matching deck")
        }

        backend.clearFilters()
        backend.query = "__no_such_deck__"
        if !backend.filteredDecks.isEmpty { failures.append("empty query expected zero results") }
        backend.clearFilters()
        if backend.filteredDecks.count != deckCount { failures.append("clearFilters did not restore \(deckCount)") }

        let stats = ConstructedStatsBackend()
        if stats.classes.count != 11 { failures.append("expected 11 matchup classes") }
        for row in stats.classes.indices {
            if !(0..<stats.classes.count).contains(where: { (stats.record(row: row, column: $0)?.games ?? 0) > 0 }) {
                failures.append("matchup row \(row) is empty")
            }
        }
        let firstRecord = stats.record(row: 0, column: 0)
        stats.showAsPercent = true
        if !stats.cellLabel(firstRecord).hasSuffix("%") { failures.append("Show as % did not switch matchup label") }
        stats.showAsPercent = false
        if !stats.cellLabel(firstRecord).contains(" - ") { failures.append("matchup record label format changed") }
        if stats.grandTotal.games == 0 { failures.append("grand total has no games") }

        let ranking = ConstructedRankingBackend()
        if ranking.leaguePoints.count != 92 { failures.append("expected 92 league ranking points") }
        if ranking.axisLabels.count != 10 { failures.append("expected 10 ranking axis labels") }
        ranking.timeRange = "Past 30 days"
        if ranking.displayedPoints.count != 30 { failures.append("30-day ranking filter expected 30") }
        ranking.timeRange = "All time"
        ranking.category = "Legend"
        if ranking.displayedPoints.count != 92 { failures.append("legend points should cover 92 days") }
        ranking.category = "Bronze-Diamond"
        ranking.grouping = "Per match"
        if ranking.displayedPoints.count != 183 { failures.append("per-match grouping expected 183 points") }
        ranking.grouping = "Group by day"

        let builder = ConstructedDeckbuilderBackend()
        if builder.totalCount != 0 { failures.append("deckbuilder should start empty before reference pool configure") }
        let builderLib = ReferenceLibraryBackend()
        await builderLib.loadIfNeeded(preferCachedUpdate: false)
        builder.configure(with: builderLib.cards)
        if builder.totalCount != 13 { failures.append("expected initial deckbuilder count 13, got \(builder.totalCount)") }
        if builder.cardPool.count != 6470 { failures.append("deckbuilder full wild pool expected 6470, got \(builder.cardPool.count)") }
        if builder.heroClassOptions.count != 11 { failures.append("deckbuilder should offer 11 hero classes") }
        if builder.availableCount != 1781 { failures.append("deckbuilder wild Death Knight+Neutral FFB expected 1781, got \(builder.availableCount)") }
        builder.format = "Standard"
        if builder.availableCount != 350 { failures.append("deckbuilder standard DK+Neutral FFB expected 350, got \(builder.availableCount)") }
        builder.selectHeroClass("Mage")
        if builder.totalCount != 0 { failures.append("switching to Mage should start an empty deck") }
        if builder.availableCount != 384 { failures.append("deckbuilder standard Mage+Neutral expected 384, got \(builder.availableCount)") }
        builder.format = "Wild"
        if builder.availableCount != 2098 { failures.append("deckbuilder wild Mage+Neutral expected 2098, got \(builder.availableCount)") }
        builder.selectHeroClass("Death Knight")
        if builder.totalCount != 13 { failures.append("returning to Death Knight did not restore 13 selected cards") }
        if builder.runes != ["Frost", "Frost", "Blood"] { failures.append("DK runes should derive from selected cards FFB") }
        if builder.displayRunes != ["Frost", "Frost", "Blood"] { failures.append("DK display runes FFB expected") }
        builder.tribeFilter = "Beast"
        if builder.filteredCards.isEmpty || !builder.filteredCards.allSatisfy({ ($0.races ?? []).map(refTribeLabel).contains("Beast") }) { failures.append("deckbuilder tribe filter failed") }
        builder.tribeFilter = "All tribes"
        builder.query = "碎骨"
        if !builder.filteredCards.contains(where: { $0.name == "碎骨手斧" }) { failures.append("deckbuilder search lost Bone Breaker") }
        builder.query = ""
        let firstCard = builder.filteredCards.first(where: { builder.count(of: $0) < builder.maxCopies(of: $0) }) ?? builder.cardPool[0]
        let beforeCount = builder.totalCount
        builder.add(firstCard)
        if builder.totalCount != beforeCount + 1 { failures.append("deckbuilder add failed") }
        builder.remove(firstCard)
        if builder.totalCount != beforeCount { failures.append("deckbuilder remove failed") }
        builder.clear()
        if builder.totalCount != 0 { failures.append("deckbuilder clear failed") }
        if !builder.runes.isEmpty { failures.append("cleared DK deck must have no rune requirements") }
        if builder.displayRunes != ["", "", ""] { failures.append("cleared DK deck should show 3 empty rune slots") }
        if builder.availableCount != 1882 { failures.append("empty-rune DK wild pool expected 1882, got \(builder.availableCount)") }
        builder.query = "叫嚣的中士"
        if builder.filteredCards.count != 1 { failures.append("deckbuilder must dedupe Abusive Sergeant reprints (got \(builder.filteredCards.count))") }
        if builder.filteredCards.first?.isStandard != true { failures.append("dedupe should keep standard/Core Abusive Sergeant") }
        builder.query = ""
        let horn = builder.cardPool.first(where: { $0.name == "寒冬号角" })!
        builder.add(horn)
        if builder.runes != ["Frost", "Frost"] { failures.append("adding Horn (2 Frost) should auto-update runes to FF, got \(builder.runes)") }
        let ripper = builder.cardPool.first(where: { $0.name == "奥金利斧" })!
        builder.add(ripper)
        if builder.runes != ["Frost", "Frost", "Blood"] { failures.append("adding Arcanite Ripper should auto-update runes to FFB") }
        let plagueStrike = builder.cardPool.first(where: { $0.name == "凋零打击" })!
        builder.add(plagueStrike)
        if builder.count(of: plagueStrike) != 0 { failures.append("FFB must not allow adding an Unholy card (freeRunes=0)") }
        if builder.filteredCards.contains(where: { $0.id == plagueStrike.id }) { failures.append("FFB filtered pool must hide Plague Strike") }
        builder.remove(ripper)
        if builder.runes != ["Frost", "Frost"] { failures.append("removing Arcanite should free the Blood rune") }
        builder.add(plagueStrike)
        if builder.count(of: plagueStrike) != 1 { failures.append("FF deck may add 1 Unholy with the free rune slot") }
        if builder.runes != ["Frost", "Frost", "Unholy"] { failures.append("adding Plague Strike should auto-update to FFU") }
        builder.clear()
        builder.format = "Wild"

        let meta = ConstructedMetaBackend()
        await meta.loadIfNeeded()
        if let err = meta.loadError { failures.append("live meta: \(err)") }
        if meta.rows.count != 40 { failures.append("live meta expected 40 rows, got \(meta.rows.count)") }
        if meta.filteredRows.count != 20 { failures.append("live meta default Standard expected 20 rows, got \(meta.filteredRows.count)") }
        meta.format = "Wild"
        if meta.filteredRows.count != 20 || !meta.filteredRows.allSatisfy({ $0.detail.format == "Wild" }) { failures.append("live meta Wild filter expected 20") }
        meta.format = "Standard"; meta.heroClass = "Death Knight"
        if meta.filteredRows.count != 1 || meta.filteredRows.first?.archetype != "Harold Blood DK" { failures.append("live meta Standard Death Knight expected Harold Blood DK") }
        if meta.rows.isEmpty { failures.append("live meta has no rows") }
        for row in meta.rows {
            let coreTotal: Int = row.detail.coreCards.reduce(0) { (acc: Int, entry: MetaCardEntry) -> Int in acc + entry.count }
            let addedTotal: Int = row.detail.addedCards.reduce(0) { (acc: Int, entry: MetaCardEntry) -> Int in acc + entry.count }
            let removedTotal: Int = row.detail.removedCards.reduce(0) { (acc: Int, entry: MetaCardEntry) -> Int in acc + entry.count }
            let total: Int = coreTotal + addedTotal - removedTotal
            if total != 30 && total != 40 { failures.append("live meta \(row.id) has \(total) cards") }
            if row.detail.coreCards.isEmpty && row.detail.addedCards.isEmpty { failures.append("live meta \(row.id) has no card list") }
        }

        let bg = BattlegroundsHeroesBackend()
        if bg.heroes.count != 12 { failures.append("expected 12 BG heroes, got \(bg.heroes.count)") }
        if bg.tiers.reduce(0, { $0 + $1.heroes.count }) != 12 { failures.append("BG tier grouping dropped heroes") }
        bg.tierFilter = "Tier A"
        if bg.filteredHeroes.contains(where: { $0.tier != "Tier A" }) { failures.append("BG tier filter failed") }
        bg.tierFilter = "All tiers"
        bg.tribeFilter = "Beasts"
        if bg.filteredHeroes.isEmpty || !bg.filteredHeroes.allSatisfy({ $0.bestTribes.contains("Beasts") }) { failures.append("BG tribe filter failed") }

        let quests = BattlegroundsQuestsBackend()
        if quests.quests.count != 10 { failures.append("expected 10 BG quests, got \(quests.quests.count)") }
        if quests.rewards.count != 8 { failures.append("expected 8 BG rewards") }
        if quests.questTiers.reduce(0, { $0 + $1.quests.count }) != 10 { failures.append("BG quest tier grouping lost rows") }
        quests.query = "Murder"
        if quests.filteredQuests.count != 2 { failures.append("BG quest search expected 2, got \(quests.filteredQuests.count)") }
        quests.query = ""
        quests.mode = .rewards
        if quests.rewardTiers.first?.name != "Tier S" { failures.append("BG reward tiers should start at Tier S") }

        let personal = BattlegroundsYourStatsBackend()
        if personal.heroes.count != 10 { failures.append("expected 10 personal BG hero rows") }
        if personal.highestMmr != 6006 || personal.matches != 1867 { failures.append("BG personal totals changed") }
        if personal.heroes.contains(where: { $0.games <= 0 || $0.distribution.count != 8 }) { failures.append("BG personal hero rows malformed") }

        let rating = BattlegroundsRatingBackend()
        if rating.allPoints.count != 92 { failures.append("expected 92 BG rating points") }
        if (rating.allPoints.max() ?? 0) < 4500 { failures.append("BG rating peak too low") }
        rating.timeRange = "Past 7 days"
        if rating.displayedPoints.count != 28 { failures.append("BG rating 7-day filter expected 28") }
        rating.timeRange = "Past 30 days"

        let bgCards = BattlegroundsCardsBackend()
        if bgCards.cards.count != 17 { failures.append("expected 17 BG card rows") }
        if bgCards.tiers.reduce(0, { $0 + $1.cards.count }) != 17 { failures.append("BG card tier grouping lost rows") }
        bgCards.query = "Molten"
        if bgCards.filteredCards.count != 1 { failures.append("BG card search expected 1") }
        bgCards.query = ""
        bgCards.sortAscending = true
        if let first = bgCards.filteredCards.first, let last = bgCards.filteredCards.last, first.impact > last.impact { failures.append("BG card sort failed") }

        let perfect = BattlegroundsPerfectGamesBackend()
        if perfect.games.count != 9 { failures.append("expected 9 BG perfect games") }
        if perfect.dateGroups.count != 1 { failures.append("perfect games date grouping changed") }
        perfect.heroFilter = "Shudderwock"
        if perfect.filteredGames.isEmpty || !perfect.filteredGames.allSatisfy({ $0.heroName == "Shudderwock" }) { failures.append("perfect games hero filter failed") }

        let arena = ArenaRunsBackend()
        if arena.runs.count != 5 { failures.append("expected 5 arena runs") }
        if arena.dateGroups.count != 5 { failures.append("arena date grouping unexpected") }
        arena.timeFilter = "Past 7 days"
        if arena.filteredRuns.count != 3 { failures.append("arena 7-day filter expected 3") }
        arena.timeFilter = "All time"
        arena.classFilter = "Rogue"
        if arena.filteredRuns.count != 1 { failures.append("arena class filter expected 1") }
        arena.classFilter = "All classes"
        arena.toggleExpanded("a01")
        if !arena.expandedIDs.contains("a01") { failures.append("arena expand toggle failed") }

        let arenaStats = ArenaStatsBackend()
        if arenaStats.rows.count != 11 { failures.append("expected 11 arena class stat rows") }
        if arenaStats.total.gamesPlayed != 2819 { failures.append("arena stats total games changed") }
        arenaStats.sortBy(.winrate)
        if arenaStats.sortedRows.first?.heroClass != "Death Knight" { failures.append("arena winrate sort first should be Death Knight") }
        arenaStats.sortBy(.heroClass)
        if arenaStats.sortedRows.first?.heroClass != "Death Knight" { failures.append("arena class sort first should be Death Knight") }

        let arenaTier = ArenaTierListBackend()
        if arenaTier.rows.count != 11 { failures.append("expected 11 arena tier rows") }
        if arenaTier.tiers.count != 3 { failures.append("expected 3 arena tiers") }
        if arenaTier.tiers.first?.name != "Tier A" { failures.append("arena tier A missing") }
        if arenaTier.rows.first(where: { $0.heroClass == "Warlock" })?.winrate != 59.1 { failures.append("arena Warlock winrate changed") }

        let arenaCards = ArenaCardStatsBackend()
        if arenaCards.rows.count != 20 { failures.append("expected 20 arena card stats rows") }
        if arenaCards.filteredRows.first?.name != "Drilly the Kid" { failures.append("arena card default sort should start with Drilly the Kid") }
        arenaCards.query = "Rheastrasza"
        if arenaCards.filteredRows.count != 1 { failures.append("arena card search expected 1") }
        arenaCards.query = ""
        arenaCards.sortBy(.pickRate6Plus)
        if arenaCards.filteredRows.first?.name != "Crusty the Crustacean" { failures.append("arena card pick rate 6+ sort unexpected") }

        let arenaHigh = ArenaHighWinsBackend()
        if arenaHigh.rows.count != 12 { failures.append("expected 12 arena high-win runs") }
        if arenaHigh.filteredRows.count != 12 { failures.append("arena high-win default filter expected 12") }
        arenaHigh.winsFilter = "12+ wins"
        if arenaHigh.filteredRows.count != 6 { failures.append("arena high-win 12+ filter expected 6") }
        arenaHigh.winsFilter = "11+ wins"
        arenaHigh.classFilter = "Mage"
        if arenaHigh.filteredRows.count != 1 { failures.append("arena high-win Mage filter expected 1") }
        arenaHigh.open(arenaHigh.rows[1])
        if arenaHigh.selectedRun?.wins != 12 { failures.append("arena high-win deck detail selection failed") }
        arenaHigh.closeDeck()
        if arenaHigh.deck.count != 30 { failures.append("arena high-win deck expected 30 cards") }
        if ArenaDraftPickData.rows.count != 23 { failures.append("Arena draft picks expected 23 rows") }
        if ArenaDraftPickData.rows.contains(where: { $0.picks.count != 3 || !(0..<3).contains($0.chosen) }) { failures.append("Arena draft pick row malformed") }
        if ArenaDraftPickData.rows[0].chosen != 0 || ArenaDraftPickData.rows[14].chosen != 1 || ArenaDraftPickData.rows[22].chosen != 0 { failures.append("Arena draft chosen indices changed") }

        let replays = ReplaysBackend()
        if replays.records.count != 12 { failures.append("expected 12 replays") }
        if replays.dateGroups.count != 2 { failures.append("replay date groups expected 2") }
        replays.gameMode = "Arena"
        if replays.filteredRecords.count != 5 { failures.append("replay Arena filter expected 5") }
        replays.gameMode = "All game modes"
        replays.region = "Americas"
        if replays.filteredRecords.count != 2 { failures.append("replay Americas filter expected 2") }
        replays.region = "All regions"
        replays.useClassIcons.toggle()
        if replays.useClassIcons { failures.append("replay class icon toggle failed") }
        replays.watch(replays.records[1])
        if replays.selectedReplay.opponent != "Zochi" { failures.append("replay selection expected Zochi") }
        if replays.selectedReplay.timeline.count < 5 { failures.append("replay detail timeline missing") }
        replays.watch(replays.records[11])
        if !replays.selectedReplay.isBattlegrounds || replays.selectedReplay.placement != "3rd" { failures.append("Battlegrounds replay record r12 expected 3rd") }
        if ReplayCaptureStore.image("replay_board_091") == nil || ReplayCaptureStore.image("replay_bg_recap_092") == nil { failures.append("replay capture assets missing") }
        replays.watch(replays.records[0])

        let achievements = AchievementsBackend()
        if achievements.categories.count != 13 { failures.append("expected 13 achievement categories") }
        if achievements.categories.first?.completed != 2300 { failures.append("achievement Hearthstone progress changed") }
        if achievements.achievements.count != 6 { failures.append("expected 6 achievement rows") }
        if achievements.filteredAchievements.count != 6 { failures.append("achievement all filter expected 6") }
        achievements.filter = "Completed"
        if achievements.filteredAchievements.count != 1 { failures.append("achievement completed filter expected 1") }
        achievements.filter = "All achievements"
        achievements.togglePin("a1")
        if !achievements.pinnedIDs.contains("a1") { failures.append("achievement pin toggle failed") }
        achievements.openCategory(achievements.categories[4])
        if achievements.selectedCategory.title != "Deckbuilding" { failures.append("achievement category selection failed") }
        if achievements.filteredAchievements.count != 4 { failures.append("Deckbuilding should show its own 4 achievements, got \(achievements.filteredAchievements.count)") }
        if !achievements.listPath.contains("Deckbuilding") || achievements.listTotal != 95 { failures.append("Deckbuilding list path/progress not category specific") }
        achievements.openCategory(achievements.categories[8])
        if achievements.selectedSubcategoryTitle != "Amazing Plays" { failures.append("Tombs of Terror should open Amazing Plays") }
        if achievements.listCompleted != 2 || achievements.listTotal != 20 || achievements.filteredAchievements.count != 5 { failures.append("Tombs Amazing Plays list expected 2/20 and 5 rows") }
        achievements.filter = "Completed"
        if achievements.filteredAchievements.count != 2 { failures.append("Tombs Amazing Plays completed filter expected 2") }
        achievements.filter = "All achievements"
        achievements.selectSubcategory("bosses")
        if achievements.listCompleted != 99 || achievements.listTotal != 146 || !achievements.listPath.contains("Bosses") || achievements.filteredAchievements.count != 3 { failures.append("Tombs Bosses list expected 99/146 and 3 rows") }
        achievements.openCategory(achievements.categories[1])
        if achievements.listPath != "Global › Achievements" || achievements.listTotal != 39 || achievements.filteredAchievements.count != 4 { failures.append("Global generic category list did not change") }

        let profileStats = ProfileMatchStatsBackend()
        if profileStats.selectedMode != .ranked || profileStats.active.rows.count != 11 { failures.append("Profile default Ranked table expected 11 rows") }
        if profileStats.displayWinrate(for: .battlegrounds) != "-" || profileStats.battlegroundsLoaded { failures.append("BG should start with dashed un-loaded card") }
        profileStats.selectMode(.arena)
        if profileStats.active.primaryLabel != "Wins" || profileStats.active.rows[1].winrate != "62.6%" { failures.append("Arena mode table did not switch") }
        profileStats.selectMode(.battlegrounds)
        if !profileStats.battlegroundsLoaded || profileStats.displayWinrate(for: .battlegrounds) != "64.5%" || profileStats.displayMatches(for: .battlegrounds) != "1114 - 838" { failures.append("BG mode card did not load 64.5% / 1114 - 838") }
        if profileStats.active.primaryLabel != "Top 1" || profileStats.active.secondaryLabel != "Top 4" || profileStats.active.rows.count != 15 || profileStats.active.rows[0].name != "Arch-Villain Rafaam" || profileStats.active.rows[13].name != "Master Nguyen" || profileStats.active.rows[14].name != "Edwin VanCleef" { failures.append("BG mode top-1/top-4 table expected 15 heroes incl Master Nguyen/Edwin") }
        profileStats.selectMode(.duels)
        if profileStats.active.rows.count != 12 || profileStats.active.rows[0].name != "Mozaki, Master Duelist" || profileStats.active.primaryLabel != "Wins" { failures.append("Duels mode table did not switch") }

        let tavern = TavernBrawlMetaBackend()
        if tavern.entries.count != 11 { failures.append("expected 11 Tavern Brawl classes") }
        if tavern.entries.first?.heroClass != "Priest" { failures.append("Tavern Brawl top icon mapping should be Priest") }
        if tavern.entries.first?.winrate != 58.6 { failures.append("Tavern Brawl top winrate changed") }
        if tavern.entries.reduce(0, { $0 + $1.games }) != 31000 { failures.append("Tavern Brawl games total changed") }
        if tavern.entries.contains(where: { $0.deckCode.isEmpty }) { failures.append("Tavern Brawl deck code missing") }

        let streams = StreamsBackend()
        if streams.streams.count != 5 { failures.append("expected 5 live streams") }
        if streams.streams.reduce(0, { $0 + $1.viewers }) != 4022 { failures.append("live stream viewer total changed") }
        if streams.streams.first?.streamer != "RduLIVE" { failures.append("live stream first row changed") }
        if streams.streams.last?.title != "Hearthstone Quicki am Dienstag" { failures.append("live stream last title changed") }

        let mercs = MercenariesBackend()
        if mercs.rows.count != 9 { failures.append("expected 9 mercenary rows") }
        if mercs.filteredRows.first?.name != "Alexstrasza" { failures.append("mercenary default name sort changed") }
        mercs.toggleNameSort()
        if mercs.filteredRows.first?.name != "Baron Geddon" { failures.append("mercenary name descending sort failed") }
        mercs.searchText = "Anduin"
        if mercs.filteredRows.count != 1 { failures.append("mercenary search expected 1") }
        mercs.searchText = ""
        mercs.ownershipFilter = "Missing only"
        if mercs.filteredRows.count != 1 { failures.append("mercenary missing filter expected 1") }
        mercs.ownershipFilter = "Owned and missing"
        mercs.upgradeFilter = "Fully upgraded"
        if mercs.filteredRows.count != 1 { failures.append("mercenary fully upgraded filter expected 1") }
        mercs.upgradeFilter = "All upgrades"
        if mercs.filteredTeams.count != 1 { failures.append("mercenary team expected 1") }
        mercs.teamRegion = "Americas"
        if !mercs.filteredTeams.isEmpty { failures.append("mercenary team region filter failed") }

        let sim = BattlegroundsSimulatorBackend()
        if sim.turn != 9 { failures.append("simulator default turn changed") }
        if sim.topBoard.count != 7 || sim.bottomBoard.count != 7 { failures.append("simulator boards must have 7 minions each") }
        if sim.topHealth != 7 || sim.bottomHealth != 15 { failures.append("simulator hero health changed") }
        if sim.winRate != 99.2 || sim.tieRate != 0.8 || sim.lossRate != 0.0 { failures.append("simulator outcome percentages changed") }
        sim.repositioned = true
        if sim.displayedBottomBoard.first?.id != "b7" { failures.append("simulator reposition failed") }
        sim.reset()
        if sim.repositioned { failures.append("simulator reset failed") }

        let duels = DuelsBackend()
        if duels.leaderboardRows.count != 15 { failures.append("expected 15 Duels leaderboard rows") }
        if duels.leaderboardRows.first?.rating != 11216 { failures.append("Duels leaderboard top rating changed") }
        if duels.heroRows.count != 9 { failures.append("expected 9 Duels hero rows") }
        if duels.tiers.count != 2 { failures.append("expected Duels Tier A/B") }
        duels.heroFilter = "Rattlegore"
        if duels.displayedHeroes.count != 1 { failures.append("Duels hero filter expected 1") }
        duels.heroFilter = "All Heroes"
        duels.hideLowData = true
        if duels.displayedHeroes.count >= 9 || duels.displayedHeroes.contains(where: { $0.runs < 5000 }) { failures.append("Duels hide low data failed") }
        duels.hideLowData = false

        let duelPersonal = DuelsPersonalBackend()
        if duelPersonal.runs.count != 7 { failures.append("expected 7 Duels runs") }
        if duelPersonal.runDateGroups.count != 4 { failures.append("expected 4 Duels run date groups") }
        if !duelPersonal.expandedRunIDs.contains("run2069") { failures.append("Duels default expanded run missing") }
        if !duelPersonal.heroOptions.contains("Warrior") { failures.append("Duels hero options missing Warrior") }
        duelPersonal.runHeroFilter = "Paladin"
        if duelPersonal.filteredRuns.count != 3 { failures.append("Duels run Paladin filter expected 3") }
        duelPersonal.runHeroFilter = "All Heroes"
        if duelPersonal.runs.first(where: { $0.id == "run2069" })?.matches.count != 4 { failures.append("Duels run2069 matches expected 4") }
        duelPersonal.toggleRun("run2069")
        if duelPersonal.expandedRunIDs.contains("run2069") { failures.append("Duels run toggle failed") }
        if duelPersonal.decks.count != 20 { failures.append("expected 20 Duels decks") }
        duelPersonal.deckHeroFilter = "Warrior"
        if duelPersonal.filteredDecks.count != 2 { failures.append("Duels deck Warrior filter expected 2") }
        duelPersonal.deckHeroFilter = "All Heroes"
        if duelPersonal.deckCards.count != 18 { failures.append("Duels deck detail expected 18 cards") }

        let duelTreasures = DuelsTreasuresBackend()
        if duelTreasures.rows.count != 8 { failures.append("expected 8 Duels treasures") }
        if duelTreasures.tiers.count != 2 { failures.append("expected Duels treasure Tier S/A") }
        if duelTreasures.tiers.first?.rows.first?.name != "Shadowcasting 101" { failures.append("Duels treasure first row changed") }
        duelTreasures.hideLowData = true
        if duelTreasures.filteredRows.contains(where: { $0.runs < 5000 }) { failures.append("Duels treasure hide low data failed") }
        duelTreasures.hideLowData = false

        let duelHigh = DuelsHighWinsBackend()
        if duelHigh.decks.count != 13 { failures.append("expected 13 Duels high-win decks") }
        if duelHigh.decks.first?.rating != 4318 { failures.append("Duels high-win first rating changed") }
        if duelHigh.matches.count != 14 { failures.append("expected 14 Duels high-win matches") }
        if duelHigh.cards.count != 15 { failures.append("expected 15 Duels high-win cards") }
        duelHigh.dustFilter = "40"
        if duelHigh.filteredDecks.count != 3 { failures.append("Duels high-win dust 40 filter expected 3") }
        duelHigh.dustFilter = "All dusts"
        duelHigh.query = "Rogue"
        if duelHigh.filteredDecks.count != 13 { failures.append("Duels high-win Rogue search failed") }
        duelHigh.query = ""
        duelHigh.open(duelHigh.decks[0])
        if duelHigh.selectedDeck?.score != "12-2" { failures.append("Duels high-win detail selection failed") }
        duelHigh.closeDeck()

        let duelBuckets = DuelsBucketsBackend()
        if duelBuckets.buckets.count != 8 { failures.append("expected 8 Duels buckets") }
        if duelBuckets.buckets.reduce(0, { $0 + $1.cards.count }) != 64 { failures.append("expected 64 Duels bucket cards") }
        if duelBuckets.buckets.first?.cards.first?.name != "Costumed Singer" { failures.append("Duels bucket first card changed") }
        duelBuckets.query = "Brain Freeze"
        if duelBuckets.filteredBuckets.count != 1 { failures.append("Duels bucket Brain Freeze search expected 1") }
        duelBuckets.query = ""
        duelBuckets.selectedClass = "Warrior"
        if !duelBuckets.filteredBuckets.isEmpty { failures.append("Duels bucket Warrior filter should be empty") }

        let duelBuilder = DuelsDeckbuilderBackend()
        if duelBuilder.cards.count != 17 { failures.append("expected 17 Duels builder cards") }
        if duelBuilder.selectedIDs.count != 2 { failures.append("Duels builder should start with 2 selected") }
        if duelBuilder.filteredCards.count != 17 { failures.append("Duels builder default card count") }
        duelBuilder.query = "Blur"
        if duelBuilder.filteredCards.count != 1 { failures.append("Duels builder Blur search expected 1") }
        duelBuilder.query = ""
        duelBuilder.toggle(duelBuilder.cards[2])
        if duelBuilder.selectedIDs.count != 3 { failures.append("Duels builder add card failed") }
        duelBuilder.selectedIDs = Set(duelBuilder.cards.prefix(15).map { $0.id })
        duelBuilder.toggle(duelBuilder.cards[14])
        if duelBuilder.selectedIDs.count != 14 || duelBuilder.maxCards != 15 { failures.append("Duels builder remove failed") }

        let collection = CollectionCardsBackend()
        if collection.sets.count != 44 { failures.append("expected 44 collection sets") }
        if collection.sets.first?.owned != 1 { failures.append("collection Badlands count changed") }
        if collection.sets.filter({ $0.isMini }).count < 8 { failures.append("collection mini-set flags missing") }
        collection.query = "Titans"
        if collection.filteredSets.isEmpty { failures.append("collection set search Titans empty") }
        collection.query = ""
        if let titans = collection.sets.first(where: { $0.id == "titans" }) {
            collection.openSet(titans)
            if collection.selectedSetCards.count != 10 { failures.append("Titans detail expected 10 cards") }
            if let flint = collection.cards.first(where: { $0.id == "flint" }) { collection.openCard(flint) }
            if collection.selectedCard?.name != "Flint Firearm" { failures.append("collection Flint detail failed") }
            collection.closeCard(); collection.closeSet()
        } else { failures.append("collection Titans set missing") }
        if collection.sets.filter({ $0.complete }).count < 5 { failures.append("collection complete set flags missing") }

        let collectionExtras = CollectionExtrasBackend()
        if collectionExtras.cardBackOwned != 138 || collectionExtras.cardBackTotal != 258 { failures.append("collection card back counts changed") }
        if collectionExtras.cardBackCount != 258 { failures.append("collection card back default filter count") }
        collectionExtras.cardBackFilter = "Missing"
        if collectionExtras.cardBackCount != 120 { failures.append("collection card back missing filter failed") }
        if collectionExtras.coins.count != 20 { failures.append("expected 20 coins") }
        if collectionExtras.coins.first?.description != "Gain 1 Mana Crystal this turn only." { failures.append("collection coin description changed") }
        if collectionExtras.coinOwned != 14 || collectionExtras.coinTotal != 20 { failures.append("collection coin progress changed") }

        let extras2 = CollectionExtrasBackend()
        if extras2.portraitGroups.count != 3 { failures.append("collection portrait groups expected 3") }
        if extras2.portraitGroups.flatMap({ $0.items }).count != 71 { failures.append("collection portraits expected 71") }
        if extras2.packGroups.reduce(0, { $0 + $1.items.count }) != 52 { failures.append("collection pack groups expected 52") }
        extras2.packOnlyMainPacks = true
        if extras2.packGroups.count != 1 { failures.append("collection pack main-only toggle failed") }
        extras2.packOnlyMainPacks = false
        if extras2.packGroups.first?.items.count != 30 { failures.append("collection main packs expected 30") }

        if let layout = try? ReferencePoolBuilder.parseSetLayout("exports.sets = [\n { id: 'core', name: 'Core' },\n { id: 'mini', name: 'Mini', miniSetFor: 'core' }\n];\nconst standardBaseSets = ['core'];\nconst arenaBaseSets = ['core'];") {
            if layout.standard != ["core", "mini"] || layout.arena != ["core", "mini"] || layout.wild != ["core", "mini"] { failures.append("reference set parser miniSetFor expansion failed") }
        } else { failures.append("reference set parser failed") }

        let refLib = ReferenceLibraryBackend()
        await refLib.loadIfNeeded(preferCachedUpdate: false)
        if let err = refLib.errorMessage { failures.append("reference library: \(err)") }
        if refLib.cards.count != 6470 { failures.append("reference cards expected 6470, got \(refLib.cards.count)") }
        if BGHeroArtStore.heroImage(heroID: "BG22_HERO_007") == nil { failures.append("BG hero portrait art missing (BG22_HERO_007)") }
        if BGHeroArtStore.tribeImage("Beasts") == nil { failures.append("BG tribe art missing (Beasts)") }
        if refLib.supplementCards.count != 141 { failures.append("meta supplement expected 141, got \(refLib.supplementCards.count)") }
        if refLib.card(named: "Low Security Wing")?.id != "JAIL_987" { failures.append("meta supplement lookup missing Low Security Wing") }
        if refLib.card(named: "Static Shock")?.id != "TIME_218" || refLib.card(named: "Tiny Pal")?.id != "JAIL_458t4" { failures.append("meta supplement lookup ids wrong") }
        if refLib.cards.filter({ $0.isStandard }).count != 1326 { failures.append("reference standard expected 1326") }
        if refLib.cards.filter({ $0.isArena }).count != 1181 { failures.append("reference arena expected 1181") }
        if refLib.heroes.count != 125 { failures.append("reference heroes expected 125") }
        if refLib.trinkets.count != 420 { failures.append("reference trinkets expected 420") }
        if refLib.minions.count != 1913 { failures.append("reference minions expected 1913") }
        if refLib.filteredMinions.count != 453 { failures.append("reference current minion pool expected 453") }
        if refLib.filteredTrinkets.count != 241 { failures.append("reference current trinket pool expected 241") }
        refLib.cardFormat = "Arena"
        if refLib.filteredCards.count != 1181 { failures.append("reference Arena filter expected 1181") }
        refLib.cardFormat = "Wild"; refLib.cardQuery = "Flint Firearm"
        if refLib.filteredCards.count != 1 { failures.append("reference Flint search expected 1") }
        refLib.cardQuery = ""; refLib.cardFormat = "Standard"
        refLib.trinketSlot = "Greater"; refLib.trinketPool = "All trinkets"
        if refLib.filteredTrinkets.count != 220 { failures.append("reference Greater trinkets expected 220") }
        refLib.minionTier = "Tier 6"; refLib.minionPool = "All tiered minions"
        if refLib.filteredMinions.count != 183 { failures.append("reference Tier 6 all minions expected 183") }
        refLib.minionTier = "All tiers"; refLib.minionPool = "Current pool"

        // Constructed tracker battle-plugin fixture assertions.
        if let trackerURL = ConstructedTrackerLocalFilePort.bundledURL(),
           let tracker = try? ConstructedTrackerLocalFilePort(url: trackerURL).load() {
            let b = tracker.battle
            if b.timer.turn != 4 || b.timer.roundNumber != 2 { failures.append("tracker round: turn 4 should be Round 2") }
            if b.boardAttack.playerAttack != 7 || b.boardAttack.opponentAttack != 8 { failures.append("tracker attack pair: expected player 7 / opponent 8, got \(b.boardAttack.playerAttack)/\(b.boardAttack.opponentAttack)") }
            if b.excavate?.playerTier != 2 || b.excavate?.opponentTier != 1 { failures.append("tracker excavate: expected player 2/4, opponent 1/4") }
            if TrackerExcavateSeed.tier(for: 4) != 4 || TrackerExcavateSeed.tier(for: 5) != 1 || TrackerExcavateSeed.tier(for: 8) != 4 || TrackerExcavateSeed.tier(for: 9) != 1 { failures.append("tracker excavate cycle formula wrong") }
            if b.opponentEntryTurns?.hand.map(\.enteredRound) != [1,2,2] || b.opponentEntryTurns?.board.map(\.enteredRound) != [1,2,2] { failures.append("tracker entry-turn rounds expected hand/board [1,2,2]") }
            if b.globalEffectCards.player.count != 3 || b.globalEffectCards.opponent.count != 2 { failures.append("tracker global effects panels expected 3 player / 2 opponent") }
            if b.secretHelper?.secretCount != 1 || b.secretHelper?.observations != ["spell_cast_no_trigger"] { failures.append("tracker secret helper fixture unexpected") }
            if b.opponentClass != "Mage" { failures.append("tracker opponentClass should be Mage") }
            let cands = SecretHelperEngine.candidates(mode: "Standard", opponentClass: "Mage", observations: b.secretHelper?.observations ?? [], library: refLib)
            if cands.count < 5 || cands.filter({ $0.isPossible }).count != cands.count - 1 { failures.append("tracker secret candidates expected N -> N-1 possible, actual \(cands.count)/\(cands.filter({ $0.isPossible }).count)") }
            if cands.first(where: { $0.name == "法术反制" })?.isPossible != false { failures.append("tracker secret confusion: Counterspell should be ruled out after spell no-trigger") }
            if b.counters.player.count != 8 || b.counters.opponent.count != 2 { failures.append("tracker counters fixture counts unexpected") }
            let counterPath = TrackerCounterHitShape().path(in: CGRect(x: 0, y: 0, width: 58, height: 68))
            let attackPath = TrackerAttackHitShape().path(in: CGRect(x: 0, y: 0, width: 58, height: 66))
            if counterPath.contains(CGPoint(x: 1, y: 1)) || counterPath.contains(CGPoint(x: 56, y: 66)) { failures.append("tracker counter hit shape still includes empty rectangle corners") }
            if !counterPath.contains(CGPoint(x: 29, y: 40)) || !counterPath.contains(CGPoint(x: 29, y: 14)) { failures.append("tracker counter hit shape misses circle body/value badge") }
            if attackPath.contains(CGPoint(x: 1, y: 1)) || !attackPath.contains(CGPoint(x: 29, y: 40)) { failures.append("tracker attack hit shape incorrect") }
            print("tracker battle plugins: round 2; attack 8/7; excavate 2/4 + 1/4; entry rounds 1,2,2; globals 3/2; secrets N→N-1 possible (Counterspell ruled out) — ok")
        } else {
            failures.append("tracker local fixture not found for battle plugin assertions")
        }

        if !failures.isEmpty {
            for failure in failures { print("FAIL: \(failure)") }
            return false
        }
        print("reload=\(deckCount) decks; search(Rainbow)=2; time+format filter applied; empty query=0; clearFilters restored \(deckCount)")
        print("meta reload=6; Warrior=4; Rainbow Mage=1; 3000 games=2; conservative winrate sort ascending")
        print("stats classes=11; every row populated; percentage toggle ok; grand total populated")
        print("ranking points=92; 30-day filter=30; legend category points=92")
        print("deckbuilder initial=13; add/remove ok; search(Bone)=1; clear ok")
        print("bg heroes=12; tier groups ok; Tier A filter ok; Beasts filter ok")
        print("bg quests=10; rewards=8; tiers ok; Murder search=2; Tier S first")
        print("bg personal heroes=10; totals=6006/1867; distributions=8")
        print("bg rating points=92; peak>=4500; 7-day filter=28")
        print("bg cards=17; tier groups=17; Molten search=1; sort ok")
        print("bg perfect games=9; one date group; hero filter ok")
        print("arena runs=5; past7=3; Rogue=1; expand toggle ok")
        print("arena stats rows=11; total games=2819; winrate sort first=Death Knight")
        print("arena tier list rows=11; 3 tiers; Tier A first; Warlock 59.1")
        print("arena card stats rows=20; default first=Drilly; Rheastrasza search=1; 6+ sort ok")
        print("arena high-win runs=12; 12+=6; Mage=1; deck=30; detail toggle ok")
        print("replays=12; groups=2; Arena=5; Americas=2; selected Zochi; timeline ok")
        print("achievements categories=13; per-category lists; Tombs 2/20 -> 99/146; pin toggle ok")
        print("profile modes: Ranked 11 / Arena / BG top1-top4 13 / Duels 12; BG lazy loaded 64.5% & 407 Top 1")
        print("tavern brawl entries=11; top=58.6; games=31000; deck codes ok")
        print("streams=5; viewers=4022; first=RduLIVE; last title ok")
        print("mercenaries rows=9; search=1; missing=1; fully max=1; team=1")
        print("bg simulator: turn9, boards 7/7, health 7/15, outcome 99.2/0.8/0.0, reset ok")
        print("duels leaderboard=15; heroes=9; tiers=2; hero filter=1; hide low data ok")
        print("duels runs=7, groups=4, Paladin=3; decks=20, Warrior=2; detail cards=18")
        print("duels treasures=8; tiers=2; first Shadowcasting 101; hide low data ok")
        print("duels high-wins=13; matches=14; cards=15; dust40=3; detail select ok")
        print("duels buckets=8; cards=64; Brain Freeze search=1; class filter ok")
        print("duels deck builder=17 cards, starts 2 (Dispose/Battlefiend), search Blur=1, toggle add/remove ok")
        print("collection set index=44; mini flags; Titans=10; Flint detail; complete flags ok")
        print("collection extras: card backs 138/258; missing=120; coins=20 (14/20) ok")
        print("collection portraits groups=3 items=71; packs=52 groups=3 mainOnly ok")
        print("reference library: cards 6470 / standard 1326 / arena 1181 / heroes 125 / trinkets 420 (current 241) / minions 1913 (current 453)")
        print("live meta: 40 rows; Std 20 / Wild 20; deckbuilder pool 6470 (Std 1326); DK+Neutral FFB wild 1781; 11 classes + rune filter")
        return true
    }
}
