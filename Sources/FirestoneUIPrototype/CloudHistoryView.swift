import SwiftUI
import Network
import Combine

@MainActor final class CloudHistory: ObservableObject {
    static let shared = CloudHistory()
    @Published var rows = [CloudRow]()
    @Published var text = "尚未读取云端战绩"
    @Published var busy = false
    @Published var connected = false
    @Published var automatic = UserDefaults.standard.object(forKey:"cloudHistoryAuto") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic,forKey:"cloudHistoryAuto") }
    }
    @Published private(set) var player:PlayerSession?
    @Published private var accountAuto = false
    @Published var offerUpload = false
    private func suggestUpload(_ value:PlayerSession) {
        offerUpload = value.shouldOfferUpload(owner:owner,automatic:autoSync)
    }
    private let binding = AccountBinding()
    private let monitor = NWPathMonitor()
    private var changes:AnyCancellable?
    private var plan = CloudUploadPlan()
    private let offlineMessage = "当前离线 · 战绩保存在本机，恢复联网后自动上传"
    private let pausedKey = "cloud.v2.legacyPaused"
    private let autoKey = "cloud.v2.automaticOwner"
    var owner:String? { binding.owner }
    var canUpload:Bool {
        guard let player else { return connected }
        return !player.expired && player.code == nil && owner == player.id
    }
    var autoSync:Bool {
        get { canUpload && (player == nil ? automatic : accountAuto) }
        set {
            guard canUpload else { return }
            if let player {
                accountAuto = newValue
                UserDefaults.standard.set(newValue ? player.id : nil,forKey:autoKey)
            } else { automatic = newValue }
            if newValue {
                plan.changed()
                if plan.online == false { text = offlineMessage }
            } else { text = "已暂停自动上传，战绩保存在本机" }
        }
    }
    private func currentAPI() throws -> CloudAPI {
        guard connected else { throw CloudFailure.unbound }
        if let player {
            guard !player.expired else { throw CloudFailure.login }
            return player.api
        }
        return CloudAPI(connection:try CloudConnection.load())
    }
    private func resetWindow() {
        offerUpload = false
        window?.close()
        window?.contentView = nil
        window = nil
        rows = []
    }
    private func activate(_ value:PlayerSession) {
        resetWindow()
        UserDefaults.standard.set(true,forKey:pausedKey)
        player = value
        connected = true
        accountAuto = UserDefaults.standard.string(forKey:autoKey) == value.id
        text = value.expired ? CloudFailure.login.rawValue : (canUpload ? "已绑定本机战绩" : "个人云端已连接 · 尚未同步")
    }
    func resumeLegacy() {
        guard player == nil, !busy else { return }
        do {
            _ = try CloudConnection.load()
            UserDefaults.standard.set(false,forKey:pausedKey)
            connected = true
            text = "已恢复原有私人备份连接"
        } catch { failure(error) }
    }
    func signIn(register:Bool, input:String) async {
        guard !busy, player == nil else { return }
        busy = true
        defer { busy = false }
        do {
            var value = try await PlayerService.call(PlayerSession.self,register ? "register" : "login",
                [register ? "nickname" : "code":input.trimmingCharacters(in:.whitespacesAndNewlines)])
            value.offerAfterSaving = register
            activate(value)
            try value.store()
            if !register { suggestUpload(value) }
        } catch { failure(error) }
    }
    func savedCode() {
        guard var value = player, !busy else { return }
        let registered = value.offerAfterSaving == true
        value.code = nil
        value.offerAfterSaving = nil
        do {
            try value.store()
            player = value
            text = "登录码已确认"
            if registered { suggestUpload(value) }
        } catch { failure(error) }
    }
    func rotate(_ code:String) async {
        guard var value = player, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let replacement = try value.pendingRotation ?? PlayerSession.replacement()
            value.pendingRotation = replacement
            try value.store()
            player = value
            let result = try await PlayerService.call(PlayerService.Replacement.self,"rotate",["code":code,"replacement":replacement],value)
            guard result.code == replacement else { throw CloudFailure.invalid }
            value.pendingRotation = nil
            value.code = result.code
            player = value
            try value.store()
            text = "已更换登录码，其他设备已退出"
        } catch CloudFailure.login {
            value.pendingRotation = nil
            player = value
            try? value.store()
            failure(CloudFailure.login)
        } catch { failure(error) }
    }
    func signOut(deleteCode:String? = nil) async {
        guard let value = player, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if let deleteCode {
                let receipt = try await PlayerService.call(PlayerService.Receipt.self,"delete",["code":deleteCode],value)
                guard receipt.ok else { throw CloudFailure.service }
                binding.release(value.id)
            }
            if PlayerService.videoAvailable { VideoBackup.shared.pause(value) }
            try PlayerSession.clear()
            resetWindow()
            connected = false
            accountAuto = false
            UserDefaults.standard.removeObject(forKey:autoKey)
            player = nil
            text = deleteCode == nil ? "本机已退出，战绩保留在本机" : "已删除个人云端账号，本机战绩已保留"
            if deleteCode == nil && !value.expired {
                do { _ = try await PlayerService.call(PlayerService.Receipt.self,"logout",[:],value) }
                catch { text = "本机已退出，无法确认云端会话已撤销，最迟 90 天后失效" }
            }
        } catch { failure(error) }
    }
    func connectHistory(restore:Bool) async {
        guard !busy, let player, !player.expired, player.code == nil else { return }
        do { try binding.claim(player.id) } catch { failure(error); return }
        if !restore {
            autoSync = true
            await update(upload:true)
            return
        }
        busy = true
        var inserted = 0
        defer {
            if inserted > 0 { LocalHistory.shared.reload() }
            busy = false
        }
        do {
            text = "正在核对缺失的战绩…"
            let api = player.api
            rows = try await api.list()
            let existing = Set(try CloudLocal.collect().map(\.id))
            for row in rows where !existing.contains(row.id) {
                let data = try await api.retrieve(row)
                if try CloudRestore.insert(row,data) { inserted += 1 }
                text = "已补回 \(inserted) 条…"
            }
            text = "已从个人云端补回 \(inserted) 条，已有记录未改动"
        } catch {
            failure(error)
            text = "已补回 \(inserted) 条 · " + text
        }
    }
    private var timer:Task<Void,Never>?
    private var window:NSWindow?
    func start() {
        guard timer == nil else { return }
        do {
            if let value = try PlayerSession.load() { activate(value) }
            else if !UserDefaults.standard.bool(forKey:pausedKey) {
                connected = (try? CloudConnection.load()) != nil
            }
        } catch { failure(error) }
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.plan.network(available)
                AnalyticsSharing.shared.plan.network(available)
                AnalyticsSharing.training.plan.network(available)
                if !available && self.autoSync { self.text = self.offlineMessage }
            }
        }
        monitor.start(queue:DispatchQueue(label:"firestone.sync.connectivity"))
        changes = Publishers.Merge3(
            LocalHistory.shared.$games.dropFirst().map { _ in () },
            BGStore.shared.$games.map { $0.filter { $0.ended && $0.hasResult } }.removeDuplicates().dropFirst().map { _ in () },
            ArenaStore.shared.$book.map { $0.runs.map { $0.games.count } }.removeDuplicates().dropFirst().map { _ in () })
            .debounce(for:.seconds(1),scheduler:RunLoop.main)
            .sink { [weak self] in
                self?.plan.changed()
                AnalyticsSharing.shared.plan.changed()
                AnalyticsSharing.training.plan.changed()
            }
        timer = Task {
            while !Task.isCancelled {
                for service in [AnalyticsSharing.shared, AnalyticsSharing.training] {
                    if service.plan.ready(enabled:service.enabled,busy:service.busy) { service.send() }
                }
                if plan.online == true { VideoBackup.shared.check(self) }
                if plan.ready(enabled:autoSync,busy:busy) { await update(upload:true) }
                do { try await Task.sleep(for:.seconds(2)) } catch { return }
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
        guard !busy, player == nil else { return }
        busy = true
        do {
            let link = CloudConnection(endpoint:endpoint,token:token)
            let list = try await CloudAPI(connection:link).list()
            try link.save()
            UserDefaults.standard.set(false,forKey:pausedKey)
            rows = list
            connected = true
            text = "已连接 · 云端 \(list.count) 条"
        } catch { failure(error) }
        busy = false
    }
    func update(upload:Bool) async {
        guard !busy, !upload || canUpload else { return }
        if upload && plan.online == false && autoSync { text = offlineMessage; return }
        if upload { plan.begin() }
        busy = true
        defer { busy = false }
        text = upload ? "正在核对本机和云端…" : "正在读取云端…"
        do {
            let api = try currentAPI()
            let stamp = Date().formatted(date:.omitted,time:.standard)
            if upload {
                let result = try await api.sync()
                plan.finish(success:true)
                rows = result.rows
                text = "\(stamp) · 云端 \(rows.count) 条 · 本次上传 \(result.changed) 条"
                if result.conflicts > 0 { text += " · \(result.conflicts) 条版本不同，保留两端原值" }
            } else {
                rows = try await api.list()
                text = "\(stamp) · 已从云端读取 \(rows.count) 条"
            }
        } catch {
            failure(error)
            if upload {
                plan.finish(success:false)
                if autoSync {
                    if let problem = error as? CloudFailure, [.login,.auth].contains(problem) {
                        autoSync = false
                        failure(problem)
                    } else {
                        text = plan.online == false ? offlineMessage : "本机战绩已保留，将自动重试 · " + text
                    }
                }
            }
        }
    }
    func get(_ row:CloudRow) async -> Data? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let data = try await currentAPI().retrieve(row)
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
    @State private var localReplay:LocalGame?
    @State private var draftReplay:DraftRun?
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
                    Toggle("自动上传",isOn:$model.autoSync).toggleStyle(.switch).controlSize(.small).disabled(!model.canUpload)
                    Button("读取云端") { Task { await model.update(upload:false) } }
                    Button("立即同步") { Task { await model.update(upload:true) } }.buttonStyle(.borderedProminent).disabled(!model.canUpload)
                }
                if model.player == nil { Button("连接设置") {
                    endpoint = (try? CloudConnection.load().endpoint) ?? ""
                    token = ""
                    config.toggle()
                } }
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
                            Button("回放") { Task { await open(row) } }
                            Button("导出") { Task { await export(row) } }
                        }.padding(10).background(Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:7))
                    }
                }.disabled(model.busy)
            }
            Text("共 \(list.count) 条 · 上传已结算战棋、构筑实战和有比赛的竞技场轮次。读取与导出不会改写本机历史。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(minWidth:750,minHeight:470).background(FS.background)
            .sheet(item:$replay) { BGReplay(game:$0).environmentObject(lib) }
            .sheet(item:$localReplay) { game in
                VStack {
                    ScrollView { LocalReplayView(game:game) }
                    Button("关闭") { localReplay = nil }.keyboardShortcut(.cancelAction)
                }.padding().frame(width:750,height:560).background(FS.background)
            }
            .sheet(item:$draftReplay) { run in
                VStack {
                    ScrollView { ArenaPlayback(run:run) }
                    Button("关闭") { draftReplay = nil }.keyboardShortcut(.cancelAction)
                }.padding().frame(width:750,height:560).background(FS.background)
            }
    }
    private func open(_ row:CloudRow) async {
        guard let data = await model.get(row) else { return }
        if row.kind == "constructed", let g = try? JSONDecoder().decode(LocalGame.self,from:data) {
            localReplay = g
            return
        }
        if row.kind == "arena", let run = try? JSONDecoder().decode(DraftRun.self,from:data) {
            draftReplay = run
            return
        }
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
