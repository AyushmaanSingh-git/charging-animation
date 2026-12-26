import AppKit
import CoreGraphics

@MainActor
enum ScreenGeometry {
    static func targetScreen() -> NSScreen? {
        let screens = NSScreen.screens
        let preferred = Preferences.preferredDisplay
        if preferred != "automatic",
           let match = screens.first(where: { String(displayID($0)) == preferred }) {
            return match
        }
        return screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens.first
    }

    static func displayID(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// Physical hardware notch rect on notched MacBooks, or a centered virtual
    /// notch rect matching Veylit's proportions on non-notched displays.
    static func pillRect(on screen: NSScreen) -> (rect: CGRect, cornerRadius: CGFloat) {
        let notchHeight = screen.safeAreaInsets.top
        let width: CGFloat
        let height: CGFloat
        let centerX: CGFloat

        if notchHeight > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            width = max(120, right.minX - left.maxX)
            height = notchHeight
            centerX = (left.maxX + right.minX) / 2
        } else {
            let measured = screen.frame.maxY - screen.visibleFrame.maxY
            height = (measured >= 20 && measured <= 44) ? measured : max(22, NSStatusBar.system.thickness)
            width = 180
            centerX = screen.frame.midX
        }

        let rect = CGRect(
            x: centerX - width / 2,
            y: screen.frame.maxY - height,
            width: width,
            height: height
        )
        return (rect, min(12, height / 2))
    }

    static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// On-demand check run only when a power event fires (no polling timer).
    static func isFullscreen(on screen: NSScreen) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let bounds = CGRect(
            x: screen.frame.minX,
            y: primaryTop - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height
        )
        let selfPID = ProcessInfo.processInfo.processIdentifier
        var coveredTop = false
        var coveredFully = false
        var menuBarShowing = false

        for window in windows {
            guard let raw = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  frame.intersects(bounds) else {
                continue
            }
            let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let owner = window[kCGWindowOwnerName as String] as? String ?? ""
            if owner == "Window Server",
               (window[kCGWindowName as String] as? String) == "Menubar",
               frame.height > 0,
               frame.minY <= bounds.minY + 1 {
                menuBarShowing = true
            }
            guard layer == 0,
                  (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value != selfPID else {
                continue
            }
            let spansWidth = abs(frame.minX - bounds.minX) < 2 && frame.width >= bounds.width - 2
            if spansWidth && abs(frame.minY - bounds.minY) < 2 {
                coveredTop = true
                if frame.height >= bounds.height - 2 {
                    coveredFully = true
                }
            }
        }

        let alwaysHidesMenuBar = UserDefaults(suiteName: UserDefaults.globalDomain)?.bool(forKey: "_HIHideMenuBar") ?? false
        return coveredFully || (!menuBarShowing && coveredTop && !alwaysHidesMenuBar)
    }
}
