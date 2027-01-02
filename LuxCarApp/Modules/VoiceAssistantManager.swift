import Foundation
import CoreGraphics
import Speech
import AVFoundation
import AudioToolbox
import Intents

public protocol VoiceAssistantDelegate: AnyObject {
    func voiceAssistant(_ assistant: VoiceAssistantManager, didUpdateListening isListening: Bool, statusText: String)
    func voiceAssistant(_ assistant: VoiceAssistantManager, didUpdateAudioLevel level: CGFloat)
    func voiceAssistant(_ assistant: VoiceAssistantManager, didRecognizeCommand command: VoiceCommand, rawText: String)
    func voiceAssistantDidEndSession(_ assistant: VoiceAssistantManager, shouldResumeMedia: Bool)
}

public final class VoiceAssistantManager: NSObject, AVSpeechSynthesizerDelegate {
    public weak var delegate: VoiceAssistantDelegate?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN"))
    private var audioEngine: AVAudioEngine?
    private let synthesizer = AVSpeechSynthesizer()
    private let northernTTS = NorthernFemaleTTS()
    private let aiClient = GeminiAIClient()

    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    private var latestTranscript: String = ""
    private var lastLevelDispatchTime: TimeInterval = 0
    private var shouldResumeMediaAfterSpeech = true
    private var shouldReopenMicAfterSpeech = false
    public private(set) var isListening = false

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public func requestPermissions(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speechStatus in
            AVAudioSession.sharedInstance().requestRecordPermission { micGranted in
                LuxCarLogger.shared.log("VOICE", "Permissions speechStatus=\(speechStatus.rawValue) micGranted=\(micGranted)")
                DispatchQueue.main.async {
                    completion(speechStatus == .authorized && micGranted)
                }
            }
        }
    }

    public func toggleListening() {
        if isListening {
            finishAndDispatchTranscript()
        } else {
            startListening()
        }
    }

    public func cancelSession() {
        stopAudioResources()
        isListening = false
        shouldReopenMicAfterSpeech = false
        northernTTS.stop()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        restoreExternalAudioSession(resumeMedia: true)
    }

    public func startListening() {
        guard !isListening else { return }
        shouldResumeMediaAfterSpeech = true
        shouldReopenMicAfterSpeech = false
        northernTTS.stop()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        requestPermissions { [weak self] granted in
            guard let self = self else { return }
            guard granted else {
                self.delegate?.voiceAssistant(self, didUpdateListening: false, statusText: "Chưa cấp quyền Micro/Giọng nói")
                self.speak("Chưa cấp quyền micro hoặc nhận diện giọng nói trên iPhone.", resumeMediaWhenDone: true)
                return
            }
            self.beginAudioRecognition()
        }
    }

    private func beginAudioRecognition() {
        LuxCarLogger.shared.log("VOICE", "beginAudioRecognition recognizer=\(recognizer != nil) available=\(recognizer?.isAvailable ?? false)")
        guard let recognizer = recognizer, recognizer.isAvailable else {
            delegate?.voiceAssistant(self, didUpdateListening: false, statusText: "Nhận diện giọng nói tiếng Việt chưa sẵn sàng (kiểm tra mạng & Đọc chính tả)")
            scheduleDelayedEndSession(resumeMedia: true, delay: 3.0)
            return
        }

        stopAudioResources()
        latestTranscript = ""

        // Try non-mixable playAndRecord to pause car music cleanly; if iOS blocks changing category while locked,
        // fall back seamlessly to the already-active .playAndRecord keep-alive session instead of aborting!
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker])
            try audioSession.setActive(true)
        } catch {
            let nsErr = error as NSError
            LuxCarLogger.shared.log("VOICE", "Primary AVAudioSession error code=\(nsErr.code), trying keep-alive fallback")
            do {
                try audioSession.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
                try audioSession.setActive(true)
            } catch {
                let fbErr = error as NSError
                LuxCarLogger.shared.log("VOICE", "Fallback AVAudioSession error code=\(fbErr.code): \(fbErr.localizedDescription)")
                delegate?.voiceAssistant(self, didUpdateListening: false, statusText: "Lỗi mở Micro xe (\(fbErr.code))")
                speakWithSystemVoice("Không mở được micro khi máy đang khóa. Sếp mở khóa iPhone một lần nhé.")
                scheduleDelayedEndSession(resumeMedia: true, delay: 3.0)
                return
            }
        }

        // Create a fresh AVAudioEngine AFTER activating .playAndRecord so inputNode has valid sampleRate/channels
        let engine = AVAudioEngine()
        self.audioEngine = engine

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.recognitionRequest = request

        let inputNode = engine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        LuxCarLogger.shared.log("VOICE", "inputNode format sr=\(hwFormat.sampleRate) ch=\(hwFormat.channelCount)")
        guard hwFormat.channelCount > 0, hwFormat.sampleRate > 0 else {
            stopAudioResources()
            delegate?.voiceAssistant(self, didUpdateListening: false, statusText: "Micro chưa sẵn sàng (0 kênh thu)")
            scheduleDelayedEndSession(resumeMedia: true, delay: 3.0)
            return
        }

        inputNode.removeTap(onBus: 0)
        // Passing format: nil lets AVAudioEngine match the live hardware/Bluetooth/CarPlay bus format safely without NSException
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let self = self else { return }
            self.recognitionRequest?.append(buffer)
            self.emitAudioLevel(from: buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            LuxCarLogger.shared.log("VOICE", "AVAudioEngine start error: \(error.localizedDescription)")
            stopAudioResources()
            delegate?.voiceAssistant(self, didUpdateListening: false, statusText: "Không khởi động được Micro: \(error.localizedDescription)")
            scheduleDelayedEndSession(resumeMedia: true, delay: 3.0)
            return
        }

        isListening = true
        AudioServicesPlaySystemSound(1113)
        let name = LuxCarSettings.shared.assistantName
        LuxCarLogger.shared.log("VOICE", "Listening started (assistantName=\(name))")
        delegate?.voiceAssistant(self, didUpdateListening: true, statusText: "Đang nghe... (Nói \"Hey \(name)\" hoặc ra lệnh)")

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                self.latestTranscript = result.bestTranscription.formattedString
                LuxCarLogger.shared.log("VOICE", "Transcript final=\(result.isFinal): '\(self.latestTranscript)'")
                DispatchQueue.main.async {
                    self.delegate?.voiceAssistant(self, didUpdateListening: true, statusText: self.latestTranscript)
                    self.resetSilenceTimer()
                }
                if result.isFinal {
                    DispatchQueue.main.async {
                        self.finishAndDispatchTranscript()
                    }
                    return
                }
            }
            if let error = error {
                let nsErr = error as NSError
                LuxCarLogger.shared.log("VOICE", "RecognitionTask error domain=\(nsErr.domain) code=\(nsErr.code): \(nsErr.localizedDescription)")
                DispatchQueue.main.async {
                    self.finishAndDispatchTranscript(recognitionError: nsErr)
                }
            }
        }
        resetSilenceTimer(seconds: 7.0)
    }

    private func emitAudioLevel(from buffer: AVAudioPCMBuffer) {
        let now = Date().timeIntervalSinceReferenceDate
        guard now - lastLevelDispatchTime >= 0.05 else { return }
        lastLevelDispatchTime = now

        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return }

        var sum: Float = 0
        for i in 0..<frameCount {
            let sample = channelData[i]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(frameCount))
        let normalized = CGFloat(min(1.0, max(0.0, rms * 8.0)))
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isListening else { return }
            self.delegate?.voiceAssistant(self, didUpdateAudioLevel: normalized)
        }
    }

    private func resetSilenceTimer(seconds: TimeInterval = 1.1) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.finishAndDispatchTranscript()
        }
    }

    public func finishAndDispatchTranscript(recognitionError: NSError? = nil) {
        guard isListening else { return }
        let captured = latestTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        stopAudioResources()
        isListening = false
        AudioServicesPlaySystemSound(1114)

        guard !captured.isEmpty else {
            let msg: String
            if let err = recognitionError {
                msg = "Lỗi nhận giọng nói (\(err.code)): \(err.localizedDescription)"
            } else {
                msg = "Không nghe thấy câu lệnh — hãy nói to hơn gần Micro"
            }
            LuxCarLogger.shared.log("VOICE", "No transcript captured: \(msg)")
            delegate?.voiceAssistant(self, didUpdateListening: false, statusText: msg)
            speakWithSystemVoice("Em chưa nghe rõ lệnh, Sếp nói lại giúp em nhé.")
            scheduleDelayedEndSession(resumeMedia: true, delay: 3.0)
            return
        }

        let assistantName = LuxCarSettings.shared.assistantName
        let cmd = VoiceCommandParser.parse(captured, assistantName: assistantName)
        LuxCarLogger.shared.log("VOICE", "Parsed command=\(cmd) raw='\(captured)'")
        delegate?.voiceAssistant(self, didUpdateListening: false, statusText: captured)
        delegate?.voiceAssistant(self, didRecognizeCommand: cmd, rawText: captured)
    }

    private func scheduleDelayedEndSession(resumeMedia: Bool, delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, !self.isListening, !self.synthesizer.isSpeaking, !self.northernTTS.isPlaying else { return }
            self.restoreExternalAudioSession(resumeMedia: resumeMedia)
        }
    }

    public func answerWithAI(question: String) {
        let key = LuxCarSettings.shared.geminiAPIKey
        let name = LuxCarSettings.shared.assistantName
        guard !key.isEmpty else {
            let msg = "Chưa có Gemini API Key. Hãy nhập trong phần Cài đặt trên iPhone."
            delegate?.voiceAssistant(self, didUpdateListening: false, statusText: msg)
            speak(msg, resumeMediaWhenDone: true)
            return
        }
        delegate?.voiceAssistant(self, didUpdateListening: false, statusText: "\(name) đang suy nghĩ...")
        aiClient.ask(question: question, apiKey: key, assistantName: name) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let reply):
                    let (actionCmd, spokenReply) = self.extractGeminiAction(from: reply)
                    self.delegate?.voiceAssistant(self, didUpdateListening: false, statusText: spokenReply)
                    if let cmd = actionCmd {
                        self.delegate?.voiceAssistant(self, didRecognizeCommand: cmd, rawText: question)
                    } else {
                        self.speak(spokenReply, resumeMediaWhenDone: true)
                    }
                case .failure(let error):
                    let nsErr = error as NSError
                    let msg = error.localizedDescription
                    self.delegate?.voiceAssistant(self, didUpdateListening: false, statusText: msg)
                    let spokenErr: String
                    if nsErr.code == 429 {
                        spokenErr = "Hệ thống AI đang quá tải, anh thử hỏi lại sau vài giây nhé."
                    } else if nsErr.code == 401 || nsErr.code == 403 {
                        spokenErr = "Mã Gemini API Key chưa đúng, anh kiểm tra lại trong phần Cài đặt nhé."
                    } else {
                        spokenErr = "Em chưa kết nối được với máy chủ AI, anh kiểm tra mạng rồi thử lại nhé."
                    }
                    self.speak(spokenErr, resumeMediaWhenDone: true)
                }
            }
        }
    }

    private func extractGeminiAction(from reply: String) -> (VoiceCommand?, String) {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("[ACTION:"), let endIdx = trimmed.firstIndex(of: "]") else {
            return (nil, trimmed)
        }
        let tagContent = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 8)..<endIdx])
        let rest = String(trimmed[trimmed.index(after: endIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = tagContent.split(separator: ":", maxSplits: 2).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let kind = parts.first?.uppercased() else { return (nil, rest.isEmpty ? trimmed : rest) }
        switch kind {
        case "GMAPS":
            if parts.count >= 2, !parts[1].isEmpty {
                return (.navigateTo(destination: parts[1]), rest.isEmpty ? "Đang dẫn đường đến \(parts[1])." : rest)
            }
        case "VIETMAP":
            if parts.count >= 2, !parts[1].isEmpty {
                return (.navigateVietMap(destination: parts[1]), rest.isEmpty ? "Đang mở VietMap đến \(parts[1])." : rest)
            }
        case "YOUTUBE":
            let q = parts.count >= 2 ? parts[1] : nil
            return (.openYouTube(query: q?.isEmpty == true ? nil : q), rest.isEmpty ? "Đang mở YouTube." : rest)
        case "APP":
            if parts.count >= 2, !parts[1].isEmpty {
                let q = parts.count >= 3 ? parts[2] : nil
                return (.openMusicApp(appName: parts[1].lowercased(), query: q?.isEmpty == true ? nil : q), rest.isEmpty ? "Đang mở \(parts[1])." : rest)
            }
        default:
            break
        }
        return (nil, rest.isEmpty ? trimmed : rest)
    }

    public func speak(_ text: String, resumeMediaWhenDone: Bool = true, reopenMicWhenDone: Bool = false) {
        shouldResumeMediaAfterSpeech = resumeMediaWhenDone
        shouldReopenMicAfterSpeech = reopenMicWhenDone
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [])
        try? session.setActive(true)
        // Instant 0ms local iOS Vietnamese voice so response feels snappy like ViVi (zero 5-11s cloud TTS lag!)
        speakWithSystemVoice(text)
    }

    private func speakWithSystemVoice(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        // Prefer highest-quality Vietnamese female voice installed on iPhone
        let viVoices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("vi") }
        let bestVoice = viVoices.sorted { $0.quality.rawValue > $1.quality.rawValue }.first
        utterance.voice = bestVoice ?? AVSpeechSynthesisVoice(language: "vi-VN")
        utterance.rate = 0.51
        utterance.pitchMultiplier = 1.04
        synthesizer.speak(utterance)
    }

    private func handleSpeechFinished() {
        if shouldReopenMicAfterSpeech {
            shouldReopenMicAfterSpeech = false
            startListening()
        } else {
            restoreExternalAudioSession(resumeMedia: shouldResumeMediaAfterSpeech)
        }
    }

    private func restoreExternalAudioSession(resumeMedia: Bool) {
        let session = AVAudioSession.sharedInstance()
        if resumeMedia {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        try? session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
        try? session.setActive(true)
        delegate?.voiceAssistantDidEndSession(self, shouldResumeMedia: resumeMedia)
    }

    private func stopAudioResources() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
            audioEngine = nil
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }

    // MARK: - AVSpeechSynthesizerDelegate

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.handleSpeechFinished()
        }
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.shouldReopenMicAfterSpeech = false
            self.restoreExternalAudioSession(resumeMedia: self.shouldResumeMediaAfterSpeech)
        }
    }

    public static func makeSiriVoiceShortcut() -> INShortcut {
        let name = LuxCarSettings.shared.assistantName
        let activity = NSUserActivity(activityType: "com.luxcar.app.voiceCommand")
        activity.title = "Gọi trợ lý \(name) (LuxCar)"
        activity.suggestedInvocationPhrase = "Hey \(name)"
        activity.isEligibleForSearch = true
        activity.isEligibleForPrediction = true
        return INShortcut(userActivity: activity)
    }
}
