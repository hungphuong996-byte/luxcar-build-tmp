import Foundation

public enum SplitLayoutMode: String, Equatable {
    case split5050
    case split6535
    case fullMedia
    case fullMap
}

public enum VoiceCommand: Equatable {
    case openYouTube(query: String?)
    case openMusicApp(appName: String, query: String?)
    case navigateTo(destination: String)
    case navigateVietMap(destination: String)
    case openIPTVChannel(query: String)
    case openWebURL(urlString: String)
    case setLayout(SplitLayoutMode)
    case promoteModule(DashboardModule)
    case swapBottomModules
    case rotateModules
    case setSpeedLimit(Int)
    case wakeGreeting(name: String)
    case askAI(question: String)
}

public enum VoiceCommandParser {
    public static func parse(_ rawText: String, assistantName: String = "Javiz") -> VoiceCommand {
        var trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let wakeResult = stripWakePrefix(from: trimmed, assistantName: assistantName)
        if wakeResult.matchedWake {
            if wakeResult.remaining.isEmpty {
                return .wakeGreeting(name: assistantName)
            }
            trimmed = wakeResult.remaining
        }
        let lower = trimmed.lowercased()

        // 1. 3-slot reorder / promote commands
        if lower.contains("lên trên") || lower.contains("len tren") || lower.contains("ô trên") || lower.contains("chính giữa") {
            if lower.contains("youtube") || lower.contains("video") {
                return .promoteModule(.youtube)
            }
            if lower.contains("vietmap") || lower.contains("tốc độ") || lower.contains("cảnh báo") {
                return .promoteModule(.vietmap)
            }
            if lower.contains("google") || lower.contains("bản đồ") || lower.contains("map") {
                return .promoteModule(.googleMaps)
            }
        }
        if lower.contains("đảo trái phải") || lower.contains("đảo hai ô dưới") || lower.contains("đổi trái phải") || lower.contains("đảo vị trí dưới") {
            return .swapBottomModules
        }
        if lower.contains("đổi vị trí") || lower.contains("đảo vị trí") || lower.contains("xoay bố cục") {
            return .rotateModules
        }

        // 2. Classic split layout commands
        if lower.contains("chia đôi") || lower.contains("chia doi") || lower.contains("ba khung") || lower.contains("hai khung") {
            return .setLayout(.split5050)
        }
        if lower.contains("phóng to bản đồ") || lower.contains("toàn màn bản đồ") || lower.contains("mở bản đồ") {
            return .setLayout(.fullMap)
        }
        if lower.contains("phóng to video") || lower.contains("toàn màn hình") || lower.contains("full màn") {
            return .setLayout(.fullMedia)
        }

        // 3. Speed limit commands
        if lower.contains("giới hạn") || lower.contains("tốc độ") || lower.contains("cảnh báo") {
            if let limit = extractFirstInteger(from: lower), (20...140).contains(limit) {
                return .setSpeedLimit(limit)
            }
        }

        // 4. Navigation commands (supports both Google Maps and VietMap Live)
        let navPrefixes = [
            "chỉ đường google maps đến ", "chỉ đường google maps ra ",
            "chỉ đường vietmap đến ", "dẫn đường vietmap đến ", "tìm đường vietmap đến ",
            "mở vietmap đến ", "mở vietmap đi ", "mở google maps đến ", "mở google map đến ",
            "đưa anh đến ", "đưa anh ra ", "đưa anh tới ", "đưa tôi đến ", "đưa tôi ra ",
            "chỉ đường đến ", "chỉ đường tới ", "chỉ đường ra ",
            "dẫn đường đến ", "dẫn đường tới ", "dẫn đường ra ",
            "đi đến ", "đi tới ", "tìm đường đến ", "tìm đường tới ", "tìm đường "
        ]
        for prefix in navPrefixes {
            if let range = lower.range(of: prefix) {
                var dest = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                let wantsVietMap = prefix.contains("vietmap") || lower.contains("bằng vietmap") || lower.contains("trên vietmap") || lower.contains("việt map") || lower.contains("viet map")
                // Strip trailing "bằng google maps" / "bằng vietmap live"
                let suffixes = [" bằng vietmap live", " bằng vietmap", " trên vietmap live", " trên vietmap", " bằng việt map live", " bằng việt map", " bằng google maps", " bằng google map", " trên google maps", " trên google map"]
                for sfx in suffixes {
                    if dest.lowercased().hasSuffix(sfx) {
                        dest = String(dest.dropLast(sfx.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                if !dest.isEmpty {
                    return wantsVietMap ? .navigateVietMap(destination: dest) : .navigateTo(destination: dest)
                }
            }
        }

        // 5. IPTV commands
        let tvPrefixes = ["mở kênh ", "xem kênh ", "bật kênh ", "chuyển kênh ", "xem tivi ", "mở tv "]
        for prefix in tvPrefixes {
            if let range = lower.range(of: prefix) {
                let channel = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !channel.isEmpty {
                    return .openIPTVChannel(query: channel)
                }
            }
        }

        // 6. Music / App commands (YouTube, Spotify, Zing MP3, Apple Music, or named app)
        let namedApps: [(keyword: String, canonical: String)] = [
            ("spotify", "spotify"),
            ("zing mp3", "zingmp3"),
            ("zing", "zingmp3"),
            ("apple music", "music"),
            ("nhạc của tui", "nhaccuatui"),
            ("nhaccuatui", "nhaccuatui"),
            ("zalo", "zalo")
        ]
        let musicPrefixes = ["mở nhạc ", "phát nhạc ", "phát bài ", "nghe bài ", "nghe nhạc ", "mở bài ", "bật nhạc ", "bật bài ", "cho nghe bài ", "cho anh nghe "]
        for prefix in musicPrefixes {
            if let range = lower.range(of: prefix) {
                var rest = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                let restLower = rest.lowercased()
                for app in namedApps {
                    if restLower.contains(app.keyword) {
                        let cleaned = rest
                            .replacingOccurrences(of: "trên \(app.keyword)", with: "", options: .caseInsensitive)
                            .replacingOccurrences(of: "bằng \(app.keyword)", with: "", options: .caseInsensitive)
                            .replacingOccurrences(of: app.keyword, with: "", options: .caseInsensitive)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        return .openMusicApp(appName: app.canonical, query: cleaned.isEmpty ? nil : cleaned)
                    }
                }
                rest = rest
                    .replacingOccurrences(of: "trên youtube", with: "", options: .caseInsensitive)
                    .replacingOccurrences(of: "bằng youtube", with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return .openYouTube(query: rest.isEmpty ? nil : rest)
            }
        }
        if lower.hasPrefix("mở ứng dụng ") || lower.hasPrefix("mở app ") || lower.hasPrefix("mở ") {
            for app in namedApps {
                if lower.contains(app.keyword) {
                    return .openMusicApp(appName: app.canonical, query: nil)
                }
            }
        }

        let ytPrefixes = ["mở youtube ", "tìm youtube ", "xem youtube "]
        for prefix in ytPrefixes {
            if let range = lower.range(of: prefix) {
                let query = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                return .openYouTube(query: query.isEmpty ? nil : query)
            }
        }
        if lower == "mở youtube" || lower == "youtube" {
            return .openYouTube(query: nil)
        }

        // 7. Direct web URL
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
            return .openWebURL(urlString: trimmed)
        }

        // 8. Default: Vietnamese AI assistant Q&A
        return .askAI(question: trimmed)
    }

    private static func extractFirstInteger(from text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: "\\b(\\d{2,3})\\b", options: []) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let numRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[numRange])
    }

    private static func stripWakePrefix(from text: String, assistantName: String) -> (matchedWake: Bool, remaining: String) {
        let cleanName = assistantName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanName.isEmpty else { return (false, text) }

        let lower = text.lowercased()
        var nameVariants = [cleanName]
        if cleanName == "vivi" {
            nameVariants.append("vi vi")
            nameVariants.append("vy vy")
        }
        var wakePrefixes: [String] = []
        for n in nameVariants {
            wakePrefixes.append(contentsOf: [
                "hey \(n)",
                "hây \(n)",
                "hê \(n)",
                "thầy \(n)",
                "thấy \(n)",
                "ây \(n)",
                "ê \(n)",
                "ơi \(n)",
                "chào \(n)",
                "\(n) ơi",
                n
            ])
        }
        for prefix in wakePrefixes {
            if lower == prefix {
                return (true, "")
            }
            if lower.hasPrefix(prefix) {
                let idx = text.index(text.startIndex, offsetBy: prefix.count)
                let after = text[idx...]
                // Ensure word boundary (space or punctuation)
                if let firstChar = after.first, firstChar.isWhitespace || ",.:;!?-".contains(firstChar) {
                    let rem = String(after).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.:;!?-")))
                    return (true, rem)
                }
            }
        }
        return (false, text)
    }
}
