import Foundation
import AVFoundation

public final class NorthernFemaleTTS: NSObject, AVAudioPlayerDelegate {
    private let session: URLSession
    private var audioPlayer: AVAudioPlayer?
    private var onComplete: (() -> Void)?
    private let ttsModels = ["gemini-3.8-flash-lite-tts", "gemini-3.8-flash-tts"]

    public override init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 5.5
        config.timeoutIntervalForResource = 7.5
        self.session = URLSession(configuration: config)
        super.init()
    }

    public var isPlaying: Bool {
        audioPlayer?.isPlaying == true
    }

    public func stop() {
        audioPlayer?.stop()
        audioPlayer = nil
        onComplete = nil
    }

    /// Synthesizes Northern Vietnamese female voice via Gemini TTS API.
    /// Calls `completion(true)` when playback finishes, or `completion(false)` immediately on failure so caller can fallback to iOS TTS.
    public func speak(text: String, apiKey: String, completion: @escaping (Bool) -> Void) {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty, !cleanText.isEmpty else {
            completion(false)
            return
        }
        requestModel(index: 0, text: cleanText, apiKey: cleanKey, completion: completion)
    }

    private func requestModel(index: Int, text: String, apiKey: String, completion: @escaping (Bool) -> Void) {
        guard index < ttsModels.count else {
            LuxCarLogger.shared.log("TTS", "All Gemini TTS models failed, falling back to iOS voice")
            completion(false)
            return
        }

        let model = ttsModels[index]
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions") else {
            completion(false)
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 5.5
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let payload: [String: Any] = [
            "model": model,
            "input": [[
                "type": "user_input",
                "content": [[
                    "type": "text",
                    "text": text,
                    "annotations": [[
                        "type": "speech_metadata",
                        "style": "Warm, bright, natural Northern Vietnamese (Hanoi) young female voice, clear, expressive and friendly"
                    ]]
                ]]
            ]],
            "response_format": [
                "type": "audio"
            ],
            "generation_config": [
                "speech_config": [
                    ["voice": "Aoede"]
                ]
            ]
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            completion(false)
            return
        }
        req.httpBody = body

        LuxCarLogger.shared.log("TTS", "POST \(model) chars=\(text.count)")
        session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            if let error = error {
                LuxCarLogger.shared.log("TTS", "\(model) network err: \(error.localizedDescription)")
                self.requestModel(index: index + 1, text: text, apiKey: apiKey, completion: completion)
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                LuxCarLogger.shared.log("TTS", "\(model) HTTP \(http.statusCode): \(raw.prefix(180))")
                self.requestModel(index: index + 1, text: text, apiKey: apiKey, completion: completion)
                return
            }
            guard let data = data, let audioData = self.extractAudioData(from: data) else {
                LuxCarLogger.shared.log("TTS", "\(model) missing audio payload")
                self.requestModel(index: index + 1, text: text, apiKey: apiKey, completion: completion)
                return
            }

            DispatchQueue.main.async {
                self.playAudio(data: audioData, completion: completion)
            }
        }.resume()
    }

    private func extractAudioData(from jsonData: Data) -> Data? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData, options: []) as? [String: Any] else {
            return nil
        }
        // Standard Interactions REST shape: steps[].content[].data where type == "audio"
        if let steps = root["steps"] as? [[String: Any]] {
            for step in steps.reversed() {
                if let content = step["content"] as? [[String: Any]] {
                    for block in content.reversed() {
                        if (block["type"] as? String) == "audio",
                           let b64 = block["data"] as? String,
                           let decoded = Data(base64Encoded: b64) {
                            return decoded
                        }
                    }
                }
            }
        }
        // Fallback shape: outputs[].data
        if let outputs = root["outputs"] as? [[String: Any]] {
            for block in outputs.reversed() {
                if (block["type"] as? String) == "audio",
                   let b64 = block["data"] as? String,
                   let decoded = Data(base64Encoded: b64) {
                    return decoded
                }
            }
        }
        return nil
    }

    private func playAudio(data: Data, completion: @escaping (Bool) -> Void) {
        stop()
        do {
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            player.volume = 1.0
            self.audioPlayer = player
            self.onComplete = { completion(true) }
            if player.prepareToPlay(), player.play() {
                LuxCarLogger.shared.log("TTS", "Playing Northern Female AI audio (\(data.count) bytes, \(String(format: "%.1f", player.duration))s)")
            } else {
                LuxCarLogger.shared.log("TTS", "AVAudioPlayer.play() returned false")
                self.audioPlayer = nil
                self.onComplete = nil
                completion(false)
            }
        } catch {
            LuxCarLogger.shared.log("TTS", "AVAudioPlayer init error: \(error.localizedDescription)")
            completion(false)
        }
    }

    public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let cb = onComplete
        audioPlayer = nil
        onComplete = nil
        DispatchQueue.main.async {
            cb?()
        }
    }

    public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        LuxCarLogger.shared.log("TTS", "AVAudioPlayer decode error: \(error?.localizedDescription ?? "unknown")")
        let cb = onComplete
        audioPlayer = nil
        onComplete = nil
        DispatchQueue.main.async {
            cb?()
        }
    }
}
