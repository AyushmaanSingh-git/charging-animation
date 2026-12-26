import AppKit
import Foundation

enum Preferences {
    private static let defaults = UserDefaults.standard

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
    }

    /// "auto" | "left" | "right" | "both"
    static var chargerSide: String {
        (defaults.string(forKey: "chargerSide") ?? "auto").lowercased()
    }

    /// When false (default), charging edge light stays out of full-screen apps.
    static var allowFullscreen: Bool {
        bool("allowFullscreen", false)
    }

    /// Play the warm reverse light when unplugging.
    static var unplugAnimation: Bool {
        bool("unplugAnimation", true)
    }

    /// "automatic" or a numeric CGDirectDisplayID string.
    static var preferredDisplay: String {
        defaults.string(forKey: "preferredDisplay") ?? "automatic"
    }

    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
