import Foundation

public final class LuxCarSettings {
    public static let shared = LuxCarSettings()
    public static let didChangeNotification = Notification.Name("LuxCarSettingsDidChange")

    private let defaults = UserDefaults.standard
    private let geminiKeyName = "gemini_api_key"

    private init() {}

    public var speedLimitKmh: Int {
        get {
            let val = defaults.integer(forKey: "speedLimitKmh")
            return (20...140).contains(val) ? val : 60
        }
        set {
            defaults.set(newValue, forKey: "speedLimitKmh")
            notifyChanged()
        }
    }

    public var iptvPlaylistURL: String {
        get { defaults.string(forKey: "iptvPlaylistURL") ?? "" }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "iptvPlaylistURL")
            notifyChanged()
        }
    }

    public var defaultWebURL: String {
        get { defaults.string(forKey: "defaultWebURL") ?? "https://m.youtube.com" }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "defaultWebURL")
            notifyChanged()
        }
    }

    public var defaultLayout: SplitLayoutMode {
        get {
            guard let raw = defaults.string(forKey: "defaultLayout"),
                  let mode = SplitLayoutMode(rawValue: raw) else {
                return .split5050
            }
            return mode
        }
        set {
            defaults.set(newValue.rawValue, forKey: "defaultLayout")
            notifyChanged()
        }
    }

    public var arrangement: DashboardArrangement {
        get {
            guard let data = defaults.data(forKey: "dashboardArrangement"),
                  let decoded = try? JSONDecoder().decode(DashboardArrangement.self, from: data) else {
                return .defaultLuxA
            }
            return decoded
        }
        set {
            if let encoded = try? JSONEncoder().encode(newValue) {
                defaults.set(encoded, forKey: "dashboardArrangement")
            }
            notifyChanged()
        }
    }

    public var assistantName: String {
        get {
            let saved = defaults.string(forKey: "assistantName")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return saved.isEmpty ? "Javiz" : saved
        }
        set {
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(clean.isEmpty ? "Javiz" : clean, forKey: "assistantName")
            notifyChanged()
        }
    }

    public var useNorthernFemaleVoice: Bool {
        get {
            if defaults.object(forKey: "useNorthernFemaleVoice") == nil {
                return true
            }
            return defaults.bool(forKey: "useNorthernFemaleVoice")
        }
        set {
            defaults.set(newValue, forKey: "useNorthernFemaleVoice")
            notifyChanged()
        }
    }

    public var geminiAPIKey: String {
        get {
            if let fromKeychain = KeychainStore.load(forKey: geminiKeyName), !fromKeychain.isEmpty {
                return fromKeychain
            }
            if let fromDefaults = defaults.string(forKey: geminiKeyName), !fromDefaults.isEmpty {
                return fromDefaults
            }
            if let fromFile = try? String(contentsOfFile: "/var/mobile/Media/LuxCar/gemini_key.txt", encoding: .utf8) {
                let clean = fromFile.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { return clean }
            }
            return ""
        }
        set {
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty {
                KeychainStore.delete(forKey: geminiKeyName)
                defaults.removeObject(forKey: geminiKeyName)
            } else {
                KeychainStore.save(clean, forKey: geminiKeyName)
                defaults.set(clean, forKey: geminiKeyName)
            }
            notifyChanged()
        }
    }

    private func notifyChanged() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}
