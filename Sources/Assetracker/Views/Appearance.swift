import AppKit
import AssetrackerCore

extension AppearanceMode {
    /// The appearance to force on the app, or nil to follow the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// Applies this mode to every window, sheet and menu of the app.
    @MainActor func apply() { NSApp.appearance = nsAppearance }

    /// Applies the mode saved in Settings (at launch).
    @MainActor static func applyStored() {
        let raw = UserDefaults.standard.string(forKey: SettingsKey.appearance) ?? ""
        (AppearanceMode(rawValue: raw) ?? .default).apply()
    }
}
