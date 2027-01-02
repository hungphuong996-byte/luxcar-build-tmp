import Foundation

public final class LuxCarLogger {
    public static let shared = LuxCarLogger()

    private let queue = DispatchQueue(label: "com.luxcar.logger", qos: .utility)
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private init() {}

    public var sandboxLogURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("luxcar_debug.log")
    }

    private var sharedMediaLogURL: URL {
        URL(fileURLWithPath: "/var/mobile/Media/LuxCar/luxcar_app.log")
    }

    public func log(_ tag: String, _ message: String) {
        let safeMsg = redactSecrets(message)
        let line = "[\(formatter.string(from: Date()))] [\(tag)] \(safeMsg)\n"
        queue.async { [weak self] in
            guard let self = self, let data = line.data(using: .utf8) else { return }
            self.append(data: data, to: self.sandboxLogURL)
            self.append(data: data, to: self.sharedMediaLogURL)
        }
    }

    public func readAll() -> String {
        return queue.sync {
            if let text = try? String(contentsOf: sandboxLogURL, encoding: .utf8), !text.isEmpty {
                return text
            }
            return "(Chưa có dòng log nào — hãy thử bấm Mic AI trước.)"
        }
    }

    public func clear() {
        queue.async { [weak self] in
            guard let self = self else { return }
            try? "".write(to: self.sandboxLogURL, atomically: true, encoding: .utf8)
            try? "".write(to: self.sharedMediaLogURL, atomically: true, encoding: .utf8)
        }
    }

    private func append(data: Data, to url: URL) {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            if let attrs = try? fm.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? UInt64, size > 256 * 1024 {
                try? data.write(to: url, options: .atomic)
                return
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
                return
            }
        }
        try? data.write(to: url, options: .atomic)
    }

    private func redactSecrets(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "AIza[0-9A-Za-z_\\-]{20,}", options: []) else {
            return text
        }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "AIza***REDACTED***")
    }
}
