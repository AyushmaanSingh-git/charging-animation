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
    static func hardwarePillRect(on screen: NSScreen) -> (rect: CGRect, cornerRadius: CGFloat) {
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

    /// Resolves the target pill rect once at animation start: uses manual `defaults`
    /// overrides if set, otherwise dynamically matches Vorssaint's compact Dynamic
    /// Island window bounds via `CGWindowListCopyWindowInfo`, falling back to the
    /// hardware notch rect. Zero polling and zero extra permissions.
    static func pillRect(on screen: NSScreen, windows: [[String: Any]]? = nil) -> (rect: CGRect, cornerRadius: CGFloat) {
        var (rect, radius) = hardwarePillRect(on: screen)

        if Preferences.autoDetectIsland,
           let snapshot = windows ?? (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) {
            let primaryTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
            if let detected = detectIslandRect(
                screenFrame: screen.frame,
                primaryTop: primaryTop,
                notchCenterX: rect.midX,
                in: snapshot
            ) {
                rect = detected.rect
                radius = detected.cornerRadius
            }
        }

        if let customWidth = Preferences.islandWidth {
            rect = CGRect(
                x: rect.midX - customWidth / 2,
                y: rect.minY,
                width: customWidth,
                height: rect.height
            )
        }
        if let customHeight = Preferences.islandHeight {
            let topOffset = screen.frame.maxY - rect.maxY
            rect = CGRect(
                x: rect.minX,
                y: screen.frame.maxY - topOffset - customHeight,
                width: rect.width,
                height: customHeight
            )
            radius = min(12, customHeight / 2)
        }

        let padding = Preferences.islandPadding
        if padding != 0 {
            let adjustedWidth = max(40, rect.width + padding)
            rect = CGRect(
                x: rect.midX - adjustedWidth / 2,
                y: rect.minY,
                width: adjustedWidth,
                height: rect.height
            )
        }

        return (rect, radius)
    }

    /// Pure window-list matcher for Vorssaint's compact Dynamic Island window.
    /// Converted from top-left CG coordinates into bottom-left AppKit coordinates,
    /// subtracting Vorssaint's top concave shoulders (`min(14, height * 0.19)` per side)
    /// when flush with the top edge so the glow hugs the straight vertical walls.
    nonisolated static func detectIslandRect(
        screenFrame: CGRect,
        primaryTop: CGFloat,
        notchCenterX: CGFloat,
        in windows: [[String: Any]]
    ) -> (rect: CGRect, cornerRadius: CGFloat)? {
        let screenBounds = CGRect(
            x: screenFrame.minX,
            y: primaryTop - screenFrame.maxY,
            width: screenFrame.width,
            height: screenFrame.height
        )
        let minWidth: CGFloat = 120
        let maxWidth = min(screenFrame.width * 0.75, 760)
        let minLayer = Int(CGWindowLevelForKey(.statusWindow)) - 1
        let maxLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))
        var best: (rect: CGRect, cornerRadius: CGFloat)?

        for window in windows {
            guard let owner = window[kCGWindowOwnerName as String] as? String,
                  owner.localizedCaseInsensitiveContains("vorssaint"),
                  let raw = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  frame.intersects(screenBounds) else {
                continue
            }
            let alpha = (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            guard alpha > 0.05 else { continue }

            let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            guard layer >= minLayer, layer <= maxLayer else { continue }

            let topOffset = frame.minY - screenBounds.minY
            guard topOffset >= -2, topOffset <= 12,
                  frame.height >= 20, frame.height <= 60,
                  frame.width >= minWidth, frame.width <= maxWidth,
                  abs(frame.midX - notchCenterX) <= 80 else {
                continue
            }

            let isFlush = topOffset <= 1
            let shoulder = isFlush ? min(14, frame.height * 0.19) : 0
            let bodyWidth = max(40, frame.width - shoulder * 2)
            let cornerRadius = isFlush ? min(28, frame.height * 0.34) : frame.height / 2
            let bodyRect = CGRect(
                x: frame.minX + shoulder,
                y: screenFrame.maxY - topOffset - frame.height,
                width: bodyWidth,
                height: frame.height
            )

            if let currentBest = best, bodyRect.width <= currentBest.rect.width {
                continue
            }
            best = (bodyRect, cornerRadius)
        }

        return best
    }

    static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// On-demand check run only when a power, moment, or wake event fires (no polling timer).
    static func isFullscreen(on screen: NSScreen, windows: [[String: Any]]? = nil) -> Bool {
        guard let windows = windows ?? (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) else {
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
