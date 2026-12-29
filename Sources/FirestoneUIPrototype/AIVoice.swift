import AVFoundation
import Speech
import SwiftUI

@MainActor
final class AIVoice: ObservableObject {
    @Published var text = ""
    @Published var status = ""
    @Published var recording = false
    @Published var busy = false
    private(set) var transcript: String?
    private var session = UUID()
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var pressed = false

    func begin() {
        guard !pressed, !busy else { return }
        pressed = true
        guard Bundle.main.object(forInfoDictionaryKey:"NSMicrophoneUsageDescription") != nil,
              Bundle.main.object(forInfoDictionaryKey:"NSSpeechRecognitionUsageDescription") != nil else {
            status = "请从已打包的客户端使用语音，或直接输入。"
            return
        }
        let id = UUID()
        session = id
        busy = true
        status = "准备本机普通话识别…"
        Task {
            // A permission dialog can swallow mouse-up. Require a fresh press
            // after the first grant so it cannot start a recording on its own.
            let needsPermission = SFSpeechRecognizer.authorizationStatus() == .notDetermined ||
                AVCaptureDevice.authorizationStatus(for:.audio) == .notDetermined
            let speech = await withCheckedContinuation { callback in
                SFSpeechRecognizer.requestAuthorization { callback.resume(returning:$0) }
            }
            guard session == id else { return }
            guard speech == .authorized, let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"zh-CN")),
                  recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
                cancel()
                status = "本机普通话识别不可用，请检查语音识别授权和语言包，或改用文字。"
                return
            }
            let allowed = await AVCaptureDevice.requestAccess(for:.audio)
            guard session == id else { return }
            guard allowed, pressed, !needsPermission else {
                cancel()
                status = allowed ? "已授权，请再按住说话。" : "麦克风未授权，可直接输入。"
                return
            }
            let audio = AVAudioEngine()
            let input = audio.inputNode
            let format = input.outputFormat(forBus:0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                cancel()
                status = "没有可用的音频输入。"
                return
            }
            let buffer = SFSpeechAudioBufferRecognitionRequest()
            buffer.requiresOnDeviceRecognition = true
            buffer.shouldReportPartialResults = true
            buffer.contextualStrings = ["选第一个","选第二个","按推荐","选身材最大的","保留","换掉"]
            input.installTap(onBus:0,bufferSize:1024,format:format) { data,_ in buffer.append(data) }
            engine = audio
            request = buffer
            task = recognizer.recognitionTask(with:buffer) { [weak self] result,error in
                let words = result?.bestTranscription.formattedString
                let finished = result?.isFinal == true || error != nil
                Task { @MainActor in
                    guard let self, self.session == id else { return }
                    if let words { self.text = words; self.transcript = words }
                    if finished { self.finish() }
                }
            }
            do {
                try audio.start()
                transcript = nil
                text = ""
                recording = true
                status = "正在听，松开结束"
                Task {
                    try? await Task.sleep(nanoseconds:15_000_000_000)
                    if session == id { release() }
                }
            } catch {
                cancel()
                status = "无法启动麦克风，请改用文字。"
            }
        }
    }

    func release() {
        pressed = false
        guard recording else { return }
        stopAudio()
        status = "正在转写…"
        let id = session
        Task {
            try? await Task.sleep(nanoseconds:2_000_000_000)
            if session == id { finish() }
        }
    }

    private func finish() {
        cancel()
        status = text.isEmpty ? "未识别到内容，请重试或打字。" : "请核对文字，再点「理解指令」。"
    }

    private func stopAudio() {
        recording = false
        engine?.stop()
        engine?.inputNode.removeTap(onBus:0)
        engine = nil
        request?.endAudio()
        request = nil
    }

    func cancel() {
        session = UUID()
        pressed = false
        stopAudio()
        task?.cancel()
        task = nil
        busy = false
        status = ""
    }
}
