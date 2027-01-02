import UIKit
import Foundation
import AVFoundation

/// Runs inside LuxCarApp (valid TCC Mic + Speech permissions) with a silent background audio keep-alive
/// so it stays 100% responsive even when iPhone 8 is locked in the car!
public final class CarPlayVoiceBridge: NSObject, VoiceAssistantDelegate {
    public static let shared = CarPlayVoiceBridge()

    private let assistant = VoiceAssistantManager()
    private var keepAlivePlayer: AVAudioPlayer?
    private var isStarted = false

    private override init() {
        super.init()
        assistant.delegate = self
    }

    private var documentsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }
    private var voiceTriggerPlistPath: String {
        documentsDir.appendingPathComponent("voice_trigger.plist").path
    }
    private var voiceStatePlistPath: String {
        documentsDir.appendingPathComponent("voice_state.plist").path
    }
    private var voiceActionPlistPath: String {
        documentsDir.appendingPathComponent("voice_action.plist").path
    }
    private var lastHandledTriggerTimestamp: TimeInterval = 0

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.startSilentBackgroundKeepAlive()
        }

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, obs, _, _, _ in
                guard let obs = obs else { return }
                let bridge = Unmanaged<CarPlayVoiceBridge>.fromOpaque(obs).takeUnretainedValue()
                DispatchQueue.main.async {
                    bridge.triggerVoiceFromCarPlay()
                }
            },
            "com.luxcar.hud/startVoiceInApp" as CFString,
            nil,
            .deliverImmediately
        )
        LuxCarLogger.shared.log("BRIDGE", "CarPlayVoiceBridge v3.6.1 ready (sandbox-safe Documents IPC + keep-alive)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.checkPendingTriggerIfNeeded()
        }
    }

    public func checkPendingTriggerIfNeeded() {
        guard let dict = NSDictionary(contentsOfFile: voiceTriggerPlistPath),
              let ts = dict["timestamp"] as? TimeInterval else { return }
        let age = Date().timeIntervalSince1970 - ts
        if age >= -2.0 && age <= 10.0 && ts > lastHandledTriggerTimestamp {
            lastHandledTriggerTimestamp = ts
            try? FileManager.default.removeItem(atPath: voiceTriggerPlistPath)
            LuxCarLogger.shared.log("BRIDGE", "Found fresh pending CarPlay voice trigger (age=\(String(format: "%.2f", age))s) -> starting!")
            triggerVoiceFromCarPlay()
        }
    }

    private func publishViViState(status: String, detail: String, mode: String = "listening") {
        let dict: NSDictionary = [
            "status": status,
            "detail": detail,
            "mode": mode,
            "timestamp": Date().timeIntervalSince1970
        ]
        dict.write(toFile: voiceStatePlistPath, atomically: true)
        postDarwin("com.luxcar.hud/voiceStateUpdated")
    }

    /// Plays an in-memory 1-second silent WAV at volume 0.0 under .playAndRecord + .mixWithOthers + .allowBluetoothA2DP
    /// so iOS 16 NEVER throws CannotStartRecording (561145187) when iPhone is locked in the car!
    private func startSilentBackgroundKeepAlive() {
        let wav = makeSilentWavData()
        do {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
            try? session.setActive(true)
            let player = try AVAudioPlayer(data: wav)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            player.play()
            self.keepAlivePlayer = player
        } catch {
            LuxCarLogger.shared.log("BRIDGE", "Keep-alive audio init error: \(error.localizedDescription)")
        }
    }

    private func makeSilentWavData() -> Data {
        let sampleRate: UInt32 = 8000
        let numSamples: UInt32 = 8000 // 1 second
        let dataSize: UInt32 = numSamples * 2
        var d = Data()
        d.append("RIFF".data(using: .ascii)!)
        var chunkSize = UInt32(36 + dataSize).littleEndian
        d.append(Data(bytes: &chunkSize, count: 4))
        d.append("WAVEfmt ".data(using: .ascii)!)
        var sub1Size = UInt32(16).littleEndian
        d.append(Data(bytes: &sub1Size, count: 4))
        var audioFmt = UInt16(1).littleEndian
        d.append(Data(bytes: &audioFmt, count: 2))
        var channels = UInt16(1).littleEndian
        d.append(Data(bytes: &channels, count: 2))
        var sr = sampleRate.littleEndian
        d.append(Data(bytes: &sr, count: 4))
        var byteRate = (sampleRate * 2).littleEndian
        d.append(Data(bytes: &byteRate, count: 4))
        var blockAlign = UInt16(2).littleEndian
        d.append(Data(bytes: &blockAlign, count: 2))
        var bitsPerSample = UInt16(16).littleEndian
        d.append(Data(bytes: &bitsPerSample, count: 2))
        d.append("data".data(using: .ascii)!)
        var sub2Size = dataSize.littleEndian
        d.append(Data(bytes: &sub2Size, count: 4))
        d.append(Data(count: Int(dataSize)))
        return d
    }

    public func triggerVoiceFromCarPlay() {
        postDarwin("com.luxcar.hud/voiceAck")
        try? FileManager.default.removeItem(atPath: voiceTriggerPlistPath)
        LuxCarLogger.shared.log("BRIDGE", "triggerVoiceFromCarPlay invoked (isListening=\(assistant.isListening))")
        keepAlivePlayer?.pause()
        let name = LuxCarSettings.shared.assistantName
        publishViViState(status: "\(name) AI · Đang mở Micro...", detail: "Hãy nói lệnh của Sếp...", mode: "listening")
        assistant.toggleListening()
    }

    private func postDarwin(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    private func isStopConversationPhrase(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let stopWords = ["tạm biệt", "cảm ơn", "cám ơn", "thôi", "dừng lại", "tắt đi", "ok rồi", "được rồi", "bye"]
        return stopWords.contains { lower == $0 || lower.hasPrefix($0 + " ") }
    }

    private func openURLViaSpringBoardAndApp(_ urlString: String, fallbackBundleID: String? = nil) {
        let dict: NSDictionary = [
            "url": urlString,
            "bundleID": fallbackBundleID ?? "",
            "timestamp": Date().timeIntervalSince1970
        ]
        dict.write(toFile: voiceActionPlistPath, atomically: true)
        postDarwin("com.luxcar.hud/executeVoiceAction")
        if let url = URL(string: urlString) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    // MARK: - VoiceAssistantDelegate

    public func voiceAssistant(_ assistant: VoiceAssistantManager, didUpdateListening isListening: Bool, statusText: String) {
        LuxCarLogger.shared.log("BRIDGE", "listening=\(isListening) status='\(statusText)'")
        let name = LuxCarSettings.shared.assistantName
        if isListening {
            publishViViState(status: "\(name) AI · Đang lắng nghe", detail: statusText, mode: "listening")
        } else if !statusText.isEmpty {
            publishViViState(status: "\(name) AI", detail: statusText, mode: "reply")
        }
    }

    public func voiceAssistant(_ assistant: VoiceAssistantManager, didUpdateAudioLevel level: CGFloat) {
    }

    public func voiceAssistant(_ assistant: VoiceAssistantManager, didRecognizeCommand command: VoiceCommand, rawText: String) {
        if isStopConversationPhrase(rawText) {
            assistant.speak("Dạ, cần gì Sếp cứ bấm nút vô-lăng gọi em nhé!", resumeMediaWhenDone: true)
            return
        }

        switch command {
        case .wakeGreeting(let name):
            let greet = "Dạ, \(name) nghe đây Sếp! Sếp cần em giúp gì nào?"
            assistant.speak(greet, resumeMediaWhenDone: false, reopenMicWhenDone: true)

        case .rotateModules, .swapBottomModules:
            postDarwin("com.luxcar.hud/swapMaps")
            assistant.speak("Đã đổi vị trí hai bản đồ trên xe.", resumeMediaWhenDone: true)

        case .promoteModule(let mod):
            switch mod {
            case .vietmap:
                postDarwin("com.luxcar.hud/promoteVietMap")
                assistant.speak("Đã đưa VietMap Live lên nửa trên.", resumeMediaWhenDone: true)
            case .googleMaps:
                postDarwin("com.luxcar.hud/promoteGoogleMaps")
                assistant.speak("Đã đưa Google Maps lên nửa trên.", resumeMediaWhenDone: true)
            case .youtube:
                assistant.speak("Đã nhận lệnh mở YouTube.", resumeMediaWhenDone: true)
            }

        case .navigateTo(let destination):
            postDarwin("com.luxcar.hud/promoteGoogleMaps")
            let encoded = destination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? destination
            openURLViaSpringBoardAndApp("comgooglemaps://?daddr=\(encoded)&directionsmode=driving", fallbackBundleID: "com.google.Maps")
            assistant.speak("Đang dẫn đường Google Maps đến \(destination).", resumeMediaWhenDone: true)

        case .navigateVietMap(let destination):
            postDarwin("com.luxcar.hud/promoteVietMap")
            let encoded = destination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? destination
            openURLViaSpringBoardAndApp("vietmaplive://search?q=\(encoded)", fallbackBundleID: "vn.vietmap.live")
            assistant.speak("Đang mở VietMap Live dẫn đường đến \(destination).", resumeMediaWhenDone: true)

        case .openMusicApp(let appName, let query):
            let q = (query ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlStr: String
            let bundleID: String
            switch appName {
            case "spotify":
                urlStr = q.isEmpty ? "spotify://" : "spotify:search:\(q)"
                bundleID = "com.spotify.client"
            case "zingmp3":
                urlStr = "zingmp3://"
                bundleID = "vn.com.vng.zingmp3"
            case "music":
                urlStr = "music://"
                bundleID = "com.apple.Music"
            case "nhaccuatui":
                urlStr = "nhaccuatui://"
                bundleID = "com.nct.nhaccuatui"
            case "zalo":
                urlStr = "zalo://"
                bundleID = "vn.com.vng.zingalo"
            default:
                urlStr = q.isEmpty ? "youtube://" : "youtube://results?search_query=\(q)"
                bundleID = "com.google.ios.youtube"
            }
            openURLViaSpringBoardAndApp(urlStr, fallbackBundleID: bundleID)
            let spoken = query == nil ? "Đang mở \(appName)." : "Đang mở \(query!) trên \(appName)."
            assistant.speak(spoken, resumeMediaWhenDone: false)

        case .setSpeedLimit(let limit):
            LuxCarSettings.shared.speedLimitKmh = limit
            assistant.speak("Đã đặt giới hạn tốc độ \(limit) ki lô mét trên giờ.", resumeMediaWhenDone: true)

        case .openYouTube(let query):
            let q = (query ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlStr = q.isEmpty ? "youtube://" : "youtube://results?search_query=\(q)"
            openURLViaSpringBoardAndApp(urlStr, fallbackBundleID: "com.google.ios.youtube")
            assistant.speak(query == nil ? "Đã mở YouTube." : "Đang tìm \(query!) trên YouTube.", resumeMediaWhenDone: false)

        case .openIPTVChannel(let query):
            assistant.speak("Đang mở kênh \(query).", resumeMediaWhenDone: true)

        case .openWebURL:
            assistant.speak("Đã nhận liên kết.", resumeMediaWhenDone: true)

        case .setLayout:
            postDarwin("com.luxcar.hud/swapMaps")
            assistant.speak("Đã đổi bố cục bản đồ.", resumeMediaWhenDone: true)

        case .askAI(let question):
            assistant.answerWithAI(question: question)
        }
    }

    public func voiceAssistantDidEndSession(_ assistant: VoiceAssistantManager, shouldResumeMedia: Bool) {
        postDarwin("com.luxcar.hud/voiceSessionEnded")
        // Resume silent background keep-alive so next Steering Wheel press responds instantly!
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.keepAlivePlayer?.play()
        }
    }
}
