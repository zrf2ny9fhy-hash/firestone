import AVKit
import ScreenCaptureKit
import SwiftUI

// A single-window filter is mandatory. There is deliberately no display fallback.
final class WindowMovie:NSObject,SCStreamOutput,SCStreamDelegate {
    let queue = DispatchQueue(label:"firestone.video.frames",qos:.utility)
    let url:URL
    private let writer:AVAssetWriter
    private let input:AVAssetWriterInput
    private let adaptor:AVAssetWriterInputPixelBufferAdaptor
    private var started = false
    private var closing = false
    private var stream:SCStream?
    var interrupted:(()->Void)?
    init(url:URL,width:Int,height:Int) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL:url,fileType:.mp4)
        writer.movieFragmentInterval = CMTime(seconds:5,preferredTimescale:600)
        input = AVAssetWriterInput(mediaType:.video,outputSettings:[
            AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:width,AVVideoHeightKey:height,
            AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:1600000,AVVideoMaxKeyFrameIntervalKey:30]])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:nil)
        guard writer.canAdd(input) else { throw CloudFailure.local }
        writer.add(input)
        guard writer.startWriting() else { throw CloudFailure.local }
    }
    func start(_ window:SCWindow,width:Int,height:Int) async throws {
        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.queueDepth = 4
        config.minimumFrameInterval = CMTime(value:1,timescale:15)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true
        config.capturesAudio = false
        let capture = SCStream(filter:SCContentFilter(desktopIndependentWindow:window),configuration:config,delegate:self)
        try capture.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
        stream = capture
        try await capture.startCapture()
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) { interrupted?() }
    func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .screen, sample.isValid,
            let info = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
            let status = info.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
            let buffer = sample.imageBuffer else { return }
        append(buffer,at:sample.presentationTimeStamp)
    }
    func append(_ frame:CVPixelBuffer,at time:CMTime) {
        guard !closing, writer.status == .writing,input.isReadyForMoreMediaData else { return }
        if !started { writer.startSession(atSourceTime:time); started = true }
        if !adaptor.append(frame,withPresentationTime:time), writer.status == .failed { interrupted?() }
    }
    func finish() async -> Bool {
        if let stream { try? await stream.stopCapture() }
        stream = nil
        return await withCheckedContinuation { continuation in
            queue.async { [self] in
                closing = true
                guard started, writer.status == .writing else {
                    if writer.status == .writing { writer.cancelWriting() }
                    continuation.resume(returning:false)
                    return
                }
                input.markAsFinished()
                writer.finishWriting { [self] in continuation.resume(returning:writer.status == .completed) }
            }
        }
    }
}

@MainActor final class MatchRecording:ObservableObject {
    static let shared = MatchRecording()
    static let folder = ReferenceLibraryCache.directoryURL.appendingPathComponent("MatchVideos",isDirectory:true)
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey:"video.window.v1")
    @Published private(set) var recording = false
    @Published private(set) var message = ""
    @Published private(set) var files = [URL]()
    private var active:WindowMovie?
    private var activeID:String?
    private var attempted:String?
    private var busy = false
    private var checked = Date.distantPast
    private var indicator:NSStatusItem?
    func refresh() {
        let items = (try? FileManager.default.contentsOfDirectory(at:Self.folder,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:.skipsHiddenFiles)) ?? []
        files = items.filter { file in
            let values = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
            return file.pathExtension=="mp4" && values?.isRegularFile==true && values?.isSymbolicLink != true
        }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    func set(_ value:Bool) {
        if value && !CGPreflightScreenCaptureAccess() {
            DeckSelectOCR.requestPermissionIfNeeded()
            guard CGPreflightScreenCaptureAccess() else {
                message = "请在系统设置中允许 Firestone 录屏，必要时重启应用再开启。"
                return
            }
        }
        enabled = value
        UserDefaults.standard.set(value,forKey:"video.window.v1")
        attempted = nil
        message = value ? "等待炉石对局" : "录制已关闭"
        if !value { stop() }
    }
    static func match(_ state:LiveSnapshot) -> (String,String)? {
        guard state.scene=="GAMEPLAY" else { return nil }
        if let g = state.battleground?.game,!g.ended { return ("bg:"+g.id,"战棋") }
        let m = state.match
        guard m.phase == .mulligan || m.phase == .battle, m.isArena || m.constructed || m.isBrawl else { return nil }
        return ((m.isArena ? "arena:":"constructed:")+state.gameKey,m.isArena ? "竞技场" : (m.isBrawl ? "乱斗":"构筑"))
    }
    func observe(_ state:LiveSnapshot) {
        guard enabled,!busy,!SettingsWindow.isDiagnostic else { return }
        let match = Self.match(state)
        if let activeID {
            if activeID != match?.0 { stop(); return }
            if Date().timeIntervalSince(checked)>10 {
                checked = Date()
                if !spaceAvailable() || NSRunningApplication.runningApplications(withBundleIdentifier:"unity.Blizzard Entertainment.Hearthstone").isEmpty {
                    stop()
                }
            }
            return
        }
        guard let (key,mode) = match else { attempted = nil; return }
        guard key != attempted else { return }
        attempted = key
        busy = true
        Task {
            var movie:WindowMovie?
            defer { busy = false }
            do {
                try FileManager.default.createDirectory(at:Self.folder,withIntermediateDirectories:true)
                guard spaceAvailable() else { message = "可用空间不足 2 GB，未开始录像"; return }
                guard CGPreflightScreenCaptureAccess() else { message = "缺少录屏权限"; return }
                let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
                guard let window = content.windows.filter({
                    $0.owningApplication?.bundleIdentifier == "unity.Blizzard Entertainment.Hearthstone" &&
                    $0.windowLayer == 0 && $0.frame.width >= 640 && $0.frame.height >= 360
                }).max(by:{ $0.frame.width < $1.frame.width }) else { message = "未找到炉石窗口，本局跳过录像"; return }
                guard enabled,Self.match(LiveOverlay.shared.state)?.0 == key else { return }
                let ratio = min(1,1280/window.frame.width,800/window.frame.height)
                let w = Int(window.frame.width*ratio/2)*2,h = Int(window.frame.height*ratio/2)*2
                let date = Int(Date().timeIntervalSince1970)
                let name = "\(date)-\(mode)-"+CloudRow.hash(key)+".mp4"
                let file = Self.folder.appendingPathComponent("."+name)
                let capture = try WindowMovie(url:file,width:w,height:h)
                movie = capture
                capture.interrupted = { [weak self,weak capture] in
                    Task { @MainActor in
                        if let capture,self?.active === capture { self?.stop() }
                    }
                }
                try await capture.start(window,width:w,height:h)
                guard enabled,Self.match(LiveOverlay.shared.state)?.0 == key else {
                    _ = await capture.finish()
                    try? FileManager.default.removeItem(at:file)
                    return
                }
                activeID = key
                active = capture
                recording = true
                message = "正在录制炉石窗口 · 无声"
                let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
                item.button?.title = "🔴 炉石录制中"
                item.button?.target = self
                item.button?.action = #selector(stopFromMenu)
                item.button?.toolTip = "点击停止本局录像"
                indicator = item
            } catch {
                if let movie { _ = await movie.finish(); try? FileManager.default.removeItem(at:movie.url) }
                message = "未能开始录像，请检查录屏权限和磁盘空间。"
            }
        }
    }
    private func spaceAvailable() -> Bool {
        ((try? Self.folder.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity) ?? 0) > 2_000_000_000
    }
    @objc private func stopFromMenu() { stop() }
    func stop() {
        guard let capture = active,!busy else { return }
        busy = true
        active = nil
        activeID = nil
        recording = false
        if let indicator { NSStatusBar.system.removeStatusItem(indicator); self.indicator = nil }
        Task {
            defer { busy = false }
            let destination = Self.folder.appendingPathComponent(String(capture.url.lastPathComponent.dropFirst()))
            if await capture.finish(), (try? FileManager.default.moveItem(at:capture.url,to:destination)) != nil {
                message = "本局录像已保存到本机"
                refresh()
            } else { message = "录像未能完成，请检查存储空间和权限。" }
        }
    }
}

struct RecordingLibrary:View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var backup = VideoBackup.shared
    @ObservedObject private var cloud = CloudHistory.shared
    @ObservedObject private var recorder = MatchRecording.shared
    @State private var player:AVPlayer?
    @State private var selected:URL?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("对局录像").font(FSFont.ui(20,weight:.semibold)).foregroundStyle(FS.accent)
                Spacer()
                Toggle("自动录制炉石窗口",isOn:Binding(get:{recorder.enabled},set:{ value in
                    if !value || SettingsWindow.confirm("录制对局窗口？","只录炉石游戏窗口，不录桌面和声音。画面可能包含昵称或聊天。录像保存在本机，每分钟约 12 MB。可在菜单栏随时停止。") { recorder.set(value) }
                })).toggleStyle(.switch)
                if recorder.recording { Button("停止本局") { recorder.stop() } }
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text(recorder.message.isEmpty ? "本机 MP4 · 15 帧/秒 · 无声 · 在对局开始时自动录制，结束后保存" : recorder.message)
            HStack {
                ScrollView {
                    ForEach(recorder.files,id:\.self) { file in
                        let parts = file.lastPathComponent.split(separator:"-")
                        let time = Date(timeIntervalSince1970:Double(parts.first ?? "") ?? 0)
                        Button {
                            player?.pause()
                            selected = file
                            player = AVPlayer(url:file)
                            player?.play()
                        } label:{
                            VStack(alignment:.leading) {
                                Text(String(parts.dropFirst().first ?? "录像")).foregroundStyle(FS.accent)
                                Text(time.formatted(date:.numeric,time:.shortened))
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                            .background(selected == file ? FS.surfaceRaised : FS.surface)
                        }.buttonStyle(.plain)
                    }
                }.frame(width:176)
                if let player { VideoPlayer(player:player) }
                else { Text("选择本机录像播放").frame(maxWidth:.infinity,maxHeight:.infinity).background(.black.opacity(0.5)) }
            }
            if PlayerService.videoAvailable,let user = cloud.player,cloud.canUpload {
                HStack {
                    Button(backup.enabled(user) ? "暂停视频上传":"备份新视频") {
                        if backup.enabled(user) { backup.pause(user) }
                        else if SettingsWindow.confirm("备份新视频？","需开启个人战绩自动上传。将备份今后录制的炉石窗口，可能包含昵称和聊天。") {
                            cloud.autoSync = true
                            backup.enable(user,training:false)
                        }
                    }
                    if backup.enabled(user) && !backup.training(user) {
                        Button("允许新视频用于 AI 训练") {
                            if SettingsWindow.confirm("授权视频训练？","允许开发者查看和导出今后的视频并训练 AI。撤回无法自动删除已导出副本或撤销已有训练。") {
                                backup.enable(user,training:true)
                            }
                        }
                    }
                    Button("撤回视频训练许可") { Task { await backup.revoke(user) } }.disabled(backup.busy)
                    Text(backup.status)
                }
            } else { Text("视频云存储未连接，录像仅保存在本机。").foregroundStyle(FS.textDim) }
            Button("在访达中查看录像") { NSWorkspace.shared.open(MatchRecording.folder) }.disabled(recorder.files.isEmpty)
        }.padding(20).frame(width:850,height:555).foregroundStyle(FS.text).background(FS.background)
        .onAppear { recorder.refresh() }.onDisappear { player?.pause() }
    }
}
