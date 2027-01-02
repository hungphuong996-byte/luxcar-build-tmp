import Foundation

public struct IPTVChannel: Equatable, Codable {
    public let name: String
    public let url: URL
    public let group: String?

    public init(name: String, url: URL, group: String? = nil) {
        self.name = name
        self.url = url
        self.group = group
    }
}

public enum M3UParser {
    public static func parse(_ content: String) -> [IPTVChannel] {
        let lines = content.components(separatedBy: .newlines)
        var channels: [IPTVChannel] = []
        var pendingName: String?
        var pendingGroup: String?

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("#EXTINF:") {
                pendingGroup = extractAttribute("group-title", from: line)
                if let commaIndex = line.lastIndex(of: ",") {
                    let namePart = line[line.index(after: commaIndex)...]
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    pendingName = namePart.isEmpty ? nil : namePart
                } else {
                    pendingName = nil
                }
            } else if !line.hasPrefix("#") {
                if let url = URL(string: line),
                   let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https" {
                    let name = pendingName ?? url.lastPathComponent
                    channels.append(IPTVChannel(name: name, url: url, group: pendingGroup))
                }
                pendingName = nil
                pendingGroup = nil
            }
        }
        return channels
    }

    private static func extractAttribute(_ key: String, from line: String) -> String? {
        let pattern = "\(key)=\"([^\"]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return nil
        }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, options: [], range: range),
              match.numberOfRanges > 1,
              let valueRange = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return String(line[valueRange])
    }
}
