#if DEBUG
import SwiftUI
import AVKit
import UniformTypeIdentifiers

enum TrainingRoom {
    static func url(_ input: String, huya: Bool) -> URL? {
        let raw = input.trimmingCharacters(in:.whitespacesAndNewlines)
        let domain = huya ? "huya.com" : "douyu.com"
        let room: String
        if let u = URL(string:raw), u.scheme?.lowercased() == "https",
           let host = u.host?.lowercased(), [domain,"www."+domain].contains(host),
           u.user == nil, u.password == nil, u.port == nil {
            room = u.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
        } else { room = raw }
        guard room.range(of:"^[a-zA-Z0-9_-]{1,64}$",options:.regularExpression) != nil else { return nil }
        return URL(string:"https://www."+domain+"/"+room)
    }
}

struct AIStreamLab: View {
    @Environment(\.dismiss) private var dismiss
    @State private var huya = false
    @State private var room = ""
    @State private var player: AVPlayer?
    @State private var local: URL?
    @State private var confirmed = false
    @State private var status = "只导入获准训练且已去除个人信息的纯游戏录播。"
    @State private var busy = false

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("主播学习").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.disabled(busy)
            }
            HStack {
                Picker("平台",selection:$huya) {
                    Text("斗鱼").tag(false)
                    Text("虎牙").tag(true)
                }.pickerStyle(.segmented).frame(width:145)
                TextField("房间号或官方直播间链接", text:$room)
                Button("在浏览器观看") {
                    guard let url = TrainingRoom.url(room, huya:huya) else {
                        status = "请核对平台和直播间地址。"
                        return
                    }
                    player?.pause()
                    if !NSWorkspace.shared.open(url) { status = "未能打开浏览器。" }
                }
            }
            Text("官方直播间仅供观看。下方采样只处理本地视频。").foregroundStyle(.secondary)
            Divider()
            HStack {
                Button("打开本地录播", action:pick)
                Text("在动作开始的瞬间暂停，保存此前的三帧供审核。")
            }.disabled(busy)
            if let player { VideoPlayer(player:player).frame(height:365) }
            Toggle("已获准用于训练，画面中没有聊天、账号或人像",isOn:$confirmed)
            Button("保存动作前样本",action:sample).disabled(!confirmed || local == nil || busy)
            Text(status).foregroundStyle(.secondary).lineLimit(3)
        }.padding(24).frame(width:770)
        .onDisappear { player?.pause(); player = nil }
    }

    private func pick() {
        guard !PartnerAccess.inGame else { status = PartnerAccess.paused; return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie]
        guard panel.runModal() == .OK, let url = panel.url, url.isFileURL else { return }
        player?.pause()
        confirmed = false
        local = url
        player = AVPlayer(url:url)
        status = "未保存任何画面。请先确认使用范围。"
    }

    private func sample() {
        guard let player, let local, confirmed, !busy else { return }
        player.pause()
        let time = player.currentTime().seconds
        guard time.isFinite, time > 0.8 else { status = "请至少向后播放 0.8 秒。"; return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "保存待审核样本"
        guard panel.runModal() == .OK, let directory = panel.url else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached(priority:.utility) {
                    try StreamFrameExport.write(local, before:time, to:directory)
                }.value
                status = "已保存三帧和待审核清单。补充主播编号、构建号、合法动作和目标后再训练。"
            } catch { status = "采样失败。请检查是否在对局、视频能否解码及目录写入权限。" }
        }
    }
}
#endif
