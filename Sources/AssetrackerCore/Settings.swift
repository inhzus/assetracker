import Foundation

/// UserDefaults keys for the preferences in the Settings window, shared by the app and its views.
public enum SettingsKey {
    /// `RefreshInterval.rawValue` (minutes; 0 = off).
    public static let autoRefreshMinutes = "autoRefreshMinutes"
    /// Bool: auto refresh only while the A-share market is trading.
    public static let refreshTradingHoursOnly = "refreshTradingHoursOnly"
    /// `UpColor.rawValue`.
    public static let upColor = "upColor"
    /// `AppearanceMode.rawValue`.
    public static let appearance = "appearance"
}

/// How often prices refresh on their own while the app is open.
public enum RefreshInterval: Int, CaseIterable, Identifiable, Sendable {
    case off = 0, oneMinute = 1, twoMinutes = 2, fiveMinutes = 5, tenMinutes = 10,
         fifteenMinutes = 15, thirtyMinutes = 30, hour = 60

    public static let `default` = RefreshInterval.thirtyMinutes

    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .off: "Off"
        case .oneMinute: "Every minute"
        case .hour: "Every hour"
        default: "Every \(rawValue) minutes"
        }
    }
    /// Seconds between automatic refreshes; nil when off.
    public var seconds: TimeInterval? { self == .off ? nil : TimeInterval(rawValue * 60) }

    /// The per-symbol quote throttle to use with this interval: short enough that every automatic refresh
    /// actually fetches, and never longer than the default 5 minutes so ⌘R behaves as before.
    public var quoteThrottle: TimeInterval { min(300, seconds ?? 300) }
}

/// Which way gains are colored. The default follows the Chinese market convention.
public enum UpColor: String, CaseIterable, Identifiable, Sendable {
    case red, green
    public static let `default` = UpColor.red
    public var id: String { rawValue }
    public var title: String { self == .red ? "Red up, green down" : "Green up, red down" }
}

/// Light or dark appearance for the app's windows; `system` follows the macOS setting.
public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark
    public static let `default` = AppearanceMode.system
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// A-share trading sessions (Beijing time): Mon–Fri 09:15–11:30 (including the opening auction) and
/// 13:00–15:05 (a few minutes past the close to pick up final prices). Exchange holidays aren't known,
/// so they count as trading days; a refresh then just returns unchanged prices.
public enum MarketHours {
    public static func isTrading(_ date: Date) -> Bool {
        let c = DayKey.calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = c.weekday, let h = c.hour, let m = c.minute,
              (2...6).contains(weekday) else { return false }  // 1 = Sunday, 7 = Saturday
        let t = h * 60 + m
        return (9 * 60 + 15 ..< 11 * 60 + 30).contains(t) || (13 * 60 ..< 15 * 60 + 5).contains(t)
    }
}
