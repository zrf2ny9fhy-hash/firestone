import SwiftUI

@MainActor final class CloudHistory: ObservableObject {
    static let shared = CloudHistory()
    @Published var rows = [CloudRow]()
    @Published var text = "尚未读取云端战绩"
    @Published var busy = false
    @Published var connected = false
    @Published var automatic = UserDefaults.standard.object(forKey:"cloudHistoryAuto") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic,forKey:"cloudHistoryAuto") }
    }
    private var timer:Task<Void,Never>?
    private var window:NSWindow?
    func start() {
        guard timer == nil else { return }
        connected = (try? CloudConnection.load()) != nil
        timer = Task {
            while !Task.isCancelled {
                if connected && automatic { await update(upload:true) }
                do { try await Task.sleep(for:.seconds(300)) } catch { return }
            }
        }
    }
    func show(_ lib:ReferenceLibraryBackend) {
        if window == nil {
            let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:820,height:580),
                styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            panel.title = "Firestone · Cloudflare 云端战绩"
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView:CloudHistoryView(model:self).environmentObject(lib).preferredColorScheme(.dark))
            panel.center()
            window = panel
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        if connected { Task { await update(upload:false) } }
    }
    private func failure(_ error:Error) {
        text = (error as? CloudFailure)?.rawValue ?? "连接中断或格式不兼容，已保留本机数据。请稍后重试。"
    }
    func bind(endpoint:String,token:String) async {
        guard !busy else { return }
        busy = true
        do {
            let link = CloudConnection(endpoint:endpoint,token:token)
            let list = try await CloudAPI(connection:link).list()
            try link.save()
            rows = list
            connected = true
            text = "已连接 · 云端 \(list.count) 条"
        } catch { failure(error) }
        busy = false
    }
    func update(upload:Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        text = upload ? "正在核对本机和云端…" : "正在读取云端…"
        do {
            let api = CloudAPI(connection:try CloudConnection.load())
            let stamp = Date().formatted(date:.omitted,time:.standard)
            if upload {
                let result = try await api.sync()
                rows = result.rows
                text = "\(stamp) · 云端 \(rows.count) 条 · 本次上传 \(result.changed) 条"
                if result.conflicts > 0 { text += " · \(result.conflicts) 条版本不同，保留两端原值" }
            } else {
                rows = try await api.list()
                text = "\(stamp) · 已从云端读取 \(rows.count) 条"
            }
        } catch { failure(error) }
    }
    func get(_ row:CloudRow) async -> Data? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let data = try await CloudAPI(connection:CloudConnection.load()).retrieve(row)
            text = "已从云端读取并校验"
            return data
        } catch { failure(error); return nil }
    }
}

private struct CloudHistoryView: View {
    @ObservedObject var model:CloudHistory
    @EnvironmentObject var lib:ReferenceLibraryBackend
    @State private var kind = ""
    @State private var query = ""
    @State private var replay:BGGame?
    @State private var config = false
    @State private var endpoint = ""
    @State private var token = ""
    private func name(_ row:CloudRow) -> String {
        row.kind == "bg" ? lib.bgName(row.label) : row.label
    }
    private func displayKind(_ row:CloudRow) -> String {
        row.kind == "constructed" && row.detail.hasPrefix("乱斗 · ") ? "brawl" : row.kind
    }
    private func category(_ k:String) -> String {
        ["bg":"酒馆战棋","constructed":"构筑","arena":"竞技场","brawl":"乱斗"][k] ?? "全部"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Image(systemName:"icloud").foregroundStyle(FS.accent)
                Text("云端战绩").font(.title2.bold())
                Spacer()
                if model.connected {
                    Toggle("每 5 分钟同步",isOn:$model.automatic).toggleStyle(.switch).controlSize(.small)
                    Button("读取云端") { Task { await model.update(upload:false) } }
                    Button("立即同步") { Task { await model.update(upload:true) } }.buttonStyle(.borderedProminent)
                }
                Button("连接设置") {
                    endpoint = (try? CloudConnection.load().endpoint) ?? ""
                    token = ""
                    config.toggle()
                }
            }.disabled(model.busy)
            if config {
                VStack(alignment:.leading,spacing:8) {
                    Text("仅连接自己的 Cloudflare 服务。验证成功后，凭据将保存在本机钥匙串。")
                    TextField("https://你的服务地址",text:$endpoint)
                    SecureField("客户端同步令牌",text:$token)
                    Button("验证并保存") {
                        Task {
                            await model.bind(endpoint:endpoint.trimmingCharacters(in:.whitespacesAndNewlines),
                                token:token.trimmingCharacters(in:.whitespacesAndNewlines))
                            token = ""
                            if model.text.hasPrefix("已连接") { config = false }
                        }
                    }.disabled(model.busy || token.isEmpty)
                }.textFieldStyle(.roundedBorder)
            }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.text).foregroundStyle(FS.accent)
                Spacer()
                Text("Cloudflare D1").foregroundStyle(.secondary)
            }
            HStack {
                Picker("",selection:$kind) {
                    ForEach(["","bg","constructed","arena","brawl"],id:\.self) { k in Text(category(k)).tag(k) }
                }.labelsHidden().pickerStyle(.segmented)
                TextField("搜索英雄、套牌或结果",text:$query).textFieldStyle(.roundedBorder).frame(width:220)
            }
            let list = model.rows.filter { row in
                (kind.isEmpty || kind == displayKind(row)) && (query.isEmpty ||
                    (name(row)+" "+row.detail).localizedCaseInsensitiveContains(query))
            }
            ScrollView {
                LazyVStack(spacing:4) {
                    if list.isEmpty { Text(model.connected ? "暂无匹配的云端战绩" : "请先连接 Cloudflare").foregroundStyle(.secondary).padding(40) }
                    ForEach(list) { row in
                        HStack(spacing:14) {
                            if row.kind == "bg" { BGPortrait(hero:row.label,width:36) }
                            else { Image(systemName:row.kind == "arena" ? "trophy" : "rectangle.stack").frame(width:36) }
                            VStack(alignment:.leading,spacing:4) {
                                Text(name(row)).font(.headline).lineLimit(1)
                                Text(category(displayKind(row))+" · "+row.date.formatted(date:.numeric,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                            }.frame(width:195,alignment:.leading)
                            Text(row.detail).lineLimit(2)
                            Spacer()
                            if row.kind == "bg" {
                                Button("回放") { Task { await open(row) } }
                            }
                            Button("导出") { Task { await export(row) } }
                        }.padding(10).background(Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:7))
                    }
                }.disabled(model.busy)
            }
            Text("共 \(list.count) 条 · 上传已结算战棋、构筑实战和有比赛的竞技场轮次。读取与导出不会改写本机历史。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(minWidth:750,minHeight:470).background(FS.background)
            .sheet(item:$replay) { BGReplay(game:$0).environmentObject(lib) }
    }
    private func open(_ row:CloudRow) async {
        guard let data = await model.get(row) else { return }
        guard let game = try? JSONDecoder().decode(BGGame.self,from:data), !game.rounds.isEmpty else {
            model.text = "这局没有可回放的回合，仍可导出记录"
            return
        }
        replay = game
    }
    private func export(_ row:CloudRow) async {
        guard let data = await model.get(row) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Firestone-\(row.kind)-\(row.played).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data.write(to:url,options:.atomic); model.text = "已导出 "+url.lastPathComponent }
        catch { model.text = "无法写入所选位置" }
    }
}
