import AppKit
import Foundation

enum Preferences {
    private static let defaults = UserDefaults.standard

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
    }

    private static func optionalDouble(_ key: String) -> Double? {
        defaults.object(forKey: key) == nil ? nil : defaults.double(forKey: key)
    }

    /// "auto" | "left" | "right" | "both"
    static var chargerSide: String {
        (defaults.string(forKey: "chargerSide") ?? "auto").lowercased()
    }

    /// When false (default), charging edge light and moment glows stay out of full-screen apps.
    static var allowFullscreen: Bool {
        bool("allowFullscreen", false)
    }

    /// Play the warm reverse light when unplugging.
    static var unplugAnimation: Bool {
        bool("unplugAnimation", true)
    }

    /// Cover the display while locked/asleep and clear it with a wake animation.
    static var wakeAnimation: Bool {
        bool("wakeAnimation", true)
    }

    /// "silk" (default) | "ripple" | "sunrise" | "rotate"
    static var wakeStyle: String {
        (defaults.string(forKey: "wakeStyle") ?? WakeStyle.silk.rawValue).lowercased()
    }

    /// Soft warm glow around the notch when battery drops to <= 20% on battery.
    static var lowBatteryGlow: Bool {
        bool("lowBatteryGlow", true)
    }

    /// Soft cool glow around the notch when Bluetooth headphones/audio connect.
    static var headphonesGlow: Bool {
        bool("headphonesGlow", true)
    }

    /// Automatically match Vorssaint's compact Dynamic Island window bounds at animation start.
    static var autoDetectIsland: Bool {
        bool("autoDetectIsland", true)
    }

    /// Optional manual pill width override (points). Overrides auto-detection when > 0.
    static var islandWidth: CGFloat? {
        guard let value = optionalDouble("islandWidth"), value > 0 else { return nil }
        return CGFloat(value)
    }

    /// Optional manual pill height override (points).
    static var islandHeight: CGFloat? {
        guard let value = optionalDouble("islandHeight"), value > 0 else { return nil }
        return CGFloat(value)
    }

    /// Extra horizontal width adjustment in points (positive = wider, negative = tighter).
    static var islandPadding: CGFloat {
        CGFloat(optionalDouble("islandPadding") ?? 0)
    }

    /// "automatic" or a numeric CGDirectDisplayID string.
    static var preferredDisplay: String {
        defaults.string(forKey: "preferredDisplay") ?? "automatic"
    }

    static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}
