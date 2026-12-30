import SwiftUI

/// Stable codes identify the room, never the viewer. Do not recycle IDs when
/// retiring a room. Selection alone does not grant sampling or training rights.
struct StreamSource: Identifiable, Equatable {
    enum Platform: String { case douyu = "斗鱼", huya = "虎牙" }
    let id: String
    let name: String
    let platform: Platform
    let room: String
    private let aliases: [String]
    var event: Bool { id.hasPrefix("E") }
    var title: String { platform.rawValue + " · " + name }
    var address: String {
        (platform == .huya ? "https://www.huya.com/" : "https://www.douyu.com/") + room
    }

    private init(_ code: String, _ name: String, _ platform: Platform, _ room: String, _ aliases: [String] = []) {
        id = code
        self.name = name
        self.platform = platform
        self.room = room
        self.aliases = aliases
    }

    static let quick = [StreamSource("S01", "墨衣", .douyu, "8834570"),
                        StreamSource("S02", "郭枫荷", .huya, "139473")]
    static let all = quick + [
        StreamSource("S03", "衣锦夜行", .douyu, "48699"),
        StreamSource("S04", "里子的游戏盒", .douyu, "287514"),
        StreamSource("S05", "赤小兔", .douyu, "566837"),
        StreamSource("S06", "BlkDuck", .douyu, "12892117"),
        StreamSource("S07", "Seven色狼", .douyu, "10674353"),
        StreamSource("S08", "安德罗妮", .huya, "528300", ["a16789"]),
        StreamSource("S09", "Kimmy", .huya, "109810", ["clkimmy"]),
        StreamSource("S10", "瓦莉拉", .huya, "100270"),
        StreamSource("S11", "太极剑", .huya, "455315"),
        StreamSource("S12", "小孩无敌", .huya, "24572223"),
        StreamSource("S13", "幻林", .huya, "820351"),
        StreamSource("E01", "大安庄园全球战棋邀请赛", .huya, "660165", ["hyls1"])
    ]

    static func resolve(_ url: URL?) -> StreamSource? {
        guard let url, StreamRoom.allowed(url),
              let path = URLComponents(url:url,resolvingAgainstBaseURL:false)?.percentEncodedPath else { return nil }
        let platform: Platform = StreamRoom.isHuya(url) ? .huya : .douyu
        return all.first { source in
            source.platform == platform && ([source.room] + source.aliases).contains { key in
                path == "/" + key || path == "/" + key + "/"
            }
        }
    }

    static func matching(_ query: String) -> [StreamSource] {
        let term = query.trimmingCharacters(in:.whitespacesAndNewlines)
        if term.isEmpty { return all }
        return all.filter {
            let words = $0.title + " " + $0.room + ($0.event ? " 赛事" : " 主播")
                + ($0.id == "S02" ? " 郭凤荷" : "")
            return words.localizedCaseInsensitiveContains(term)
        }
    }
}

/// This view is static. Only the selected room ever gets a web view request.
struct StreamDirectory: View {
    let open: (StreamSource) -> Void
    @State private var query = ""

    var body: some View {
        let matches = StreamSource.matching(query)
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    VStack(alignment:.leading,spacing:5) {
                        Text("酒馆战棋 · 直播学习").font(FSFont.ui(22,weight:.bold))
                        Text("选择一个房间查看官方页面。开播状态和当前模式以直播间为准。")
                            .foregroundStyle(FS.text)
                    }
                    Spacer()
                    TextField("搜索主播、平台或房间号",text:$query)
                        .textFieldStyle(.roundedBorder).frame(width:212)
                        .onSubmit { if matches.count == 1 { open(matches[0]) } }
                }
                if matches.isEmpty {
                    Text("未找到该房间。也可以在上方粘贴斗鱼或虎牙直播间链接。").foregroundStyle(FS.text)
                }
                section("斗鱼", matches.filter { !$0.event && $0.platform == .douyu })
                section("虎牙", matches.filter { !$0.event && $0.platform == .huya })
                section("赛事", matches.filter(\.event))
                Text("学习前先核对单人战棋、版本和选手视角。赛事切镜与精选片段需单独审核。")
                    .font(.callout).foregroundStyle(FS.text)
            }.padding(24)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .foregroundStyle(FS.textBright).background(FS.background).environment(\.colorScheme,.dark)
    }

    @ViewBuilder private func section(_ title: String,_ rooms: [StreamSource]) -> some View {
        if !rooms.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                Text(title + "  ·  " + String(rooms.count)).foregroundStyle(FS.accent).font(.headline)
                let columns = rooms.first?.event == true ? 2 : 4
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:columns),spacing:9) {
                    ForEach(rooms) { item in
                        Button { open(item) } label: {
                            HStack {
                                VStack(alignment:.leading,spacing:3) {
                                    Text(item.name).font(.headline).lineLimit(1)
                                    Text(item.platform.rawValue + "  " + item.room)
                                        .font(.caption).foregroundStyle(FS.text)
                                }
                                Spacer()
                                Image(systemName:item.event ? "trophy" : "play.circle").foregroundStyle(FS.accent)
                            }.padding(.horizontal,14).frame(maxWidth:.infinity,minHeight:58)
                                .background(FS.surface,in:RoundedRectangle(cornerRadius:9))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).help("打开" + item.title)
                    }
                }
            }
        }
    }
}
