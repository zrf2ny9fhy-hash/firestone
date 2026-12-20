import SwiftUI

private func refClassColor(_ card: RefCard) -> Color {
    let name = (card.classes ?? []).first?.uppercased() ?? "NEUTRAL"
    switch name {
    case "MAGE": return Color(hex: 0x4a72b8)
    case "WARLOCK": return Color(hex: 0x6f3f8f)
    case "WARRIOR": return Color(hex: 0x9a543e)
    case "HUNTER": return Color(hex: 0x4d7d55)
    case "PALADIN": return Color(hex: 0xb3953e)
    case "PRIEST": return Color(hex: 0xa2a0ae)
    case "ROGUE": return Color(hex: 0x425555)
    case "SHAMAN": return Color(hex: 0x365e8e)
    case "DRUID": return Color(hex: 0x6c5b2e)
    case "DEMONHUNTER": return Color(hex: 0x23625f)
    case "DEATHKNIGHT": return Color(hex: 0x4e6a7e)
    default: return Color(hex: 0x514257)
    }
}

private func refHeroAsset(_ classes: [String]) -> String? {
    let raw = classes.first?.uppercased() ?? "NEUTRAL"
    switch raw {
    case "WARRIOR": return "warrior"
    case "SHAMAN": return "shaman"
    case "ROGUE": return "rogue"
    case "PALADIN": return "paladin"
    case "HUNTER": return "hunter"
    case "DRUID": return "druid"
    case "WARLOCK": return "warlock"
    case "MAGE": return "mage"
    case "PRIEST": return "priest"
    case "DEMONHUNTER": return "demon-hunter"
    case "DEATHKNIGHT": return "death-knight"
    default: return nil
    }
}

private func refNumber(_ value: Int) -> String { value.formatted(.number.grouping(.automatic)) }
func refTribeLabel(_ raw: String) -> String { raw.replacingOccurrences(of: "_", with: " ").capitalized }

struct ReferenceCardLibraryView: View {
    @EnvironmentObject private var backend: ReferenceLibraryBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if backend.data == nil {
                ProgressView("Loading Firestone reference data…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = backend.errorMessage {
                Text(error).foregroundStyle(FS.loss).padding(.top, 40)
            } else if let card = backend.selectedCard {
                cardDetail(card)
            } else {
                list
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                FSFilterMenu(selection: $backend.cardFormat, options: backend.cardFormats, width: 115)
                FSFilterMenu(selection: $backend.cardClass, options: backend.cardClassOptions, width: 135)
                FSFilterMenu(selection: $backend.cardType, options: backend.cardTypes, width: 115)
                FSFilterMenu(selection: $backend.cardCost, options: backend.cardCosts, width: 100)
                FSFilterMenu(selection: $backend.cardSort, options: backend.cardSorts, width: 90)
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                    TextField("Search cards...", text: $backend.cardQuery).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                }.padding(.horizontal, 8).frame(width: 190, height: 30)
                    .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                Spacer(minLength: 0)
            }
.zIndex(100)
            HStack(spacing: 6) {
                Text("\(backend.cardFormat) Card Library").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                Text(verbatim: "\(refNumber(backend.filteredCards.count)) of \(refNumber(backend.cardModeTotal))").font(FSFont.ui(13)).monospacedDigit().foregroundStyle(FS.textDim)
                Spacer()
                Text(backend.data?.meta.source ?? "@firestone-hs/reference-data").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
            }
            FSPageScroll {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(backend.filteredCards) { card in cardTile(card) }
                }
                if backend.filteredCards.isEmpty { Text("No cards match these filters.").foregroundStyle(FS.textDim).padding(.top, 50) }
            }
        }
    }

    private func cardTile(_ card: RefCard) -> some View {
        Button { backend.selectedCard = card } label: {
            ZStack(alignment: .topLeading) {
                VStack(spacing: 3) {
                    Spacer(minLength: 0)
                    Text(card.name).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.textBright).lineLimit(2).multilineTextAlignment(.center)
                    Text(card.type + ((card.races?.first.map { " · " + refTribeLabel($0) } ?? ""))).font(FSFont.ui(10)).foregroundStyle(FS.textDim)
                    Spacer(minLength: 0)
                }.padding(.horizontal, 8).padding(.top, 26).padding(.bottom, 4).frame(maxWidth: .infinity, minHeight: 118)
                    .background(
                        ZStack {
                            CardArtView(cardID: card.id, height: 118).opacity(0.75)
                            LinearGradient(colors: [refClassColor(card).opacity(0.35), FS.surface.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(FS.accent.opacity(0.45), lineWidth: 1))
                Text(card.cost.map { "\($0)" } ?? "·").font(FSFont.ui(16, weight: .bold)).foregroundStyle(FS.textBright)
                    .frame(width: 28, height: 28).background(FS.background.opacity(0.8), in: Circle()).padding(5)
                if let attack = card.attack, let health = card.health {
                    HStack {
                        Text(verbatim: "\(attack)").foregroundStyle(FS.accent)
                        Spacer(); Text(verbatim: "\(health)").foregroundStyle(FS.loss)
                    }.font(FSFont.ui(12, weight: .bold)).padding(.horizontal, 8).padding(.bottom, 4).frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }.buttonStyle(.plain).help(card.name)
    }

    private func cardDetail(_ card: RefCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { backend.selectedCard = nil } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.left"); Text(card.name) }
                    .font(FSFont.ui(22, weight: .medium)).foregroundStyle(FS.accent)
            }.buttonStyle(.plain)
            HStack(alignment: .top, spacing: 42) {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 10) {
                        Spacer(minLength: 0)
                        Text(card.name).font(FSFont.ui(23, weight: .semibold)).foregroundStyle(FS.textBright).multilineTextAlignment(.center)
                        Text(refPlainText(card.text)).font(FSFont.ui(15)).foregroundStyle(FS.text).multilineTextAlignment(.center).padding(.horizontal, 22)
                        Spacer(minLength: 0)
                    }.padding(.top, 44).padding(.bottom, 30).frame(width: 330, height: 390)
                        .background(
                            ZStack {
                                CardArtView(cardID: card.id, height: 390).opacity(0.55)
                                LinearGradient(colors: [refClassColor(card).opacity(0.5), FS.surface.opacity(0.9)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            }
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(FS.accent.opacity(0.7), lineWidth: 2))
                    Text(card.cost.map { "\($0)" } ?? "·").font(FSFont.ui(27, weight: .bold)).foregroundStyle(FS.textBright)
                        .frame(width: 48, height: 48).background(FS.background.opacity(0.8), in: Circle()).padding(8)
                }
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        if card.isStandard { formatBadge("STANDARD") }
                        if card.isWild { formatBadge("WILD") }
                        if card.isArena { formatBadge("ARENA") }
                    }
                    detailRow("Type", card.type)
                    detailRow("Class", (card.classes ?? []).map(refClassLabel).joined(separator: " / "))
                    detailRow("Set", card.setName ?? card.set)
                    detailRow("Rarity", card.rarity ?? "—")
                    if let attack = card.attack, let health = card.health { detailRow("Stats", "\(attack) / \(health)") }
                    if let school = card.spellSchool { detailRow("School", school) }
                    if let races = card.races, !races.isEmpty { detailRow("Tribe", races.map(refTribeLabel).joined(separator: ", ")) }
                    if let mechanics = card.mechanics, !mechanics.isEmpty { detailRow("Mechanics", mechanics.joined(separator: ", ")) }
                    detailRow("Card ID", card.id)
                    Rectangle().fill(FS.line).frame(height: 1).padding(.vertical, 4)
                    Text(refPlainText(card.text)).font(FSFont.ui(15)).foregroundStyle(FS.text).frame(maxWidth: 560, alignment: .leading)
                    Text("Source: Firestone \(backend.data?.meta.source ?? "@firestone-hs/reference-data") · cards_enUS").font(FSFont.ui(11)).foregroundStyle(FS.textDim).padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).foregroundStyle(FS.accent).frame(width: 80, alignment: .leading)
            Text(value).foregroundStyle(FS.text)
        }.font(FSFont.ui(14))
    }
    private func formatBadge(_ text: String) -> some View {
        Text(text).font(FSFont.ui(10, weight: .bold)).foregroundStyle(FS.background).padding(.horizontal, 6).padding(.vertical, 2)
            .background(FS.accent, in: Capsule())
    }
}

struct ReferenceHeroLibraryView: View {
    @EnvironmentObject private var backend: ReferenceLibraryBackend
    @EnvironmentObject private var store: PrototypeStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if backend.data == nil {
                ProgressView("Loading Battlegrounds hero library…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 8) {
                    Text("Battlegrounds Hero Library").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                    Text(verbatim: "\(backend.filteredHeroes.count) of \(backend.heroes.count) heroes").font(FSFont.ui(13)).foregroundStyle(FS.textDim)
                    Spacer()
                    FSFilterMenu(selection: $backend.heroClass, options: backend.heroClassOptions, width: 130)
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                        TextField("Search heroes...", text: $backend.heroQuery).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                    }.padding(.horizontal, 8).frame(width: 200, height: 30)
                        .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                }
.zIndex(100)
                Text("Filters: battlegroundsHero == true · hero power via tags.HERO_POWER").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(backend.filteredHeroes) { hero in heroTile(hero) }
                    }
                    if backend.filteredHeroes.isEmpty { Text("No heroes match these filters.").foregroundStyle(FS.textDim).padding(.top, 40) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func heroTile(_ hero: RefHero) -> some View {
        Button { store.flash("\(hero.name) — \(hero.health) HP / \(hero.armor) armor") } label: {
            HStack(alignment: .top, spacing: 10) {
                Group {
                    if let image = BGHeroArtStore.heroImage(heroID: hero.id) {
                        BGHeroPortraitView(image: image, name: hero.name, health: hero.health, width: 56, height: 64)
                            .frame(width: 60, height: 72)
                    } else if let asset = refHeroAsset(hero.classes), let image = HeroPortraitStore.image(asset) {
                        Image(nsImage: image).resizable().scaledToFit().frame(width: 60, height: 72)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8).fill(FS.surfaceRaised).frame(width: 56, height: 72)
                            Image(systemName: "shield.lefthalf.filled").font(.system(size: 22)).foregroundStyle(FS.accent.opacity(0.8))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(hero.name).font(FSFont.ui(15, weight: .semibold)).foregroundStyle(FS.accent).lineLimit(2)
                    Text(verbatim: "\(hero.health) HP" + (hero.armor > 0 ? " · \(hero.armor) armor" : "")).font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                    if let power = hero.heroPower {
                        Text(power.name ?? "Hero power").font(FSFont.ui(12, weight: .medium)).foregroundStyle(FS.textBright)
                        Text(refPlainText(power.text)).font(FSFont.ui(10)).foregroundStyle(FS.text).lineLimit(3)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10).frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
            .background(FS.surface.opacity(0.4))
            .overlay(Rectangle().stroke(FS.line.opacity(0.55), lineWidth: 1))
        }.buttonStyle(.plain)
    }
}

struct ReferenceTrinketLibraryView: View {
    @EnvironmentObject private var backend: ReferenceLibraryBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if backend.data == nil {
                ProgressView("Loading Battlegrounds trinkets…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 8) {
                    Text("Battlegrounds Trinkets").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                    Text(verbatim: "\(backend.filteredTrinkets.count) of \(backend.trinkets.count)").font(FSFont.ui(13)).foregroundStyle(FS.textDim)
                    Spacer()
                    FSFilterMenu(selection: $backend.trinketSlot, options: backend.trinketSlots, width: 110)
                    FSFilterMenu(selection: $backend.trinketPool, options: backend.trinketPools, width: 145)
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                        TextField("Search trinkets...", text: $backend.trinketQuery).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                    }.padding(.horizontal, 8).frame(width: 200, height: 30)
                        .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                }
.zIndex(100)
                Text("TYPE Battleground_trinket · LESSER_TRINKET 200 / GREATER_TRINKET 220 · current pool isBaconPool 241").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(backend.filteredTrinkets) { trinket in trinketTile(trinket) }
                    }
                    if backend.filteredTrinkets.isEmpty { Text("No trinkets match these filters.").foregroundStyle(FS.textDim).padding(.top, 40) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func trinketTile(_ trinket: RefTrinket) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(trinket.name).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.accent).lineLimit(2)
                Spacer(minLength: 2)
                if trinket.isBaconPool { Circle().fill(FS.win).frame(width: 6, height: 6).help("Current pool") }
            }
            HStack(spacing: 5) {
                Text(trinket.slot).font(FSFont.ui(10, weight: .semibold)).foregroundStyle(FS.background).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(trinket.slot == "Lesser" ? Color(hex: 0xb27bd1) : FS.accent, in: Capsule())
                if let cost = trinket.cost { Text("Cost \(cost)").font(FSFont.ui(10)).foregroundStyle(FS.textDim) }
                Spacer()
            }
            Text(refPlainText(trinket.text)).font(FSFont.ui(11)).foregroundStyle(FS.text).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(10).frame(maxWidth: .infinity, minHeight: 114, alignment: .topLeading)
        .background(FS.surface.opacity(0.38))
        .overlay(Rectangle().stroke(trinket.isBaconPool ? FS.lineStrong : FS.line.opacity(0.5), lineWidth: 1))
    }
}

struct ReferenceMinionLibraryView: View {
    @EnvironmentObject private var backend: ReferenceLibraryBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if backend.data == nil {
                ProgressView("Loading Battlegrounds minions…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 8) {
                    Text("Battlegrounds Minions").font(FSFont.ui(20, weight: .medium)).foregroundStyle(FS.accent)
                    Text(verbatim: "\(backend.filteredMinions.count) of \(backend.minions.count)").font(FSFont.ui(13)).foregroundStyle(FS.textDim)
                    Spacer()
                    FSFilterMenu(selection: $backend.minionTier, options: backend.minionTierOptions, width: 110)
                    FSFilterMenu(selection: $backend.minionTribe, options: backend.minionTribeOptions, width: 140)
                    FSFilterMenu(selection: $backend.minionPool, options: backend.minionPools, width: 165)
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(FS.accent)
                        TextField("Search minions...", text: $backend.minionQuery).textFieldStyle(.plain).font(FSFont.ui(13)).foregroundStyle(FS.textBright)
                    }.padding(.horizontal, 8).frame(width: 180, height: 30)
                        .background(Color.white.opacity(0.08)).overlay(Rectangle().stroke(Color(hex: 0x841063), lineWidth: 1))
                }
.zIndex(100)
                Text("TYPE Minion · techLevel tier 1–7 · current pool isBaconPool 453 · all tiered minions 1913").font(FSFont.ui(11)).foregroundStyle(FS.textDim)
                FSPageScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(backend.filteredMinions) { minion in minionTile(minion) }
                    }
                    if backend.filteredMinions.isEmpty { Text("No minions match these filters.").foregroundStyle(FS.textDim).padding(.top, 40) }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 2)
        .task { await backend.loadIfNeeded() }
    }

    private func minionTile(_ minion: RefMinion) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 6) {
                Text(verbatim: "\(minion.tier)").font(FSFont.ui(14, weight: .bold)).foregroundStyle(FS.background)
                    .frame(width: 25, height: 25).background(FS.accent, in: Circle())
                Text(minion.name).font(FSFont.ui(14, weight: .semibold)).foregroundStyle(FS.accent).lineLimit(2)
                Spacer(minLength: 0)
            }
            HStack(spacing: 4) {
                Text((minion.races ?? []).map(refTribeLabel).joined(separator: ", ")).font(FSFont.ui(10)).foregroundStyle(FS.textDim)
                Spacer()
                Text(verbatim: "\(minion.attack) / \(minion.health)").font(FSFont.ui(12, weight: .bold)).foregroundStyle(FS.textBright).monospacedDigit()
            }
            Text(refPlainText(minion.text)).font(FSFont.ui(11)).foregroundStyle(FS.text).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(9).frame(maxWidth: .infinity, minHeight: 98, alignment: .topLeading)
        .background(FS.surface.opacity(0.38))
        .overlay(Rectangle().stroke(minion.isBaconPool ? FS.lineStrong : FS.line.opacity(0.5), lineWidth: 1))
    }
}
