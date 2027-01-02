import Foundation

public final class GeminiAIClient {
    private struct Turn {
        let role: String // "user" or "model"
        let text: String
        let timestamp: TimeInterval
    }

    private let session: URLSession
    private let models: [String]
    private var history: [Turn] = []
    private let historyTTL: TimeInterval = 180 // Remember conversation context for 3 minutes (ViVi-style multi-turn)
    private let maxTurns = 8

    public init(models: [String] = ["gemini-2.5-flash-lite", "gemini-2.5-flash", "gemini-3-flash-preview"], session: URLSession = .shared) {
        self.models = models.isEmpty ? ["gemini-2.5-flash-lite"] : models
        self.session = session
    }

    public func resetConversation() {
        history.removeAll()
    }

    public func ask(question: String, apiKey: String, assistantName: String = "Javiz", completion: @escaping (Result<String, Error>) -> Void) {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            LuxCarLogger.shared.log("AI", "Missing Gemini API Key")
            let err = NSError(
                domain: "LuxCarAI",
                code: 401,
                userInfo: [NSLocalizedDescriptionKey: "Chưa cấu hình Gemini API Key trong phần Cài đặt trên iPhone."]
            )
            completion(.failure(err))
            return
        }

        // Prune stale conversation turns older than 3 minutes
        let now = Date().timeIntervalSince1970
        history.removeAll { now - $0.timestamp > historyTTL }

        requestModel(index: 0, question: question, apiKey: trimmedKey, assistantName: assistantName, lastError: nil, completion: completion)
    }

    private func buildContents(for question: String) -> [[String: Any]] {
        var contents: [[String: Any]] = history.map { turn in
            [
                "role": turn.role,
                "parts": [["text": turn.text]]
            ]
        }
        contents.append([
            "role": "user",
            "parts": [["text": question]]
        ])
        return contents
    }

    private func recordTurn(userQuestion: String, modelReply: String) {
        let now = Date().timeIntervalSince1970
        history.append(Turn(role: "user", text: userQuestion, timestamp: now))
        history.append(Turn(role: "model", text: modelReply, timestamp: now))
        if history.count > maxTurns {
            history.removeFirst(history.count - maxTurns)
        }
    }

    private func requestModel(
        index: Int,
        question: String,
        apiKey: String,
        assistantName: String,
        lastError: Error?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard index < models.count else {
            let err = lastError ?? NSError(domain: "LuxCarAI", code: 503, userInfo: [NSLocalizedDescriptionKey: "Các máy chủ AI đều đang bận, hãy thử lại sau vài giây."])
            completion(.failure(err))
            return
        }

        let modelName = models[index]
        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):generateContent"
        guard let url = URL(string: endpoint) else {
            requestModel(index: index + 1, question: question, apiKey: apiKey, assistantName: assistantName, lastError: lastError, completion: completion)
            return
        }

        LuxCarLogger.shared.log("AI", "POST \(modelName) [\(index + 1)/\(models.count)] hist=\(history.count) q='\(question)'")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 11
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        var genConfig: [String: Any] = [
            "maxOutputTokens": 150,
            "temperature": 0.4
        ]
        if modelName.contains("2.5") {
            genConfig["thinkingConfig"] = ["thinkingBudget": 0]
        }

        let sysPrompt = "Bạn tên là \(assistantName), trợ lý ảo thông minh giống ViVi trên xe VinFast Lux A. Xưng 'em', gọi người lái là 'Sếp'. Trả lời cực kỳ ngắn gọn 1-2 câu tự nhiên, KHÔNG dùng markdown. QUAN TRỌNG: Nếu Sếp yêu cầu dẫn đường/tìm đường bằng Google Maps, bắt đầu câu trả lời bằng đúng thẻ [ACTION:GMAPS:<địa điểm>] rồi mới trả lời ngắn. Nếu Sếp yêu cầu dẫn đường bằng VietMap, bắt đầu bằng [ACTION:VIETMAP:<địa điểm>]. Nếu Sếp yêu cầu mở nhạc/video YouTube, bắt đầu bằng [ACTION:YOUTUBE:<từ khóa>]. Nếu Sếp yêu cầu mở app nhạc khác (spotify/zingmp3/music/nhaccuatui), bắt đầu bằng [ACTION:APP:<tên_app>:<từ khóa>]."

        let payload: [String: Any] = [
            "system_instruction": [
                "parts": [
                    ["text": sysPrompt]
                ]
            ],
            "contents": buildContents(for: question),
            "generationConfig": genConfig
        ]

        guard let body = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            completion(.failure(NSError(domain: "LuxCarAI", code: 400, userInfo: [NSLocalizedDescriptionKey: "Không tạo được JSON request."])))
            return
        }
        req.httpBody = body

        session.dataTask(with: req) { [weak self] data, response, error in
            guard let self = self else { return }
            if let error = error {
                LuxCarLogger.shared.log("AI", "\(modelName) network error: \(error.localizedDescription)")
                self.requestModel(index: index + 1, question: question, apiKey: apiKey, assistantName: assistantName, lastError: error, completion: completion)
                return
            }
            guard let data = data else {
                let err = NSError(domain: "LuxCarAI", code: 500, userInfo: [NSLocalizedDescriptionKey: "Không nhận được dữ liệu phản hồi."])
                LuxCarLogger.shared.log("AI", "\(modelName) empty data")
                self.requestModel(index: index + 1, question: question, apiKey: apiKey, assistantName: assistantName, lastError: err, completion: completion)
                return
            }

            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let raw = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
                LuxCarLogger.shared.log("AI", "\(modelName) HTTP \(http.statusCode): \(raw.prefix(240))")
                let err = NSError(domain: "LuxCarAI", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Lỗi API (\(http.statusCode))"])
                if http.statusCode == 401 || http.statusCode == 403 {
                    completion(.failure(err))
                } else {
                    self.requestModel(index: index + 1, question: question, apiKey: apiKey, assistantName: assistantName, lastError: err, completion: completion)
                }
                return
            }

            if let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
               let candidates = json["candidates"] as? [[String: Any]],
               let first = candidates.first,
               let content = first["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                let combined = parts.compactMap { $0["text"] as? String }.joined(separator: " ")
                let clean = combined
                    .replacingOccurrences(of: "*", with: "")
                    .replacingOccurrences(of: "#", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    self.recordTurn(userQuestion: question, modelReply: clean)
                    LuxCarLogger.shared.log("AI", "\(modelName) Reply OK (\(clean.count) chars): \(clean.prefix(120))")
                    completion(.success(clean))
                    return
                }
            }

            let raw = String(data: data, encoding: .utf8) ?? ""
            LuxCarLogger.shared.log("AI", "\(modelName) parse failed raw=\(raw.prefix(240))")
            let err = NSError(domain: "LuxCarAI", code: 502, userInfo: [NSLocalizedDescriptionKey: "Không đọc được nội dung trả lời từ AI."])
            self.requestModel(index: index + 1, question: question, apiKey: apiKey, assistantName: assistantName, lastError: err, completion: completion)
        }.resume()
    }
}
