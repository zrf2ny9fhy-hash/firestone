import SwiftUI

// Blizzard's expansions and card library pages, with the original collection
// artwork for mini-sets not listed separately in the card library.
enum SetArtwork {
    static let urls:[String:String] = {
        for root in FSResources.roots {
            if let bytes = try? Data(contentsOf:root.appendingPathComponent("SetLogos.json")),
               let entries = try? JSONDecoder().decode([String:String].self,from:bytes) { return entries }
        }
        return [:]
    }()
    static let names = [
        "across_the_timeways":"穿越时间流","alterac_valley":"奥特兰克的决裂","audiopocalypse":"音乐之劫",
        "azeroths_most_wanted":"艾泽拉斯头号通缉","battle_of_the_bands":"传奇音乐节","black_empire":"黑暗帝国的统治",
        "black_temple":"外域的灰烬","boom_inventions":"Dr. Boom’s Incredible Inventions","boomsday":"砰砰计划",
        "brm":"黑石山的火焰","cataclysm":"大地的裂变","caverns_of_time":"时光之穴",
        "core":"核心","dalaran":"暗影崛起","darkmoon_faire":"疯狂的暗月马戏团",
        "darkmoon_races":"暗月竞速赛","day_of_rebirth":"重生之日","deadmines":"死亡矿井",
        "deepholm":"深入深岩之洲","demon_hunter_initiate":"恶魔猎手新兵","dragons":"巨龙降临",
        "echoes_of_the_infinite":"永恒回响","embers_of_the_world_tree":"世界之树的余烬","gangs":"龙争虎斗加基森",
        "gift":"活动","gilneas":"女巫森林","great_dark_beyond":"深暗领域",
        "gvg":"地精大战侏儒","heroes_of_starcraft":"星际英雄传","icecrown":"冰封王座的骑士",
        "into_the_emerald_dream":"漫游翡翠梦境","kara":"卡拉赞之夜","legacy":"怀旧",
        "loe":"探险者协会","lootapalooza":"狗头人与地下城","lost_city_of_ungoro":"安戈洛龟途",
        "maw_and_disorder":"混乱噬渊","naxx":"纳克萨玛斯的诅咒","og":"上古之神的低语",
        "onyxias_lair":"奥妮克希亚的巢穴","path_of_arthas":"阿尔萨斯之路","perils_in_paradise":"胜地历险记",
        "restoration_of_azeroth":"治愈艾泽拉斯","return_of_the_lich_king":"巫妖王的进军","return_to_naxxramas":"重返纳克萨玛斯",
        "revendreth":"纳斯利亚堡的悬案","scholomance":"通灵学园","stormwind":"暴风城下的集结",
        "tgt":"冠军的试炼","the_barrens":"贫瘠之地的锤炼","the_sunken_city":"探寻沉没之城",
        "throne_of_tides":"潮汐王座","titans":"泰坦诸神","traveling_travel_agency":"行旅旅行社",
        "troll":"拉斯塔哈的大乱斗","ulduar":"奥杜尔的陷落","uldum":"奥丹姆奇兵",
        "ungoro":"勇闯安戈洛","violet_hold":"逃离紫罗兰监狱","wailing_caverns":"哀嚎洞穴",
        "whizbangs_workshop":"威兹班的工坊","wild_west":"决战荒芜之地","yod":"迦拉克隆的觉醒"
    ]
    static let directory = FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("FirestoneUIPrototype/set-logos-v1")
    @MainActor static func load(_ id:String) async -> NSImage? {
        guard let raw = urls[id], let url = URL(string:raw), url.scheme == "https" else { return nil }
        let file = directory.appendingPathComponent(id)
        if let image = NSImage(contentsOf:file), image.isValid { return image }
        for _ in 0..<2 {
            if Task.isCancelled { return nil }
            if let (data,response) = try? await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:14)),
               (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000,
               let image = NSImage(data:data), image.isValid {
                try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
                try? data.write(to:file,options:.atomic)
                return image
            }
        }
        return nil
    }
}

struct SetLogo:View {
    let id:String, title:String
    @State private var logo:NSImage?
    var body:some View {
        VStack(spacing:2) {
            if let logo {
                Image(nsImage:logo).renderingMode(SetArtwork.urls[id]?.hasSuffix(".svg") == true ? .template : .original)
                    .resizable().interpolation(.high).scaledToFit().foregroundStyle(FS.accent).frame(width:137,height:79)
                    .shadow(color:.black.opacity(0.5),radius:3,y:2)
            }
            Text(title).font(FSFont.ui(logo == nil ? 15 : 12,weight:.semibold))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        }.frame(width:140,height:101)
        .task(id:id) {
            logo = nil
            let image = await SetArtwork.load(id)
            if !Task.isCancelled { logo = image }
        }
    }
}
