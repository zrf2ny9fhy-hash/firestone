import SwiftUI
import WebKit
import AppKit

// 独立窗口关闭即销毁播放器。登录会话由应用的 WebKit 数据目录持久化。
@MainActor
final class StreamWindow: NSObject, NSWindowDelegate {
    static let shared = StreamWindow()
    private var window: NSWindow?
    private var player: StreamPlayer?

    func show() {
        if let window { window.makeKeyAndOrderFront(nil); return }
        guard let url = Bundle.module.url(forResource: "StreamProbe", withExtension: "js", subdirectory: "Resources"),
              let script = try? String(contentsOf: url, encoding: .utf8) else {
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
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        player?.close()
        player = nil
        window = nil
    }
}

@MainActor
final class StreamPlayer: NSObject, ObservableObject, WKNavigationDelegate {
    let web: WKWebView
    @Published var status = "选择平台后在官方页面扫码登录，点击播放"
    @Published var note = ""
    @Published var minimum = 1080
    @Published var count = 0
    @Published var sampling = false
    @Published var ready = false
    private var task: Task<Void, Never>?
    private var directory: URL?
    private var batch = UUID().uuidString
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
              url.scheme == "https", let host = url.host?.lowercased(),
              ["www.douyu.com","douyu.com","www.huya.com","huya.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else {
            note = "请输入斗鱼或虎牙官方 HTTPS 直播间链接"
            return
        }
        stop()
        ready = false
        note = ""
        web.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        stop()
        ready = false
        selectQuality = false
        status = "正在加载官方页面…"
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        poll()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        stop()
        status = error.localizedDescription
    }

    func requestQuality() { selectQuality = true; poll() }

    func start() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "保存授权视频样本"
        guard panel.runModal() == .OK, let url = panel.url, ready else { return }
        generation += 1
        batch = UUID().uuidString
        directory = url
        count = 0
        note = "每约 2 秒保存一帧，最多 30 帧"
        sampling = true
    }

    func stop() {
        // 使在途回调失效，避免切换直播间后写入上一场的画面。
        generation += 1
        sampling = false
        directory = nil
    }

    func close() {
        stop()
        task?.cancel()
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
    }

    private func poll() {
        guard ready, !busy else { return }
        busy = true
        let token = generation
        let url = web.url
        let threshold = minimum
        let args: [String:Any] = ["capture":sampling, "minimum":threshold, "selectQuality":selectQuality]
        selectQuality = false
        web.callAsyncJavaScript(
            "return globalThis.firestoneProbe?.(capture, minimum, selectQuality) ?? null",
            arguments: args, in: nil, in: .defaultClient
        ) { [weak self] result in
            guard let self else { return }
            self.busy = false
            guard token == self.generation, threshold == self.minimum else { return }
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
                let name = "firestone-\(batch)-\(String(format: "%02d", self.count + 1)).jpg"
                try data.write(to: folder.appendingPathComponent(name), options: .withoutOverwriting)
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
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("斗鱼") { address = "https://www.douyu.com/10674353"; player.open(address) }
                Button("虎牙") { address = "https://www.huya.com/100270"; player.open(address) }
                TextField("粘贴直播间 HTTPS 链接", text: $address)
                    .onSubmit { player.open(address) }
                Button("打开") { player.open(address) }
                Button("尝试最高画质") { player.requestQuality() }.disabled(!player.ready)
            }
            Text(player.web.url?.host ?? "请在官方页面登录或退出账号")
                .font(.caption).foregroundColor(.secondary).lineLimit(1)
            StreamBrowser(web: player.web)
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
            Text("仅采集已获授权的内容。静音检测限主页面视频，样本仅保存在本机。 " + player.note)
                .font(.caption).foregroundColor(.secondary)
        }.padding().frame(minWidth: 880, minHeight: 580)
    }
}
