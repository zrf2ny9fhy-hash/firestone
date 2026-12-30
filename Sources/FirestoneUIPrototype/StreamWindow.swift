import SwiftUI
import WebKit
import AppKit
import Combine

enum StreamRoom {
    // Desktop Huya sends bare WKWebView user agents to /updateVersion. Match
    // the local Safari major/minor version only for this site's player.
    private static let safariVersion: String? = {
        guard let version = Bundle(path: "/Applications/Safari.app")?
            .object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return nil }
        let parts = version.split(separator: ".").prefix(2)
        guard parts.count == 2, parts.allSatisfy({ Int($0) != nil }) else { return nil }
        return parts.joined(separator: ".")
    }()

    static func isHuya(_ url: URL) -> Bool {
        guard allowed(url), let host = url.host?.lowercased() else { return false }
        return host == "www.huya.com" || host == "huya.com"
    }

    static func playerAgent(_ url: URL) -> String? {
        guard isHuya(url), let version = safariVersion else { return nil }
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version) Safari/605.1.15"
    }

    static func updatePage(_ url: URL) -> Bool {
        guard isHuya(url) else { return false }
        return url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() == "updateversion"
    }

    static var script: String? {
        FSResources.roots.lazy.compactMap {
            try? String(contentsOf: $0.appendingPathComponent("StreamProbe.js"), encoding: .utf8)
        }.first
    }

    // A page may encode a frame that the native callback subsequently drops.
    // Check the last successful write as well as the player's own timeline.
    static func needsNewBatch(lastWrite: TimeInterval?, now: TimeInterval, cut: Bool) -> Bool {
        guard let lastWrite else { return false }
        return cut || now - lastWrite > 3.5
    }

    static func allowed(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased(),
              ["www.douyu.com","douyu.com","www.huya.com","huya.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else { return false }
        return true
    }
}

// 独立窗口关闭即销毁播放器。登录会话由应用的 WebKit 数据目录持久化。
@MainActor
final class StreamWindow: NSObject, NSWindowDelegate {
    static let shared = StreamWindow()
    private var window: NSWindow?
    private var player: StreamPlayer?
    private var scene: AnyCancellable?

    func show() {
        guard !PartnerAccess.inGame else { return }
        if let window { window.makeKeyAndOrderFront(nil); return }
        guard let script = StreamRoom.script else {
            let alert = NSAlert()
            alert.messageText = "未找到直播检测脚本，请检查应用资源"
            alert.runModal()
            return
        }
        let player = StreamPlayer(script: script)
        let window = NSWindow(contentViewController: NSHostingController(rootView: StreamPanel(player: player)))
        window.title = "Firestone · 直播学习中心（实验版）"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 1150, height: 760))
        window.center()
        self.window = window
        self.player = player
        scene = LiveOverlay.shared.$state.map(\.scene).removeDuplicates().sink { [weak window] value in
            if PartnerAccess.busy(value) { window?.close() }
        }
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        scene = nil
        player?.close()
        player = nil
        window = nil
    }
}

@MainActor
final class StreamPlayer: NSObject, ObservableObject, WKNavigationDelegate {
    let web: WKWebView
    @Published var status = "选择直播间或粘贴链接。需要登录时请在官方页面扫码。"
    @Published var note = ""
    @Published var minimum = 1080
    @Published var count = 0
    @Published var sampling = false
    @Published var ready = false
    @Published private(set) var roomURL: URL?
    @Published private(set) var source: StreamSource?
    private var captureURL: URL?
    private var task: Task<Void, Never>?
    private var directory: URL?
    private var batch = UUID().uuidString
    private var lastWrite: TimeInterval?
    private var generation = 0
    private var selectQuality = false
    private var busy = false

    init(script: String) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(WKUserScript(source: script,
            injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        web.navigationDelegate = self
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func open(_ text: String) {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              StreamRoom.allowed(url), !StreamRoom.updatePage(url), !PartnerAccess.inGame else {
            note = "请输入斗鱼或虎牙官方 HTTPS 直播间链接"
            return
        }
        stop()
        ready = false
        count = 0
        source = nil
        roomURL = url
        note = ""
        web.customUserAgent = StreamRoom.playerAgent(url)
        web.load(URLRequest(url: url, cachePolicy: StreamRoom.isHuya(url) ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy))
    }

    func openExternally() {
        guard let url = roomURL, StreamRoom.allowed(url), !PartnerAccess.inGame else { return }
        guard NSWorkspace.shared.open(url) else { note = "无法打开默认浏览器"; return }
        stop()
        ready = false
        web.stopLoading()
        web.pauseAllMediaPlayback()
        status = "已在浏览器打开原直播间，外部播放不参与采样。"
        note = "点「打开」可返回内嵌播放。"
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        guard !PartnerAccess.inGame, let url = action.request.url, StreamRoom.allowed(url) else {
            stop()
            note = "只允许打开斗鱼或虎牙官方页面"
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        stop()
        ready = false
        count = 0
        source = nil
        selectQuality = false
        status = "正在加载官方页面…"
    }

    // Huya can leave subresources loading long after its main document becomes
    // interactive. Start the existing two-second probe without waiting for them.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let url = webView.url, StreamRoom.allowed(url), !PartnerAccess.inGame else { return }
        source = StreamSource.resolve(url)
        guard StreamRoom.isHuya(url) else { return }
        if StreamRoom.updatePage(url) {
            stop()
            ready = false
            status = "虎牙未识别内嵌播放器，请重试或点「用浏览器打开」"
            return
        }
        ready = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let url = webView.url, StreamRoom.allowed(url), !StreamRoom.isHuya(url), !PartnerAccess.inGame else { return }
        ready = true
        poll()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    private func navigationFailed(_ error: Error) {
        guard (error as? URLError)?.code != .cancelled else { return }
        stop()
        ready = false
        status = error.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        stop()
        ready = false
        status = "播放器已退出，请重新打开直播间"
    }

    func requestQuality() { selectQuality = true; poll() }

    func start() {
        guard ready, !PartnerAccess.inGame, let room = web.url, StreamRoom.allowed(room) else { return }
        let token = generation
        let selected = StreamSource.resolve(room)
        let panel = NSOpenPanel()
        let hint = selected.map { "本批记录房间来源 \($0.id)（\($0.name)），导出时仅附来源编号。" } ?? "未识别房间，需手动核对来源。"
        panel.message = "仅限已获授权的内容。约每 2 秒保存一张 JPEG，最多 30 张，仅保存在所选文件夹。" + hint
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "保存授权视频样本"
        guard panel.runModal() == .OK, let url = panel.url, ready, token == generation,
              room == web.url, !PartnerAccess.inGame else { return }
        generation += 1
        captureURL = room
        source = selected
        batch = UUID().uuidString
        directory = url
        lastWrite = nil
        count = 0
        note = "每约 2 秒保存一帧，最多 30 帧"
        sampling = true
    }

    func stop() {
        // 使在途回调失效，避免切换直播间后写入上一场的画面。
        generation += 1
        sampling = false
        directory = nil
        captureURL = nil
    }

    func close() {
        stop()
        ready = false
        task?.cancel()
        web.navigationDelegate = nil
        web.pauseAllMediaPlayback()
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
    }

    private func poll() {
        guard ready, !busy, !PartnerAccess.inGame else { return }
        busy = true
        let token = generation
        let url = web.url
        if sampling && captureURL != url {
            stop()
            count = 0
            note = "直播间已变化，采样已停止。请核对新房间后再开始。"
        }
        let current = StreamSource.resolve(url)
        if source != current { source = current }
        guard token == generation else { return }
        let threshold = minimum
        let args: [String:Any] = ["capture":sampling, "minimum":threshold, "selectQuality":selectQuality]
        selectQuality = false
        web.callAsyncJavaScript(
            "return globalThis.firestoneProbe?.(capture, minimum, selectQuality) ?? null",
            arguments: args, in: nil, in: .defaultClient
        ) { [weak self] result in
            guard let self else { return }
            self.busy = false
            guard token == self.generation, threshold == self.minimum, !PartnerAccess.inGame else { return }
            guard self.web.url == url, case .success(let raw) = result, let value = raw as? [String:Any] else {
                self.stop()
                self.status = "页面已变化或暂不支持检测，请重新打开直播间"
                return
            }
            self.status = value["status"] as? String ?? "等待播放器"
            if let message = value["note"] as? String { self.note = message }
            if let error = value["error"] as? String { self.stop(); self.note = error; return }
            guard self.sampling, let folder = self.directory,
                  let jpeg = value["jpeg"] as? String, let data = Data(base64Encoded: jpeg) else { return }
            do {
                if StreamRoom.needsNewBatch(lastWrite:self.lastWrite,now:ProcessInfo.processInfo.systemUptime,
                                            cut:value["cut"] as? Bool == true) {
                    batch = UUID().uuidString
                    self.lastWrite = nil
                    note = "画面中断或尺寸变化，已从新批次继续保存。"
                }
                if self.lastWrite == nil {
                    try StreamSamples.writeSource(self.source, batch:batch, folder:folder)
                }
                let name = "firestone-\(batch)-\(String(format: "%02d", self.count + 1)).jpg"
                try data.write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
                self.lastWrite = ProcessInfo.processInfo.systemUptime
                self.count += 1
                if self.count >= 30 { self.stop(); self.note = "本批采样完成" }
            } catch {
                self.stop()
                self.note = error.localizedDescription
            }
        }
    }
}

private struct StreamBrowser: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

private struct StreamPanel: View {
    @ObservedObject var player: StreamPlayer
    @State private var address = ""
    private func open(_ source: StreamSource) {
        address = source.address
        player.open(source.address)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Menu("主播目录") {
                    ForEach([StreamSource.Platform.douyu,.huya],id:\.rawValue) { platform in
                        Section(platform.rawValue) {
                            ForEach(StreamSource.all.filter { $0.platform == platform && !$0.event }) { item in
                                Button(item.name) { open(item) }
                            }
                        }
                    }
                    Section("赛事") {
                        ForEach(StreamSource.all.filter(\.event)) { item in
                            Button(item.name) { open(item) }
                        }
                    }
                }.fixedSize()
                ForEach(StreamSource.quick) { item in
                    Button(item.title) { open(item) }
                }
                TextField("粘贴直播间 HTTPS 链接", text: $address)
                    .onSubmit { player.open(address) }
                Button("打开") { player.open(address) }
                Button("尝试最高画质") { player.requestQuality() }.disabled(!player.ready)
            }
            HStack {
                Text(player.source.map { $0.title + " · " + $0.id } ?? player.web.url?.host ?? "请在官方页面登录或退出账号")
                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
                Spacer()
                if player.roomURL != nil {
                    Button("用浏览器打开") { player.openExternally() }
                        .controlSize(.small).help("使用默认浏览器打开原直播间，不采样外部画面")
                }
            }
            ZStack {
                StreamBrowser(web: player.web)
                if player.roomURL == nil { StreamDirectory(open:open) }
            }
            HStack {
                Text(player.status).monospacedDigit()
                Spacer()
                Picker("采样下限", selection: $player.minimum) {
                    Text("720p").tag(720)
                    Text("1080p").tag(1080)
                }.frame(width: 165)
                Text("\(player.count)/30")
                Button(player.sampling ? "停止采样" : "采样到文件夹…") {
                    if player.sampling { player.stop(); player.note = "已停止" }
                    else { player.start() }
                }.disabled(!player.ready && !player.sampling)
            }
            Text("仅采集已获授权的内容。静音限主页面视频。样本仅保存在本机，需另行审核和训练。 " + player.note)
                .font(.caption).foregroundColor(.secondary)
        }.padding().frame(minWidth: 880, minHeight: 580)
    }
}
